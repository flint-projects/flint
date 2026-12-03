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
		return "a constant whose initializer is not a literal"
	}
	if err := d.errs[f]; err != nil {
		return err.msg
	}
	f.By = ConstantsName
	return ""
}
