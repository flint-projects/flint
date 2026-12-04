// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package buildinit

import (
	"fmt"
	"sort"
	"strings"

	"flint/tools/porter/internal/ir"
)

// maxReasons caps the reasons a summary keeps (the smallest, so the cap is deterministic and monotone).
const maxReasons = 4

// Effects is an A3-lite summary (graalvm-design.md section 2, G2's effect bits) of a method, or of a class's static
// initializer, with everything it calls through the CHA graph.
type Effects struct {
	Unsafe   []string        // why the code can't run at build time (S3), sorted, at most maxReasons
	Reads    map[string]bool // F: non-constant statics read
	Writes   map[string]bool // F: statics assigned
	Triggers map[string]bool // T: types whose initialization the code runs (JLS 12.4.1)
	// Mutates are the objects the code may change beyond a constructor's own fields and arrays it allocated
	// itself: F: for an object a static holds, "*" for any other (a parameter's, a call result's, a field's).
	Mutates map[string]bool
	Allocs  map[string]bool // T: classes allocated
	Lambdas bool            // creates a lambda or method reference object
	// Ret is the exact class of every value the method returns: "" before any return is seen, "?" when unknown.
	Ret string
	// Callees are the summaries the code calls (a method's own effects exclude theirs; Closure adds them).
	Callees []ctxKey
	callee  map[ctxKey]bool
}

// call records a callee.
func (e *Effects) call(m *ir.Node, this string) {
	k := ctxKey{m, this}
	if e.callee == nil {
		e.callee = map[ctxKey]bool{}
	}
	if !e.callee[k] {
		e.callee[k] = true
		e.Callees = append(e.Callees, k)
	}
}

func newEffects() *Effects {
	return &Effects{Reads: map[string]bool{}, Writes: map[string]bool{}, Triggers: map[string]bool{},
		Mutates: map[string]bool{}, Allocs: map[string]bool{}}
}

// merge adds o's effects to e and reports whether e grew.
func (e *Effects) merge(o *Effects) bool {
	if o == nil {
		return false
	}
	grew := false
	for _, set := range [][2]map[string]bool{{e.Reads, o.Reads}, {e.Writes, o.Writes}, {e.Triggers, o.Triggers},
		{e.Mutates, o.Mutates}, {e.Allocs, o.Allocs}} {
		for k := range set[1] {
			if !set[0][k] {
				set[0][k] = true
				grew = true
			}
		}
	}
	for _, r := range o.Unsafe {
		if e.unsafe(r) {
			grew = true
		}
	}
	if o.Lambdas && !e.Lambdas {
		e.Lambdas, grew = true, true
	}
	return grew
}

// unsafe adds a reason, keeping the maxReasons smallest; it reports whether the list changed.
func (e *Effects) unsafe(reason string) bool {
	i := sort.SearchStrings(e.Unsafe, reason)
	if i < len(e.Unsafe) && e.Unsafe[i] == reason {
		return false
	}
	if len(e.Unsafe) >= maxReasons && i >= maxReasons {
		return false
	}
	e.Unsafe = append(e.Unsafe, "")
	copy(e.Unsafe[i+1:], e.Unsafe[i:])
	e.Unsafe[i] = reason
	if len(e.Unsafe) > maxReasons {
		e.Unsafe = e.Unsafe[:maxReasons]
	}
	return true
}

// ctxKey is a method analysed with the exact type of its receiver ("" when unknown): calls on `this` then dispatch
// exactly, which keeps `new HashMap<>().put(..)` from linking every overrider of HashMap's hooks.
type ctxKey struct {
	method *ir.Node
	this   string
}

// Analyzer computes effect summaries over the corpus. Each method (under a receiver type) has a local summary,
// computed once from its body: its own effects and its callees. A class initializer's effects are its local
// summary closed over the callees it reaches (Closure), a breadth-first walk, so the cost is one body walk per
// method plus one traversal per initializer.
type Analyzer struct {
	X      *Index
	Policy *Policy
	local  map[ctxKey]*Effects
	busy   map[ctxKey]bool   // summaries being computed (a recursive Ret question answers "unknown")
	exact  map[string]string // staticExact's memo
	uses   Uses              // for S10's effectively final statics (nil: only Java final ones)
}

// NewAnalyzer is an analyzer over an index.
func NewAnalyzer(x *Index, p *Policy) *Analyzer {
	return &Analyzer{X: x, Policy: p, local: map[ctxKey]*Effects{}, busy: map[ctxKey]bool{},
		exact: map[string]string{}}
}

// Local is a method's own summary under a receiver type.
func (a *Analyzer) Local(m *ir.Node, this string) *Effects {
	k := ctxKey{m, this}
	if e := a.local[k]; e != nil {
		return e
	}
	if a.busy[k] {
		return nil
	}
	a.busy[k] = true
	e := a.body(k)
	delete(a.busy, k)
	a.local[k] = e
	return e
}

// Summary is a method's closed summary.
func (a *Analyzer) Summary(m *ir.Node, this string) *Effects {
	return a.Closure(a.Local(m, this))
}

// Closure is e with the effects of every callee it reaches, breadth-first in call order.
func (a *Analyzer) Closure(e *Effects) *Effects {
	out := newEffects()
	out.merge(e)
	out.Ret = e.Ret
	seen := map[ctxKey]bool{}
	queue := append([]ctxKey(nil), e.Callees...)
	for len(queue) > 0 {
		k := queue[0]
		queue = queue[1:]
		if seen[k] {
			continue
		}
		seen[k] = true
		l := a.Local(k.method, k.this)
		if l == nil {
			continue
		}
		out.merge(l)
		queue = append(queue, l.Callees...)
	}
	return out
}

// body summarizes one method body under its receiver type, reading callees' current summaries.
func (a *Analyzer) body(k ctxKey) *Effects {
	m := k.method
	e := newEffects()
	owner := a.X.Owner[m]
	where := m.Sym
	switch {
	case hasMod(m, "native"):
		e.unsafe("native method " + m.Sym)
		return e
	case m.Body == nil && m.Origin == "mandated" && owner != nil:
		// javac's generated members: a record's accessors read a field, an enum's values() copies its array; a
		// record's equals, hashCode and toString go through ObjectMethods (invokedynamic)
		switch {
		case owner.Node.JavaKind == "record" && len(m.Params) == 0 && m.Name != "hashCode" && m.Name != "toString":
		case owner.Enum() && m.Name == "values":
			e.Allocs["["+owner.Sym] = true
		default:
			e.unsafe("javac's generated " + m.Name + " of " + owner.Sym + " (invokedynamic)")
		}
		return e
	case m.Body == nil:
		e.unsafe("no body: " + m.Sym)
		return e
	}
	w := &walker{a: a, e: e, owner: owner, this: k.this, ctor: m.Role == "ctor", where: where,
		locals: localRoots(m.Body)}
	if m.Role == "ctor" && owner != nil {
		// a constructor runs its class's instance field initializers and instance initializer blocks
		for _, f := range owner.Node.Members {
			switch {
			case f.K == "Field" && !hasMod(f, "static") && f.Init != nil && !owner.Interface():
				w.expr(f.Init)
			case f.K == "Init" && !f.Static:
				w.stmt(f.Body)
			}
		}
	}
	w.stmt(m.Body)
	return e
}

// walker summarizes one body.
type walker struct {
	a      *Analyzer
	e      *Effects
	owner  *Type
	this   string
	ctor   bool
	where  string
	locals map[string]root
	clinit bool // a class's static initializer: stores into its own statics are its job
}

// root is where a reference value comes from, as far as one body can tell.
type root struct {
	kind  int    // rootUnknown, rootFresh, rootThis, rootStatic, rootValue
	typ   string // rootFresh: the exact T: allocated ("" when two allocations differ); rootStatic: the F:
	array bool   // rootFresh: an array
}

const (
	rootUnknown = iota
	rootFresh
	rootThis
	rootStatic
	rootValue
)

// localRoots are each local's root over all its assignments (flow-insensitive: two roots join to unknown, two
// allocations of different types to a fresh object of no exact type).
func localRoots(body *ir.Node) map[string]root {
	out := map[string]root{}
	assigned := map[string]bool{}
	join := func(local string, r root) {
		if !assigned[local] {
			assigned[local] = true
			out[local] = r
			return
		}
		old := out[local]
		switch {
		case old == r:
		case old.kind == rootFresh && r.kind == rootFresh && old.array == r.array:
			out[local] = root{kind: rootFresh, array: r.array}
		default:
			out[local] = root{}
		}
	}
	ir.Walk(body, "", func(_ string, n *ir.Node) bool {
		switch n.K {
		case "Type", "Lambda":
			return false
		case "Var":
			if n.Init != nil {
				join(n.Local, rootOf(n.Init, nil))
			} else {
				join(n.Local, root{kind: rootValue})
			}
		case "Assign":
			if n.Lhs != nil && n.Lhs.K == "Local" {
				join(n.Lhs.Local, rootOf(n.Rhs, nil))
			}
		case "CompoundAssign", "IncDec":
			x := n.Lhs
			if n.K == "IncDec" {
				x = n.X
			}
			if x != nil && x.K == "Local" {
				join(x.Local, root{kind: rootValue})
			}
		case "ForEach", "Catch":
			if n.Var != nil {
				join(n.Var.Local, root{})
			}
		case "InstanceOf":
			if n.Var != nil {
				join(n.Var.Local, root{})
			}
		}
		return true
	})
	return out
}

// rootOf is an expression's root; locals is nil while the locals' roots are being computed.
func rootOf(n *ir.Node, locals map[string]root) root {
	if n == nil {
		return root{}
	}
	switch n.K {
	case "New":
		if n.Decl != nil {
			return root{kind: rootFresh, typ: n.Decl.Sym}
		}
		owner, _, _ := SplitMethod(n.Sym)
		return root{kind: rootFresh, typ: owner}
	case "NewArray":
		return root{kind: rootFresh, array: true}
	case "Lit", "Concat", "Binary", "Unary", "InstanceOf", "ArrayLen", "ClassLit":
		return root{kind: rootValue}
	case "Local":
		if locals != nil {
			if r, ok := locals[n.Local]; ok {
				return r
			}
		}
		return root{}
	case "This":
		if n.Depth == 0 {
			return root{kind: rootThis}
		}
	case "GetStatic":
		return root{kind: rootStatic, typ: n.Sym}
	case "Cast":
		return rootOf(n.X, locals)
	case "Conv":
		if n.Kind == "box" || n.Kind == "string" {
			return root{kind: rootValue}
		}
		return rootOf(n.X, locals)
	case "Assign":
		return rootOf(n.Rhs, locals)
	case "Cond":
		t, f := rootOf(n.Then, locals), rootOf(n.Else, locals)
		if t == f {
			return t
		}
	}
	return root{}
}

func (w *walker) root(n *ir.Node) root {
	if n != nil && n.K == "Call" && (n.Dispatch == "static" || n.Dispatch == "special") {
		if t := w.a.retOf(n.Sym); t != "" {
			return root{kind: rootFresh, typ: t}
		}
	}
	return rootOf(n, w.locals)
}

// retOf is the exact class a directly called method returns ("" when unknown).
func (a *Analyzer) retOf(sym string) string {
	m := a.X.Methods[sym]
	if m == nil || m.Body == nil {
		return ""
	}
	if s := a.Local(m, ""); s != nil && s.Ret != "?" {
		return s.Ret
	}
	return ""
}

func (w *walker) stmt(n *ir.Node) {
	if n == nil {
		return
	}
	switch n.K {
	case "Return":
		if n.X != nil {
			r := w.root(n.X)
			t := "?"
			if r.kind == rootFresh && r.typ != "" {
				t = r.typ
			}
			switch w.e.Ret {
			case "":
				w.e.Ret = t
			case t:
			default:
				w.e.Ret = "?"
			}
		}
	case "LocalClass":
		return // its members run when called (indexed as their own type)
	case "Refused":
		w.e.unsafe("refused " + n.Form + " in " + w.where)
		return
	case "Synchronized":
		w.expr(n.Lock)
		w.stmt(n.Body)
		return
	}
	for _, c := range n.Children() {
		if c.Node.K == "Type" {
			continue
		}
		if isExpr(c.Node) {
			w.expr(c.Node)
		} else {
			w.stmt(c.Node)
		}
	}
}

// isExpr reports whether a node kind is an expression.
func isExpr(n *ir.Node) bool {
	spec := ir.Spec(n.K)
	return spec != nil && spec.Category == ir.Expr
}

func (w *walker) expr(n *ir.Node) {
	if n == nil {
		return
	}
	e := w.e
	switch n.K {
	case "Refused":
		e.unsafe("refused " + n.Form + " in " + w.where)
		return
	case "Lambda", "MethodRef":
		e.Lambdas = true
		if n.K == "MethodRef" && n.Recv != nil {
			w.expr(n.Recv)
		}
		return // the body runs when the object is called, through an interface call
	case "GetStatic":
		if n.C == "" {
			w.static(n.Sym, false)
		}
	case "Assign", "CompoundAssign", "IncDec":
		lhs := n.Lhs
		if n.K == "IncDec" {
			lhs = n.X
		}
		w.store(lhs)
		if lhs != nil {
			switch lhs.K {
			case "GetStatic":
				// the field itself is written, not read (a compound assignment also reads it)
				if n.K != "Assign" {
					w.static(lhs.Sym, false)
				}
			case "GetField":
				w.expr(lhs.Recv)
			case "ArrayGet":
				w.expr(lhs.X)
				w.expr(lhs.I)
			}
		}
		w.expr(n.Rhs)
		return
	case "New":
		w.alloc(n)
	case "NewArray":
	case "Call":
		w.call(n)
	}
	for _, c := range n.Children() {
		if c.Node.K == "Type" {
			continue
		}
		if c.Field == "decl" {
			continue
		}
		if isExpr(c.Node) {
			w.expr(c.Node)
		} else {
			w.stmt(c.Node)
		}
	}
}

// static records a read of a static field.
func (w *walker) static(sym string, write bool) {
	f := w.a.X.Fields[sym]
	owner, _, _ := SplitField(sym)
	if f != nil && f.C != "" {
		return // a constant variable: javac folded it, and reading it triggers nothing (JLS 12.4.1)
	}
	if write {
		w.e.Writes[sym] = true
	} else {
		w.e.Reads[sym] = true
	}
	if w.owner == nil || owner != w.owner.Sym {
		w.e.Triggers[owner] = true
	}
	if f == nil && w.a.X.Types[owner] == nil {
		w.e.unsafe("reads " + sym + " outside the corpus")
	}
}

// store records an assignment's target.
func (w *walker) store(lhs *ir.Node) {
	if lhs == nil {
		return
	}
	switch lhs.K {
	case "GetStatic":
		w.static(lhs.Sym, true)
		if !w.clinit || w.owner == nil {
			// a static written outside an initializer: order matters to its readers (S10 decides the field's
			// form; for the code it is a static write)
		}
	case "GetField":
		r := w.root(lhs.Recv)
		switch {
		case r.kind == rootThis && w.ctor:
		case r.kind == rootFresh:
		case r.kind == rootStatic:
			w.e.Mutates[r.typ] = true
		default:
			w.e.Mutates["*"] = true
		}
	case "ArrayGet":
		r := w.root(lhs.X)
		switch {
		case r.kind == rootFresh:
		case r.kind == rootStatic:
			w.e.Mutates[r.typ] = true
		default:
			w.e.Mutates["*"] = true
		}
	}
}

// alloc records `new C(...)`: C is initialized first, and its constructor runs on the new object.
func (w *walker) alloc(n *ir.Node) {
	x := w.a.X
	owner, _, _ := SplitMethod(n.Sym)
	if n.Decl != nil {
		owner = n.Decl.Sym
	}
	w.e.Allocs[owner] = true
	if w.owner == nil || owner != w.owner.Sym {
		w.e.Triggers[owner] = true
	}
	if f := w.a.Policy.ForbiddenType(x, owner); f != "" {
		w.e.unsafe("allocates a " + f + " (S5) in " + w.where)
	}
	ctor := x.Methods[n.Sym]
	if n.Decl != nil {
		// an anonymous class: its constructor is implicit; its instance initializers run on the new object
		if t := x.Types[n.Decl.Sym]; t != nil {
			for _, m := range t.Node.Members {
				if m.K == "Method" && m.Role == "ctor" {
					ctor = m
				}
			}
			if ctor == nil {
				for _, f := range t.Node.Members {
					if f.K == "Field" && f.Init != nil && !hasMod(f, "static") {
						w.expr(f.Init)
					}
				}
				w.callSym(n.Sym, owner)
				return
			}
		}
	}
	if ctor == nil {
		w.callSym(n.Sym, owner)
		return
	}
	w.e.call(ctor, owner)
}

// staticExact is the exact class a static holds when its only assignment is its initializer, a `new C(..)` of a
// named class, and it is final or effectively final ("" otherwise).
func (a *Analyzer) staticExact(sym string) string {
	if v, ok := a.exact[sym]; ok {
		return v
	}
	out := ""
	f := a.X.Fields[sym]
	final := f != nil && (hasMod(f, "final") || a.uses != nil && !hasMod(f, "public") && !hasMod(f, "protected") &&
		!a.uses.WrittenOutsideInit(sym))
	switch {
	case !final || f.Init == nil:
	case f.Init.K == "New" && f.Init.Decl == nil:
		out, _, _ = SplitMethod(f.Init.Sym)
	case f.Init.K == "Call" && (f.Init.Dispatch == "static" || f.Init.Dispatch == "special"):
		// a factory's exact result: not memoized, it settles with the factory's summary
		return a.retOf(f.Init.Sym)
	}
	a.exact[sym] = out
	return out
}

// callSym handles a call whose target is not a corpus method with a body.
func (w *walker) callSym(sym, exact string) {
	x := w.a.X
	if m := x.Methods[sym]; m != nil {
		w.e.call(m, exact)
		return
	}
	owner, name, _ := SplitMethod(sym)
	if x.Types[owner] != nil {
		if name == "<init>" {
			// an implicit constructor javac didn't record: the superclass's no-argument constructor and the
			// instance initializers
			t := x.Types[owner]
			for _, f := range t.Node.Members {
				if f.K == "Field" && f.Init != nil && !hasMod(f, "static") {
					w.expr(f.Init)
				}
			}
			if t.Super != "" {
				w.callSym("M:"+strings.TrimPrefix(t.Super, "T:")+".<init>()V", exact)
			}
			return
		}
		w.e.unsafe("calls " + sym + ", which the corpus doesn't declare")
		return
	}
	if w.a.Policy.PureCall(sym) {
		return
	}
	w.e.unsafe("calls " + sym + " outside the corpus")
}

// call records a method call: the policy's unsafe calls, then the CHA targets (exact on a fresh receiver or on
// `this` under a known receiver type).
func (w *walker) call(n *ir.Node) {
	x := w.a.X
	if w.a.Policy.ValueCall(n.Sym) {
		return // CL83: a String value method, as the compiled tree's runtime and the simulator hold it
	}
	if p := w.a.Policy.UnsafeCall(n.Sym); p != "" {
		w.e.unsafe("calls " + n.Sym + " (S3: " + strings.TrimSuffix(p, "(") + ")")
		return
	}
	if w.a.Policy.HandleCall(n.Sym) {
		return // R29: the handle and the call that makes it disappear
	}
	if w.a.Policy.AccessCall(n.Sym) {
		w.e.Mutates["*"] = true // B47: a field access on the object the call names
		return
	}
	owner, name, desc := SplitMethod(n.Sym)
	key := name + params(desc)
	switch n.Dispatch {
	case "static":
		if w.owner == nil || owner != w.owner.Sym {
			w.e.Triggers[owner] = true
		}
		w.callSym(n.Sym, "")
		return
	case "special", "super":
		this := w.this
		if n.Recv != nil && n.Recv.K != "This" {
			if r := w.root(n.Recv); r.kind == rootFresh {
				this = r.typ
			} else {
				this = ""
			}
		}
		if n.Dispatch == "super" {
			if m := x.Resolve(owner, key); m != nil {
				w.e.call(m, this)
				return
			}
		}
		w.callSym(n.Sym, this)
		return
	}
	// virtual or interface
	recv := root{kind: rootThis}
	if n.Recv != nil {
		recv = w.root(n.Recv)
	}
	exact := ""
	switch {
	case recv.kind == rootFresh && recv.typ != "":
		exact = recv.typ
	case recv.kind == rootThis && w.this != "":
		exact = w.this
	case recv.kind == rootStatic:
		exact = w.a.staticExact(recv.typ)
	}
	if exact != "" && x.Types[exact] != nil {
		m := x.Resolve(exact, key)
		if m == nil {
			w.e.unsafe(fmt.Sprintf("calls %s on a %s, which has no implementation", n.Sym,
				strings.TrimPrefix(exact, "T:")))
			return
		}
		w.e.call(m, exact)
		return
	}
	if x.Types[owner] == nil {
		if w.a.Policy.PureCall(n.Sym) {
			return
		}
		w.e.unsafe("calls " + n.Sym + " outside the corpus")
		return
	}
	// The extension policy's open types don't matter here: an initializer has no parameters, and every object it
	// reaches is one a corpus initializer allocated at build time (reflection, Class.forName and ServiceLoader, the
	// ways to bring in another class, are unsafe calls). So the cone of the corpus's own subtypes is complete.
	targets, _ := x.Targets(n.Sym)
	if len(targets) == 0 {
		w.e.unsafe("calls " + n.Sym + ", which no class of the corpus implements")
		return
	}
	for _, m := range targets {
		// the receiver may be any class of the cone that inherits m: `this` isn't exact inside it
		w.e.call(m, "")
	}
}

// ClinitAll summarizes the static initializers of types, each closed over its callees.
func (a *Analyzer) ClinitAll(types []*Type) map[string]*Effects {
	out := map[string]*Effects{}
	for _, t := range types {
		out[t.Sym] = a.Closure(a.clinit(t))
	}
	return out
}

// clinitBodies are a class's static initializer: its non-constant static field initializers, static blocks and enum
// constants in source order (JLS 12.4.2 step 9), with handle fields left out (R29 removes them).
func (a *Analyzer) clinitBodies(t *Type) []*ir.Node {
	var bodies []*ir.Node
	for _, m := range t.Node.Members {
		switch {
		case m.K == "Field" && m.Init != nil && (hasMod(m, "static") || t.Interface()) && m.C == "":
			if a.Policy.HandleField(m) {
				continue
			}
			bodies = append(bodies, m.Init)
		case m.K == "Init" && m.Static:
			bodies = append(bodies, m.Body)
		case m.K == "EnumConstant" && m.Init != nil:
			bodies = append(bodies, m.Init)
		}
	}
	return bodies
}

// clinit summarizes one class's static initializer with its callees' current summaries.
func (a *Analyzer) clinit(t *Type) *Effects {
	e := newEffects()
	w := &walker{a: a, e: e, owner: t, where: t.Sym, clinit: true, locals: map[string]root{}}
	bodies := a.clinitBodies(t)
	for _, b := range bodies {
		for k, v := range localRoots(b) {
			w.locals[k] = v
		}
	}
	for _, b := range bodies {
		if isExpr(b) {
			w.expr(b)
		} else {
			w.stmt(b)
		}
	}
	return e
}
