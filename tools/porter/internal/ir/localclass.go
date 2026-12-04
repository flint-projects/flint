// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"strconv"
	"strings"
	"sync"

	"flint/tools/porter/internal/body"
)

// B49, local and anonymous classes (J1 of the Java forms; J2ObjC's OuterReferenceResolver and InnerClassExtractor,
// re-implemented from coordination notes/engine-reports/j2objc-passes.md §2.1).
//
// A local or anonymous class is a `static final` D class declared in the function (a local class where Java declares
// it, an anonymous class just before the statement that creates it), with B50's explicit fields: one per captured
// local, holding its value (J2ObjC's capture fields), and `outer_` for the enclosing instance (its `this$0`). D's own
// nested classes are not used: a D local class that reads the frame captures the frame, a GC closure, and the
// variable where Java captures the value. The constructor takes the captures (J2ObjC's postfix parameters) and
// copies them before anything else (InitializationNormalizer's order). Each method is lowered by every body pass
// with the class's own members as facts (its fields, its methods, its type) and the enclosing member's for the rest;
// `Outer.this` in it is `outer_`.
//
// Built for the shapes whose facts the class itself gives: a superclass of Object (an anonymous class without
// arguments), any declared interfaces, methods, fields without an initializer or with a constant one, and javac's
// implicit constructor; the enclosing member may only create the class (a variable of its type, a call of its
// methods, or an explicit constructor wait for the facts to reach the enclosing passes). Everything else is refused.

// localClassDecls are the facts inside a local or anonymous class's methods: its own members, its type, and the
// enclosing member's facts for everything else.
type localClassDecls struct {
	Decls
	t                *Node // the local class, as lowered
	src              *Node // its Java declaration: the members the facts describe
	enclosingOwner   *Node // the type whose member declares it
	enclosingMember  *Node
	enclosingClasses []*Node // the members of the enclosing member's chain (B50's)
}

func (l *localClassDecls) ownSig(sig string) bool {
	return strings.TrimSuffix(strings.SplitN(sig, "<", 2)[0], ";") == strings.TrimSuffix(typeSig(l.t), ";")
}

func (l *localClassDecls) Field(owner *Node, sym string) (*FieldFact, *Refusal) {
	if owner != l.t {
		return l.Decls.Field(owner, sym)
	}
	if !own(l.t, sym) {
		if strings.Contains(symOwner(sym), "$") || symOwner(sym) == strings.TrimPrefix(l.enclosingOwner.Sym, "T:") {
			return nil, Defer("B6", "R13", "local class", "a field %s of its supertype", symName(sym))
		}
		return l.Decls.Field(l.enclosingOwner, sym) // another type's static, as the enclosing member names it
	}
	for _, m := range l.src.Members {
		if m.K == "Field" && m.Sym == sym {
			return &FieldFact{DName: body.DName(m.Name), Final: contains(m.Mods, "final"),
				Static: contains(m.Mods, "static")}, nil
		}
	}
	return nil, Defer("B6", "R13", "local class", "field %s", symName(sym))
}

func (l *localClassDecls) TypeD(owner, member *Node, sig string) (string, []string, *Refusal) {
	if l.ownSig(sig) {
		return l.t.DName, nil, nil
	}
	if owner == l.t {
		owner, member = l.enclosingOwner, l.enclosingMember
	}
	return l.Decls.TypeD(owner, member, sig)
}

func (l *localClassDecls) ParamNames(owner, method *Node) []string {
	if owner != l.t {
		return l.Decls.ParamNames(owner, method)
	}
	var names []string
	for _, p := range method.Params {
		names = append(names, body.DName(p.Name))
	}
	return names
}

func (l *localClassDecls) Virtual(owner, method *Node) bool {
	if owner == l.t {
		return false
	}
	return l.Decls.Virtual(owner, method)
}

func (l *localClassDecls) Throwable(owner *Node) bool {
	if owner == l.t {
		return false
	}
	return l.Decls.Throwable(owner)
}

func (l *localClassDecls) Callee(owner *Node, sym, recv string) (*CalleeFact, *Refusal) {
	if owner != l.t {
		return l.Decls.Callee(owner, sym, recv)
	}
	if !own(l.t, sym) {
		if recv == "this" {
			return nil, Defer("B6", "R13", "local class", "a call of %s, a member of its supertype", symName(sym))
		}
		return l.Decls.Callee(l.enclosingOwner, sym, recv) // through a reference or static: the enclosing facts
	}
	_, name, _ := splitMethodSym(sym)
	for _, m := range l.src.Members {
		if m.K == "Method" && m.Sym == sym && name != "<init>" {
			f := &CalleeFact{D: body.DName(name), Static: contains(m.Mods, "static")}
			for _, p := range m.Params {
				f.Params = append(f.Params, Erase(p.Type, nil))
			}
			return f, nil
		}
	}
	return nil, Defer("B6", "R13", "local class", "%s", symName(sym))
}

func (l *localClassDecls) Delegation(owner *Node, sym string, self bool, n int) (*CalleeFact, *Refusal) {
	if owner != l.t {
		return l.Decls.Delegation(owner, sym, self, n)
	}
	return nil, Defer("B6", "R13", "local class", "an explicit constructor call")
}

func (l *localClassDecls) Inherited(owner *Node, sym string) (*FieldFact, *Refusal) {
	if owner != l.t {
		return l.Decls.Inherited(owner, sym)
	}
	return nil, Defer("B6", "R13", "local class", "a field %s of its supertype", symName(sym))
}

// localOuters maps a local class being lowered to the type its outer_ holds (B49's `Outer.this`).
var (
	localOuters   = map[*Node]*Node{}
	localOutersMu sync.Mutex
)

// localClass is B49 for one local or anonymous class t: the declaration that replaces it (nil, with a refusal, when
// it isn't a shape B49 takes) and the capture arguments a creation passes after its own.
func (d *desugar) localClass(t *Node) (*Node, []*Node, *Refusal) {
	cd, decls := d.cd, d.decls
	if cd.member.K != "Method" && cd.member.K != "Init" {
		return nil, nil, Defer("B6", "R13", "local class", "in an initializer")
	}
	if t.Super != "" && t.Super != sigObject {
		return nil, nil, Defer("B6", "R13", "local class", "extends %s (its constructors are the supertype's)", t.Super)
	}
	if len(t.TypeParams) > 0 {
		return nil, nil, Defer("B6", "R13", "local class", "a generic local class")
	}
	var bases []string
	adapter := ""
	for _, i := range t.Interfaces {
		b, imports, r := decls.TypeD(cd.owner, cd.member, i)
		if r != nil {
			return nil, nil, r
		}
		a, aImports, r := adapterOf(decls, cd.owner, i)
		if r != nil {
			return nil, nil, r
		}
		if a != "" && adapter != "" {
			return nil, nil, Defer("B6", "R3", "local class", "implements two interfaces with default methods")
		}
		if a != "" {
			// R3 (the whole-library compile): the interface's adapter is the base class, its default methods mixed in
			adapter, b, imports = a, "", aImports
		}
		for _, imp := range imports {
			addImportEntry(cd.owner, imp)
		}
		if b != "" {
			bases = append(bases, b)
		}
	}
	switch {
	case adapter != "":
		bases = append([]string{adapter}, bases...)
	case libMode(decls):
		// ADR-038 decision 2: every compiled class extends the root class, a local or anonymous one's too
		root, imports, r := decls.TypeD(cd.owner, nil, sigObject)
		if r != nil {
			return nil, nil, r
		}
		for _, imp := range imports {
			addImportEntry(cd.owner, imp)
		}
		bases = append([]string{root}, bases...)
	}
	name := t.Name
	if i := strings.LastIndexAny(name, ".$"); i >= 0 {
		name = name[i+1:]
	}
	name = strings.TrimLeft(name, "0123456789") // javac's binary name: Outer$1Counter
	if t.Nesting == "anonymous" || name == "" {
		*d.classes++
		name = "Anonymous" + strconv.Itoa(*d.classes)
	}
	out := &Node{K: "Type", Sym: t.Sym, Name: t.Name, JavaKind: "class", Nesting: t.Nesting, DKind: "class",
		DName: name, DMods: []string{"static", "final"}, Bases: bases, Line: t.Line, P: t.P, Implicit: true,
		By: DesugarName}
	tag(out, "B49")
	if adapter != "" {
		markAdapter(out, adapter)
	}
	ld := &localClassDecls{Decls: decls, t: out, src: t, enclosingOwner: cd.owner, enclosingMember: cd.member}
	type field struct{ name, sig, d string }
	var fields []field
	var args []*Node
	fieldOf := map[string]string{} // K<i> -> its field's D name
	for i, c := range t.Captures {
		jt, jn := "", ""
		for _, scope := range append([]*Node{cd.member}, d.enclosing...) {
			if jt == "" {
				jt, jn = declaredType(scope, c), declaredName(scope, c)
			}
		}
		if jt == "" {
			return nil, nil, Defer("B6", "R13", "local class", "captures %s, which the member doesn't declare", c)
		}
		td, imps, r := decls.TypeD(cd.owner, cd.member, jt)
		if r != nil {
			return nil, nil, r
		}
		for _, imp := range imps {
			addImportEntry(cd.owner, imp)
		}
		fields = append(fields, field{body.DName(jn), jt, td})
		fieldOf["K"+strconv.Itoa(i)] = body.DName(jn)
		args = append(args, &Node{K: "Local", Local: c, T: jt, Implicit: true, By: DesugarName})
	}
	if t.CapturesThis && !contains(cd.member.Mods, "static") { // a static member has no enclosing instance
		td, imps, r := decls.TypeD(cd.owner, cd.member, typeSig(cd.owner))
		if r != nil {
			return nil, nil, r
		}
		for _, imp := range imps {
			addImportEntry(cd.owner, imp)
		}
		fields = append(fields, field{"outer_", typeSig(cd.owner), td})
		args = append(args, &Node{K: "This", T: typeSig(cd.owner), Implicit: true, By: DesugarName})
	}
	// the class's own fields: no initializer, or a constant one
	for _, m := range t.Members {
		switch m.K {
		case "Field":
			if contains(m.Mods, "static") {
				return nil, nil, Defer("B6", "R13", "local class", "a static field %s", m.Name)
			}
			if m.Init != nil && m.Init.K != "Lit" {
				return nil, nil, Defer("B6", "R13", "local class", "field %s's initializer (it runs in the "+
					"constructor)", m.Name)
			}
			fd, imps, r := ld.TypeD(out, nil, m.Type)
			if r != nil {
				return nil, nil, r
			}
			for _, imp := range imps {
				addImportEntry(cd.owner, imp)
			}
			f := &Node{K: "Field", Sym: m.Sym, Name: m.Name, Type: m.Type, DType: fd, DName: body.DName(m.Name),
				Implicit: true, By: DesugarName}
			if m.Init != nil {
				lit := copyNode(m.Init)
				if lit.T == "N" || !(isPrim(lit.T) || lit.T == sigString) {
					return nil, nil, Defer("B6", "R13", "local class", "field %s's initializer", m.Name)
				}
				f.Init = lit
			}
			out.Members = append(out.Members, f)
		case "Method":
			if m.Role == "ctor" && !(m.Origin == "mandated" || m.Implicit) {
				return nil, nil, Defer("B6", "R13", "local class", "an explicit constructor")
			}
		case "Init", "Type":
			return nil, nil, Defer("B6", "R13", "local class", "a member %s", m.K)
		}
	}
	// the constructor that copies the captures
	if len(fields) > 0 {
		ctor := &Node{K: "Method", Role: "ctor", Sym: "M:" + strings.TrimPrefix(t.Sym, "T:") + ".<init>()V",
			Name: "<init>", Implicit: true, By: DesugarName, Body: &Node{K: "Block", Implicit: true, By: DesugarName}}
		for i, f := range fields {
			local := "L" + strconv.Itoa(i)
			out.Members = append(out.Members, &Node{K: "Field", Sym: "F:" + strings.TrimPrefix(t.Sym, "T:") + "." +
				f.name + "$capture:" + Erase(f.sig, nil), Name: f.name, Type: f.sig, DType: f.d, DName: f.name,
				Implicit: true, By: DesugarName})
			ctor.Params = append(ctor.Params, &Node{K: "Param", Local: local, Name: f.name, Type: f.sig, DType: f.d,
				DName: f.name, Implicit: true, By: DesugarName})
			this := &Node{K: "DSym", Callee: "this", T: typeSig(out), Implicit: true, By: DesugarName}
			lhs := &Node{K: "DMember", X: this, DName: f.name, T: f.sig, Implicit: true, By: DesugarName}
			rhs := &Node{K: "Local", Local: local, T: f.sig, Implicit: true, By: DesugarName}
			ctor.Body.Stmts = append(ctor.Body.Stmts, &Node{K: "ExprStmt", X: &Node{K: "Assign", Lhs: lhs, Rhs: rhs,
				T: f.sig, Implicit: true, By: DesugarName}, Implicit: true, By: DesugarName})
		}
		out.Members = append(out.Members, ctor)
	}
	// the methods, each through every body pass with the class's facts
	localOutersMu.Lock()
	localOuters[out] = cd.owner
	localOutersMu.Unlock()
	defer func() {
		localOutersMu.Lock()
		delete(localOuters, out)
		localOutersMu.Unlock()
	}()
	for _, m := range t.Members {
		if m.K != "Method" || m.Role == "ctor" {
			continue
		}
		if contains(m.Mods, "static") || len(m.TypeParams) > 0 || m.Body == nil {
			return nil, nil, Defer("B6", "R13", "local class", "method %s", m.Name)
		}
		mm := copyNode(m)
		sub := code{owner: out, member: mm}
		desugarWith(sub, ld, d.classes, append([]*Node{cd.member}, d.enclosing...))
		convertCode(sub, ld)
		operatorsCode(sub, ld)
		callsCode(sub, ld)
		nullsCode(sub, ld)
		arraysCode(sub, ld)
		controlCode(sub, ld)
		orderCode(sub, ld)
		if first := FirstRefusal(mm); first != nil {
			return nil, nil, RefusalOf(first)
		}
		Walk(mm, "", func(_ string, x *Node) bool {
			if x.By != "" {
				x.By = DesugarName
			}
			return true
		})
		for _, rule := range mm.Rules {
			if !contains(cd.member.Rules, rule) {
				cd.member.Rules = append(cd.member.Rules, rule)
				sortRules(cd.member.Rules)
			}
		}
		mm.Body = rewrite(mm.Body, func(x *Node) *Node {
			switch {
			case x.K == "Local" && fieldOf[x.Local] != "":
				return &Node{K: "DSym", Callee: fieldOf[x.Local], T: x.T, P: x.P, Parens: x.Parens, Implicit: x.Implicit,
					By: DesugarName}
			case x.K == "This" && x.Depth > 0:
				return keepParens(x, &Node{K: "DSym", Callee: "outer_" + strings.Repeat(".outer", x.Depth-1), T: x.T,
					Implicit: true, By: DesugarName})
			}
			return x
		})
		var leftover *Refusal
		Walk(mm.Body, "", func(_ string, x *Node) bool {
			if leftover == nil && strings.HasPrefix(x.Local, "K") {
				leftover = Defer("B6", "R13", "local class", "a captured local %s in a %s", x.Local, x.K)
			}
			return x.K != "Type"
		})
		if leftover != nil {
			return nil, nil, leftover
		}
		mm.DName = body.DName(m.Name)
		if m.Returns == "V" || m.Returns == "" {
			mm.DType = "void"
		} else {
			rd, imps, r := ld.TypeD(out, nil, m.Returns)
			if r != nil {
				return nil, nil, r
			}
			for _, imp := range imps {
				addImportEntry(cd.owner, imp)
			}
			mm.DType = rd
		}
		for _, p := range mm.Params {
			pd, imps, r := ld.TypeD(out, nil, p.Type)
			if r != nil {
				return nil, nil, r
			}
			for _, imp := range imps {
				addImportEntry(cd.owner, imp)
			}
			p.DType, p.DName = pd, body.DName(p.Name)
		}
		mm.Element, mm.Mods, mm.TypeParams, mm.Attrs = "", nil, nil, nil
		out.Members = append(out.Members, mm)
	}
	// the imports the methods' lowering asked for are the enclosing type's: the class prints in its module
	for _, imp := range out.Imports {
		addImportEntry(cd.owner, imp)
	}
	out.Imports = nil
	return out, args, nil
}
