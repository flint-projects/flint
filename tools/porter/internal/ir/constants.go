// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

// The constants pass (L6): a static final field (or an interface's field) is a D manifest constant (B33). Its value is
// the literal as written when the source writes one (the porter's LiteralText); otherwise the initializer javac
// folded (JLS 15.29: the field has a ConstantValue), lowered by the body passes' expression forms (convert, operators
// and the field reads of calls) with this corpus's declaration facts, so it prints as the body translator prints B33's
// expressions. A floating-point constant whose initializer is not a literal takes javac's folded value: javac folds
// in IEEE arithmetic, and D's compile-time evaluation may not (B33 refuses floating arithmetic). Without a value the
// field is pending, as the porter makes it.

func (d *declarer) constantsAll() {
	facts := &DeclFacts{d: d}
	for _, dt := range d.types {
		if dt.refused != "" {
			continue
		}
		handleInits(dt)
		for _, f := range append([]*Node(nil), dt.node.Members...) {
			if f.K != "Field" || f.Storage != StorageConstant {
				continue
			}
			if why := d.constant(dt, f, facts); why != "" {
				declPending(dt.node, f, why)
			}
		}
	}
}

// constant gives one constant its value: the reason it is pending, or "".
func (d *declarer) constant(dt *declType, f *Node, facts *DeclFacts) string {
	if HandleOf(f) != "" {
		// R29: a VarHandle or Unsafe handle has no declaration and no row (as serialVersionUID); B47 lowers the
		// calls on it to the flint:conc storage of the field it names
		f.Storage, f.DMods, f.By = StorageHandle, nil, ConstantsName
		tag(f, "R29")
		return ""
	}
	src := d.in.Source(f.Element)
	switch {
	case src != nil && src.Literal != "":
		f.Init = &Node{K: "DSym", Callee: literalText(src.Literal), T: f.Type, Implicit: true}
	case f.C != "" && f.Init != nil && (f.Type == "F" || f.Type == "D") && f.Init.K != "Lit":
		f.Init = &Node{K: "Lit", C: f.C, T: f.Type, Implicit: true, Rules: []string{"B33"}}
	case f.C != "" && f.Init != nil:
		lowered := CopyNode(f)
		cd := code{owner: dt.node, member: lowered}
		convertCode(cd, facts)
		operatorsCode(cd, facts)
		callsCode(cd, facts)
		if first := FirstRefusal(lowered); first != nil {
			return "a constant whose initializer is not a literal"
		}
		f.Init = lowered.Init
		tag(f.Init, "B33")
	default:
		if why := d.lazyStatic(dt, f, facts); why != "" {
			return "a constant whose initializer is not a literal (B45: " + why + ")"
		}
		return ""
	}
	if err := d.errs[f]; err != nil {
		return err.msg
	}
	f.By = ConstantsName
	return ""
}

// B45, static initializers (O13's lowering half): a static final reference field whose initializer is not a constant
// is stored in flint:conc's ProcessSlot and read through a getter of the field's own name, which publishes the
// initializer's value once (setIfAbsent: every reader sees the same object, as Java's class initialization gives
// them). Java runs a class's static initializers once, in order, at its first active use (JLS 12.4); a getter runs
// one initializer at its field's first read. The two agree when the initializer has no effect but the new object:
// the getter computes it in a nested `pure nothrow` function, so the D compiler rejects any other effect (and with
// it any read of another lazy static, which rules out initialization cycles), and a class with a static initializer
// block keeps its fields pending (its effects are ordered; O13's class-initialization guard). Primitives and String
// wait for the same guard. The form costs one atomic load per read and links nothing a program doesn't read.
func (d *declarer) lazyStatic(dt *declType, f *Node, facts *DeclFacts) string {
	switch {
	case dt.javaIfc:
		return "an interface's field"
	case f.Init == nil:
		return "no initializer"
	case isPrim(f.Type) || f.Type == sigString:
		return "a primitive or String (O13's guard)"
	case !contains(f.Mods, "static") || !contains(f.Mods, "final"):
		return "not static final"
	}
	for _, m := range dt.node.Members {
		if m.K == "Init" && m.Static {
			return "the class has a static initializer block (O13's guard)"
		}
	}
	lowered := CopyNode(f)
	cd := code{owner: dt.node, member: lowered}
	ctors := ctorFacts{facts, dt}
	convertCode(cd, ctors)
	operatorsCode(cd, ctors)
	callsCode(cd, ctors)
	if first := FirstRefusal(lowered); first != nil {
		return "the initializer: " + first.Why
	}
	if why := effectFreeShape(lowered.Init); why != "" {
		return why
	}
	if dt.info != nil && dt.info.NoSlot != "" {
		return dt.info.NoSlot
	}
	if err := d.errs[f]; err != nil {
		return err.msg
	}
	f.Storage = StorageLazy
	f.Init = lowered.Init
	tag(f, "B45")
	f.DMods = nil
	if v := visibilityOf(f.Mods, false); v != "public" {
		f.DMods = append(f.DMods, v)
	}
	f.DMods = append(f.DMods, "static")
	f.By = ConstantsName
	addImportEntry(dt.node, "ProcessSlot=flint.conc.slot.ProcessSlot")
	return ""
}

// effectFreeShape is "" for an initializer B45 takes: `new C(args)` whose arguments are literals or constants (the
// constructor's own effects are the nested pure function's to check), else why not.
func effectFreeShape(n *Node) string {
	if n == nil || n.K != "New" {
		return "an initializer other than new C(constants) (O13's guard)"
	}
	for _, a := range n.Args {
		switch a.K {
		case "Lit", "DSym":
		default:
			return "an argument other than a constant (O13's guard)"
		}
	}
	return ""
}

// ctorFacts are the declaration facts with the constructors of the batch's own D module: a static initializer is
// lowered before any body, without the call facts' bridge, and `new C(...)` of a type declared beside it needs only
// the IR's declaration of C's constructor.
type ctorFacts struct {
	*DeclFacts
	self *declType
}

func (c ctorFacts) Callee(owner *Node, sym, recv string) (*CalleeFact, *Refusal) {
	if _, name, _ := splitMethodSym(sym); name == "<init>" && c.calls == nil {
		dt, m := c.ownMethod(sym)
		if dt != nil && m != nil && m.K == "Method" && dt.node.DKind != "" && len(dt.node.TypeParams) == 0 &&
			dt.unit == c.self.unit {
			fact := &CalleeFact{D: dt.node.DName, Member: m.Element, Attrs: m.Attrs}
			for _, p := range m.Params {
				fact.Params = append(fact.Params, Erase(p.Type, nil))
			}
			return fact, nil
		}
	}
	return c.DeclFacts.Callee(owner, sym, recv)
}
