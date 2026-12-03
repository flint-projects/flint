// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

// CallsName is the calls pass's name.
const CallsName = "calls"

// CallsPass is L10 (compiler-ir.md 2.1). B4 builds its B3 part: names and fields spelled in D. A local or parameter
// reads by its D name (the control pass names it); a field of the class names its D storage (R24's name_), bare
// unless a local of that D name hides it; a static of another type is spelled through its row; an array variable's
// length is `cast(int) a.length` (R26: a null D array is empty). Calls, object creation and the other reference
// forms are B5's: until then they are refused with the rule that will take them.
var CallsPass = &Pass{Name: CallsName, Version: 1, Stage: StageJL, Needs: []string{"fir", "operators"},
	Gives: []string{"calls"}, After: []string{OperatorsName}, Run: func(s *State) error {
		decls := s.decls()
		eachCode(s.Corpus, func(cd code) { callsCode(cd, decls) })
		return nil
	}}

func callsCode(cd code, decls Decls) {
	names := &scopes{decls: decls, cd: cd}
	names.walk(func(n *Node, sc *scopes) *Node { return callsExpr(cd, decls, n, sc) })
}

func callsRefuse(n *Node, r *Refusal) *Node { return refused(n, r, CallsName) }

// callsExpr lowers one expression, children first, with the locals visible where it stands.
func callsExpr(cd code, decls Decls, n *Node, sc *scopes) *Node {
	target := sc.targets[n]
	switch n.K {
	case "Local":
		if !target && !n.Implicit {
			tag(n, "B3")
		}
	case "This":
		if n.Depth > 0 {
			return callsRefuse(n, Defer("B5", "B30", "outer instance", "this of an enclosing class (R13)"))
		}
		if cd.member.K == "Method" && contains(cd.member.Mods, "static") {
			return callsRefuse(n, Refuse("this in a static member", ""))
		}
		tag(n, "B3")
	case "GetField":
		return field(cd, decls, n, sc, target)
	case "GetStatic":
		return static(cd, decls, n, target)
	case "ArrayLen":
		x := n.X
		if x.K == "Refused" {
			return n
		}
		if !(x.K == "Local" || (x.K == "GetField" && x.Recv != nil && x.Recv.K == "This" && x.Recv.Depth == 0) ||
			(x.K == "GetStatic" && own(cd.owner, x.Sym))) {
			return callsRefuse(n, Refuse("field access", "length of a %s", x.K))
		}
		tag(n, "B3")
		addAdapted(cd, "R26") // a null array's length is 0 in D, NullPointerException in Java
	case "Call":
		if n.Dispatch == "super" {
			return callsRefuse(n, Defer("B5", "B34", "call on super", "%s", n.Sym))
		}
		return callsRefuse(n, Defer("B5", "B12", "call", "%s", n.Sym))
	case "New":
		if n.Decl != nil {
			return callsRefuse(n, Defer("B6", "R13", "anonymous class", "%s", n.T))
		}
		return callsRefuse(n, Defer("B5", "B12", "new", "%s", n.T))
	case "InstanceOf":
		return callsRefuse(n, Defer("B5", "B25", "instanceof", "%s", n.Type))
	case "ArrayGet":
		return callsRefuse(n, Defer("B6", "B31", "array access", ""))
	case "NewArray":
		return callsRefuse(n, Defer("B6", "B31", "array creation", "%s", n.T))
	case "Lambda", "MethodRef":
		return callsRefuse(n, Defer("B6", "R9", "lambda or method reference", "%s", n.Iface))
	case "SwitchExpr":
		return callsRefuse(n, Defer("B6", "B15", "switch expression", ""))
	case "ClassLit":
		return callsRefuse(n, Defer("B5", "R4", "class literal", "%s", n.Type))
	}
	return n
}

// field is B3's read or write of a field of this object.
func field(cd code, decls Decls, n *Node, sc *scopes, target bool) *Node {
	recv := n.Recv
	if recv.K == "Refused" {
		return n
	}
	if recv.K == "This" {
		recv.Rules = without(recv.Rules, "B3") // the field's read is the B3 form, not its receiver
	}
	if recv.K != "This" {
		if recv.K == "Local" && own(cd.owner, n.Sym) {
			return callsRefuse(n, Defer("B5", "B26", "field of another object", "%s", symName(n.Sym)))
		}
		return callsRefuse(n, Defer("B5", "B22", "field of a reference", "%s", symName(n.Sym)))
	}
	if recv.Depth > 0 {
		return callsRefuse(n, Defer("B5", "B30", "inherited or outer field", "%s of an enclosing class", symName(n.Sym)))
	}
	if !own(cd.owner, n.Sym) {
		return callsRefuse(n, Defer("B5", "B30", "inherited or outer field", "%s", symName(n.Sym)))
	}
	f, r := decls.Field(cd.owner, n.Sym)
	if r != nil {
		return callsRefuse(n, r)
	}
	if f.Static {
		return callsRefuse(n, Refuse("this.static", "%s", symName(n.Sym)))
	}
	if target && f.Final && !(cd.member.K == "Method" && cd.member.Role == "ctor") {
		return callsRefuse(n, Refuse("final field write", "%s", f.DName))
	}
	for _, imp := range f.Imports {
		addImportEntry(cd.owner, imp)
	}
	if !target && !n.Implicit {
		tag(n, "B3")
	}
	n.DName = f.DName
	// `this.key = key`: a local of the field's D name hides it, so the field keeps `this.`; otherwise it is bare
	recv.Implicit = !sc.visible(f.DName)
	if !recv.Implicit && len(recv.P) != 2 {
		recv.P = append([]int(nil), n.P...)
	}
	return n
}

// static is B3's read of a static field: the class's own by its D name, another type's through its row. A static
// of another type named without its type (a static import, an inherited or outer constant) is B30's or B34's.
func static(cd code, decls Decls, n *Node, target bool) *Node {
	if !own(cd.owner, n.Sym) && span(n) == len(symName(n.Sym)) {
		return callsRefuse(n, Defer("B5", "B30", "inherited or outer field", "%s", symName(n.Sym)))
	}
	f, r := decls.Field(cd.owner, n.Sym)
	if r != nil {
		return callsRefuse(n, r)
	}
	if target {
		switch {
		case f.Final && f.Static && cd.member.K == "Method" && cd.member.Role == "ctor":
			return callsRefuse(n, Refuse("static final write", "%s", f.DName))
		case f.Final:
			return callsRefuse(n, Refuse("final field write", "%s", f.DName))
		}
	}
	for _, imp := range f.Imports {
		addImportEntry(cd.owner, imp)
	}
	if !target && !n.Implicit {
		tag(n, "B3")
	}
	if f.Callee != "" {
		n.Callee = f.Callee
	} else {
		n.DName = f.DName
	}
	return n
}

// addImportEntry records a NAME=symbol import on a type.
func addImportEntry(t *Node, entry string) {
	for _, have := range t.Imports {
		if have == entry {
			return
		}
	}
	t.Imports = append(t.Imports, entry)
	sortStrings(t.Imports)
}

// without is a rule list less one rule.
func without(rules []string, rule string) []string {
	var out []string
	for _, r := range rules {
		if r != rule {
			out = append(out, r)
		}
	}
	return out
}
