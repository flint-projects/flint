// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"strconv"
	"strings"
	"sync"
	"sync/atomic"

	"flint/tools/porter/internal/body"
)

// B50, lambdas and method references (J1 of the Java forms; J2ObjC's LambdaRewriter with its captures from
// OuterReferenceResolver, re-implemented from coordination notes/engine-reports/j2objc-passes.md §2.2).
//
// Each functional expression becomes a class implementing its target interface with one method, the functional
// descriptor's, declared just before the statement that evaluates it (a D declaration evaluates nothing, so its
// place changes no order):
//
//	static final class Lambda1 : TemporalAdjuster
//	{
//	    int ordinal;                                   // one field per captured local, holding its value
//	    this(int ordinal) { this.ordinal = ordinal; }
//	    Temporal adjustInto(Temporal temporal) { ... } // the lambda's body, lowered by every body pass
//	}
//	... new Lambda1(ordinal) ...
//
// The class is `static`: no D frame pointer and no closure. Java captures values, not variables, so copying the
// effectively final values into fields is Java's semantics and allocates nothing beyond the object (a D delegate
// literal would capture the frame, a GC closure unless `scope`). A lambda that uses the enclosing instance gets an
// `outer_` field, and every `this` in its body (explicit, or the implicit receiver of a field or method) is
// `outer_`. The body is lowered with the enclosing member's facts, so names resolve as Java resolves them in a
// lambda; a refusal inside the body is the member's first refusal.
//
// The capture shapes and their D forms (compiler-ir.md 1.18 holds the table and the delegate and functor cases):
// no capture, a class without fields; effectively final locals, one field each; the enclosing instance, `outer_`.
// Method references are the same class with the body Java's forms give (static: a forwarding call; unbound: the
// first parameter is the receiver; `this::m`: a call on outer_; `T::new`, `T[]::new`: a creation). A bound receiver
// other than this (evaluated once at creation, a NullPointerException there when null) and `super::m` stay refused.

// localFloor keeps a lambda's synthetic method from numbering a local the enclosing member already uses: the body
// passes take their fresh locals from nextLocal, which reads this floor first.
var localFloor sync.Map // *Node (a synthetic method) -> int

// anonymous numbers the classes of functional expressions without a source position.
var anonymous atomic.Int64

func floorOf(m *Node) int {
	if v, ok := localFloor.Load(m); ok {
		return v.(int)
	}
	return 0
}

// lambdaDecls are the enclosing member's facts with the functional method's own parameter names.
type lambdaDecls struct {
	Decls
	method *Node
	names  []string
}

func (l *lambdaDecls) ParamNames(owner, method *Node) []string {
	if method == l.method {
		return l.names
	}
	return l.Decls.ParamNames(owner, method)
}

// functionals replaces the lambdas and method references among s's own expressions (not those of the statements
// nested in it) by B50's class instances, and returns the class declarations that go before s.
func (d *desugar) functionals(s *Node) []*Node {
	if s == nil || s.K == "Refused" || s.K == "LocalClass" {
		return nil
	}
	var decls []*Node
	var visit func(n *Node) *Node
	visit = func(n *Node) *Node {
		if n == nil || n.K == "Refused" || n.K == "LocalClass" {
			return n
		}
		if n.K == "New" && n.Decl != nil {
			// B49: an anonymous class, declared before the statement
			if len(n.Args) > 0 || n.Outer != nil {
				return refused(n, Defer("B6", "R13", "anonymous class", "with constructor arguments"), DesugarName)
			}
			decl, args, r := d.localClass(n.Decl)
			if r != nil {
				return refused(n, r, DesugarName)
			}
			ld := &Node{K: "LocalClass", Decl: decl, Line: n.Line, Implicit: true, By: DesugarName}
			tag(ld, "B49")
			decls = append(decls, ld)
			out := &Node{K: "DNew", Callee: decl.DName, Args: args, T: n.T, P: n.P, Parens: n.Parens,
				Implicit: n.Implicit, By: DesugarName}
			tag(out, "B49")
			return out
		}
		if n.K == "New" && d.locals != nil {
			if made := d.locals[symOwner(n.Sym)]; made != nil {
				// B49: a creation of a local class, its captures after its own (no) arguments
				if len(n.Args) > 0 || n.Outer != nil {
					return refused(n, Defer("B6", "R13", "local class", "a constructor with arguments"), DesugarName)
				}
				var args []*Node
				for _, a := range made.args {
					args = append(args, copyNode(a))
				}
				out := &Node{K: "DNew", Callee: made.decl.DName, Args: args, T: n.T, P: n.P, Parens: n.Parens,
					Implicit: n.Implicit, By: DesugarName}
				tag(out, "B49")
				return out
			}
		}
		if n.K == "Lambda" || n.K == "MethodRef" {
			out, decl := d.functional(n)
			if decl != nil {
				decls = append(decls, decl)
			}
			return out
		}
		for _, ch := range n.Children() {
			if sp := Spec(ch.Node.K); sp != nil && sp.Category == Expr {
				n.setChild(ch, visit(ch.Node))
			}
		}
		return n
	}
	for _, ch := range s.Children() {
		if sp := Spec(ch.Node.K); sp != nil && sp.Category == Expr {
			s.setChild(ch, visit(ch.Node))
		}
	}
	return decls
}

// declaredType is the Java type a local symbol is declared with in the member, or "".
func declaredType(m *Node, local string) string {
	t := ""
	Walk(m, "", func(_ string, n *Node) bool {
		if t != "" || n.K == "Type" && n != m {
			return false // CL76: a class lowered into the body (B49, B50) numbers its own locals
		}
		if (n.K == "Param" || n.K == "Var") && n.Local == local {
			t = n.Type
		}
		return true
	})
	return t
}

// declaredName is the Java name a local symbol is declared with in the member, or "".
func declaredName(m *Node, local string) string {
	name := ""
	Walk(m, "", func(_ string, n *Node) bool {
		if name != "" || n.K == "Type" && n != m {
			return false // CL76: a class lowered into the body (B49, B50) numbers its own locals
		}
		if (n.K == "Param" || n.K == "Var") && n.Local == local {
			name = n.Name
		}
		return true
	})
	return name
}

func (d *desugar) refuseFunctional(n *Node, r *Refusal) (*Node, *Node) {
	return refused(n, r, DesugarName), nil
}

// functional is B50 for one lambda or method reference: its replacement (a creation, or a Refused node) and the
// declaration of its class.
func (d *desugar) functional(n *Node) (*Node, *Node) {
	cd, decls := d.cd, d.decls
	if cd.member.K != "Method" && cd.member.K != "Init" {
		return d.refuseFunctional(n, Defer("B6", "R9", "lambda or method reference", "in an initializer"))
	}
	ifaceD, imports, r := decls.TypeD(cd.owner, cd.member, n.Iface)
	if r != nil {
		return d.refuseFunctional(n, r)
	}
	if n.Returns == "" {
		return d.refuseFunctional(n, Defer("B6", "R9", "lambda or method reference",
			"javac gives no method type for %s (a wildcard target)", n.Iface))
	}
	_, name, desc := splitMethodSym(n.Method)
	*d.classes++
	cls := "Lambda" + strconv.Itoa(*d.classes)
	// the class's symbol is unique in the unit (I9): the expression's offset in the source names it
	at := -1
	if len(n.P) == 2 {
		at = n.P[0]
	}
	if at < 0 {
		at = int(anonymous.Add(1)) + 1<<30
	}
	bin := strings.TrimPrefix(cd.owner.Sym, "T:") + "$" + cls + "$" + strconv.Itoa(at)
	m := &Node{K: "Method", Role: "method", Sym: "M:" + bin + "." + name + desc, Name: name, Returns: n.Returns,
		TypeParams: cd.member.TypeParams, Line: n.Line, P: n.P, Implicit: true, By: DesugarName}
	if contains(cd.member.Mods, "static") {
		m.Mods = []string{"static"}
	}
	capturesThis := n.CapturesThis
	var captures []string
	switch n.K {
	case "Lambda":
		captures = n.Captures
		m.Params = n.Params
		switch b := n.Body; {
		case b == nil:
			return d.refuseFunctional(n, Defer("B6", "R9", "lambda", "without a body"))
		case b.K == "Block":
			m.Body = b
		case n.Returns == "V":
			m.Body = &Node{K: "Block", Stmts: []*Node{{K: "ExprStmt", X: b, P: b.P, Implicit: true, By: DesugarName}},
				Implicit: true, By: DesugarName}
		default:
			m.Body = &Node{K: "Block", Stmts: []*Node{{K: "Return", X: b, P: b.P, Implicit: true, By: DesugarName}},
				Implicit: true, By: DesugarName}
		}
	case "MethodRef":
		body, this, r := d.reference(n, m)
		if r != nil {
			return d.refuseFunctional(n, r)
		}
		m.Body, capturesThis = body, this
	}
	// the method's parameters: their D names are the functional method's own (R19)
	var names []string
	for _, p := range m.Params {
		names = append(names, body.DName(p.Name))
	}
	floor := nextLocal(cd.member)
	if f := floorOf(cd.member); f > floor {
		floor = f
	}
	if d.next > floor {
		floor = d.next
	}
	localFloor.Store(m, floor)
	defer localFloor.Delete(m)
	sub := code{owner: cd.owner, member: m}
	ld := &lambdaDecls{Decls: decls, method: m, names: names}
	desugarWith(sub, ld, d.classes, append([]*Node{cd.member}, d.enclosing...))
	convertCode(sub, ld)
	operatorsCode(sub, ld)
	callsCode(sub, ld)
	nullsCode(sub, ld)
	arraysCode(sub, ld)
	controlCode(sub, ld)
	orderCode(sub, ld)
	if first := FirstRefusal(m); first != nil {
		out := *first
		out.P, out.Implicit, out.By = n.P, n.Implicit, DesugarName
		return &out, nil
	}
	// every node of the method was made by B50's lowering, inside desugar (I6)
	Walk(m, "", func(_ string, x *Node) bool {
		if x.By != "" {
			x.By = DesugarName
		}
		return true
	})
	for _, rule := range m.Rules {
		if !contains(cd.member.Rules, rule) {
			cd.member.Rules = append(cd.member.Rules, rule) // a documented difference the lambda's body carries
			sortRules(cd.member.Rules)
		}
	}
	// the class: one field per capture, the constructor that copies them, the method
	t := &Node{K: "Type", Sym: "T:" + bin, Name: cls, JavaKind: "class", Nesting: "local", DKind: "class", DName: cls,
		DMods: []string{"static", "final"}, Bases: []string{ifaceD}, Line: n.Line, Implicit: true, By: DesugarName}
	tag(t, "B50")
	if libMode(decls) {
		// ADR-038 decision 2: every compiled class extends the root class, a lambda's too; R3: through its
		// interface's adapter when the interface has default methods
		base, imps, r := adapterOf(decls, cd.owner, n.Iface)
		if r != nil {
			return d.refuseFunctional(n, r)
		}
		if base != "" {
			t.Bases = []string{base}
			markAdapter(t, base)
		} else {
			if base, imps, r = decls.TypeD(cd.owner, nil, sigObject); r != nil {
				return d.refuseFunctional(n, r)
			}
			t.Bases = append([]string{base}, t.Bases...)
		}
		imports = append(imports, imps...)
	}
	for _, imp := range imports {
		addImportEntry(cd.owner, imp)
	}
	type field struct{ name, sig, d string }
	var fields []field
	var args []*Node
	fieldOf := map[string]string{} // captured local -> its field's D name
	for _, c := range captures {
		jt, jn := "", ""
		for _, scope := range append([]*Node{cd.member}, d.enclosing...) {
			if jt == "" {
				jt, jn = declaredType(scope, c), declaredName(scope, c)
			}
		}
		if jt == "" || jn == "" {
			return d.refuseFunctional(n, Defer("B6", "R9", "lambda", "captures %s, which the member doesn't declare", c))
		}
		td, imps, r := decls.TypeD(cd.owner, cd.member, jt)
		if r != nil {
			return d.refuseFunctional(n, r)
		}
		for _, imp := range imps {
			addImportEntry(cd.owner, imp)
		}
		fields = append(fields, field{body.DName(jn), jt, td})
		fieldOf[c] = body.DName(jn)
		args = append(args, &Node{K: "Local", Local: c, T: jt, Implicit: true, By: DesugarName})
	}
	if capturesThis {
		self := typeSig(cd.owner)
		if libMode(decls) && len(cd.owner.TypeParams) > 0 {
			// the whole-library compile declares a generic type as a template: `this` is the instance its own type
			// parameters make
			var args []string
			for _, tp := range cd.owner.TypeParams {
				args = append(args, "T"+tp.Name+";")
			}
			self = strings.TrimSuffix(self, ";") + "<" + strings.Join(args, "") + ">;"
		}
		td, imps, r := decls.TypeD(cd.owner, cd.member, self)
		if r != nil {
			return d.refuseFunctional(n, r)
		}
		for _, imp := range imps {
			addImportEntry(cd.owner, imp)
		}
		fields = append(fields, field{"outer_", typeSig(cd.owner), td})
		args = append(args, &Node{K: "This", T: typeSig(cd.owner), Implicit: true, By: DesugarName})
		if r := d.outerThis(m, ld); r != nil {
			return d.refuseFunctional(n, r)
		}
	}
	// the captured locals the body reads are the class's fields
	m.Body = rewrite(m.Body, func(x *Node) *Node {
		if x.K == "Local" {
			if f, ok := fieldOf[x.Local]; ok {
				return &Node{K: "DSym", Callee: f, T: x.T, P: x.P, Parens: x.Parens, Implicit: x.Implicit, By: DesugarName}
			}
		}
		return x
	})
	if r := d.capturedDeclarations(m.Body, fieldOf); r != nil {
		return d.refuseFunctional(n, r)
	}
	if len(fields) > 0 {
		ctor := &Node{K: "Method", Role: "ctor", Sym: "M:" + bin + ".<init>()V", Name: "<init>", Implicit: true,
			By: DesugarName, Body: &Node{K: "Block", Implicit: true, By: DesugarName}}
		for i, f := range fields {
			local := "L" + strconv.Itoa(i)
			fn := &Node{K: "Field", Sym: "F:" + bin + "." + f.name + ":" + Erase(f.sig, nil), Name: f.name, Type: f.sig,
				DType: f.d, DName: f.name, Implicit: true, By: DesugarName}
			t.Members = append(t.Members, fn)
			ctor.Params = append(ctor.Params, &Node{K: "Param", Local: local, Name: f.name, Type: f.sig, DType: f.d,
				DName: f.name, Implicit: true, By: DesugarName})
			this := &Node{K: "DSym", Callee: "this", T: "L" + strings.ReplaceAll(bin, ".", "/") + ";", Implicit: true,
				By: DesugarName}
			lhs := &Node{K: "DMember", X: this, DName: f.name, T: f.sig, Implicit: true, By: DesugarName}
			rhs := &Node{K: "Local", Local: local, T: f.sig, Implicit: true, By: DesugarName}
			ctor.Body.Stmts = append(ctor.Body.Stmts, &Node{K: "ExprStmt", X: &Node{K: "Assign", Lhs: lhs, Rhs: rhs,
				T: f.sig, Implicit: true, By: DesugarName}, Implicit: true, By: DesugarName})
		}
		if libMode(decls) {
			// a class nested in a function takes no attribute from the module's `@safe:`, and D infers none for a
			// constructor outside a template: the @safe method creating the lambda calls it
			ctor.Attrs = []string{"@safe"}
		}
		t.Members = append(t.Members, ctor)
	}
	m.DName = body.DName(name)
	if n.Returns == "V" {
		m.DType = "void"
	} else {
		rd, imps, r := decls.TypeD(cd.owner, cd.member, n.Returns)
		if r != nil {
			return d.refuseFunctional(n, r)
		}
		for _, imp := range imps {
			addImportEntry(cd.owner, imp)
		}
		m.DType = rd
	}
	for i, p := range m.Params {
		pd, imps, r := decls.TypeD(cd.owner, cd.member, p.Type)
		if r != nil {
			return d.refuseFunctional(n, r)
		}
		for _, imp := range imps {
			addImportEntry(cd.owner, imp)
		}
		p.DType, p.DName = pd, names[i]
	}
	m.TypeParams, m.Mods = nil, nil
	t.Members = append(t.Members, m)
	decl := &Node{K: "LocalClass", Decl: t, Line: n.Line, Implicit: true, By: DesugarName}
	tag(decl, "B50")
	out := &Node{K: "DNew", Callee: cls, Args: args, T: n.T, P: n.P, Parens: n.Parens, Implicit: n.Implicit,
		By: DesugarName}
	tag(out, "B50")
	return out, decl
}

// capturedDeclarations refuses a body that still names a captured local it doesn't read through its field (a
// write, which Java forbids, or a declaration the passes moved).
func (d *desugar) capturedDeclarations(b *Node, fieldOf map[string]string) *Refusal {
	var r *Refusal
	Walk(b, "", func(_ string, x *Node) bool {
		if r != nil || x.K == "Type" {
			return false
		}
		if _, ok := fieldOf[x.Local]; ok && x.Local != "" {
			r = Defer("B6", "R9", "lambda", "a captured local %s in a %s", x.Local, x.K)
		}
		return true
	})
	return r
}

// outerThis rewrites the enclosing instance a lowered lambda body uses as the class's outer_ field: an explicit or
// implicit `this` (a field's receiver), D's `this` of a binding, and the implicit receiver of an instance method.
func (d *desugar) outerThis(m *Node, decls Decls) *Refusal {
	var r *Refusal
	outer := func(t string, depth int) *Node {
		return &Node{K: "DSym", Callee: "outer_" + strings.Repeat(".outer", depth), T: t, Implicit: true, By: DesugarName}
	}
	m.Body = rewrite(m.Body, func(x *Node) *Node {
		switch x.K {
		case "This":
			return keepParens(x, outer(x.T, x.Depth))
		case "DSym":
			switch x.Callee {
			case "this":
				return keepParens(x, outer(x.T, 0))
			case "super":
				r = Defer("B6", "R9", "lambda", "super in a lambda's body (the enclosing class's superclass)")
			}
		case "DCall":
			if x.Recv == nil && x.Sym != "" && x.Text == "" {
				if f, why := decls.Callee(d.cd.owner, x.Sym, "this"); why == nil && !f.Static {
					x.Recv = outer(typeSig(d.cd.owner), 0)
				}
			}
		case "Access":
			if x.Recv == nil {
				r = Defer("B6", "R9", "lambda", "an R28 forwarder of the enclosing instance")
			}
		}
		return x
	})
	return r
}

// reference is a method reference's body and whether it uses the enclosing instance (`this::m`).
func (d *desugar) reference(n *Node, m *Node) (*Node, bool, *Refusal) {
	for i, t := range n.Types {
		m.Params = append(m.Params, &Node{K: "Param", Local: "", Name: "p" + strconv.Itoa(i), Type: t, Implicit: true,
			By: DesugarName})
	}
	// fresh locals above the enclosing member's, as a lambda's own parameters are
	base := nextLocal(d.cd.member)
	if d.next > base {
		base = d.next
	}
	for i, p := range m.Params {
		p.Local = "L" + strconv.Itoa(base+i)
	}
	if d.next < base+len(m.Params) {
		if d.next == 0 {
			d.next = nextLocal(d.cd.member)
		}
		d.next = base + len(m.Params)
	}
	param := func(i int) *Node {
		return &Node{K: "Local", Local: m.Params[i].Local, T: m.Params[i].Type, Implicit: true, By: DesugarName}
	}
	_, _, targetDesc := splitMethodSym(n.Sym)
	targetRet := ""
	if i := strings.LastIndex(targetDesc, ")"); i >= 0 {
		targetRet = targetDesc[i+1:]
	}
	var call *Node
	this := false
	argsFrom := func(k int) []*Node {
		var out []*Node
		for i := k; i < len(m.Params); i++ {
			out = append(out, param(i))
		}
		return out
	}
	switch n.Kind {
	case "static":
		call = &Node{K: "Call", Sym: n.Sym, Dispatch: "static", Args: argsFrom(0), T: n.Returns}
	case "unbound":
		if len(m.Params) == 0 {
			return nil, false, Defer("B6", "R9", "method reference", "an unbound reference without a receiver")
		}
		call = &Node{K: "Call", Sym: n.Sym, Dispatch: "virtual", Recv: param(0), Args: argsFrom(1), T: n.Returns}
	case "bound":
		if n.Recv == nil || n.Recv.K != "This" || n.Recv.Depth != 0 {
			return nil, false, Defer("B6", "R9", "method reference", "bound to an expression (evaluated once at "+
				"creation, a NullPointerException there)")
		}
		this = true
		recv := &Node{K: "This", T: n.Recv.T, Implicit: true, By: DesugarName}
		call = &Node{K: "Call", Sym: n.Sym, Dispatch: "virtual", Recv: recv, Args: argsFrom(0), T: n.Returns}
	case "ctor":
		call = &Node{K: "New", Sym: n.Sym, Args: argsFrom(0), T: n.Returns}
		targetRet = Erase(n.Returns, nil)
	case "array_ctor":
		if len(m.Params) != 1 {
			return nil, false, Defer("B6", "R9", "method reference", "an array constructor with %d parameters",
				len(m.Params))
		}
		call = &Node{K: "NewArray", Dims: []*Node{param(0)}, T: n.Returns}
		targetRet = n.Returns
	default:
		return nil, false, Defer("B6", "R9", "method reference", "%s::%s", n.Kind, symName(n.Sym))
	}
	call.Implicit, call.By, call.P = true, DesugarName, n.P
	// javac records no conversion for a method reference: its parameter and result types must be the target's
	if call.K == "Call" || call.K == "New" {
		params := descPieces(targetDesc)
		args := call.Args
		if len(params) != len(args) {
			return nil, false, Defer("B6", "R9", "method reference", "%s takes %d arguments for %d parameters (varargs)",
				symName(n.Sym), len(params), len(args))
		}
		for i, p := range params {
			if Erase(args[i].T, nil) != p {
				return nil, false, Defer("B6", "R9", "method reference", "%s's parameter %s for %s (a conversion)",
					symName(n.Sym), p, args[i].T)
			}
		}
	}
	if n.Returns != "V" && targetRet != "" && Erase(n.Returns, nil) != targetRet {
		return nil, false, Defer("B6", "R9", "method reference", "%s returns %s for %s (a conversion)", symName(n.Sym),
			targetRet, n.Returns)
	}
	var st *Node
	if n.Returns == "V" {
		st = &Node{K: "ExprStmt", X: call, Implicit: true, By: DesugarName}
	} else {
		st = &Node{K: "Return", X: call, Implicit: true, By: DesugarName}
	}
	return &Node{K: "Block", Stmts: []*Node{st}, Implicit: true, By: DesugarName}, this, nil
}

// descPieces are a method descriptor's parameter descriptors, in order.
func descPieces(desc string) []string {
	var out []string
	if !strings.HasPrefix(desc, "(") {
		return nil
	}
	for i := 1; i < len(desc) && desc[i] != ')'; {
		j := i
		for j < len(desc) && desc[j] == '[' {
			j++
		}
		if j < len(desc) && desc[j] == 'L' {
			j += strings.IndexByte(desc[j:], ';')
		}
		out = append(out, desc[i:j+1])
		i = j + 1
	}
	return out
}
