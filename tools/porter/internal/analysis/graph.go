// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package analysis

import (
	"strconv"
	"strings"
	"sync"

	"flint/tools/porter/internal/ir"
)

// Graph construction (graalvm-design.md section 5.1, step 1): each method's stage-J code becomes a template of type
// flows, built once per method and in parallel. A template names universe IDs only (the universe is complete before
// construction, so workers read it and never write it); the solver instantiates a template when its method becomes
// reachable. FIR stage J is a tree, not SSA: each local has one flow, merged over its assignments.

// tflow is one flow of a template: a value of an erased declared type, filtered by it.
type tflow struct {
	declared TypeID
	nonNull  bool // a pattern binding or instanceof variable: null never reaches it
}

// tsource seeds a flow: an allocation of an exact type, null, or an open value.
type tsource struct {
	flow int32
	typ  TypeID // an allocation (none: no type)
	null bool
	open bool
}

type tfield struct {
	field FieldID
	flow  int32 // the value loaded or stored
	store bool
}

type tarray struct {
	arr, val int32
	store    bool
}

type tinvoke struct {
	site     *ir.Node
	target   MethodID
	direct   bool // static, special and super dispatch: bound to target
	recv     int32
	args     []int32
	ret      int32
	implicit bool // a call the source doesn't spell (string conversion, for-each, try-with-resources, boxing)
	clone    bool // Array.clone(): the result is the receiver's array
}

type tcapture struct {
	flow  int32
	local string // K<n>
}

// tcheck is a site the precision table counts: a reference cast, an instanceof, or a dereference.
type tcheck struct {
	node *ir.Node
	flow int32
	typ  TypeID
	kind byte // 'c' cast, 'i' instanceof, 'n' dereference (null check)
}

type tlambda struct {
	typ    TypeID
	impl   MethodID
	params []int32
	ret    int32
}

type nodeFlow struct {
	node *ir.Node
	flow int32
}

// tmpl is one method's graph template.
type tmpl struct {
	method   MethodID
	flows    []tflow
	edges    [][2]int32
	sources  []tsource
	fields   []tfield
	arrays   []tarray
	invokes  []tinvoke
	captures []tcapture
	checks   []tcheck
	lambdas  []tlambda
	marks    []nodeFlow // the nodes whose facts read a flow
	locals   map[string]int32
	this     int32
	params   []int32
	ret      int32
	refused  []*ir.Node
	names    []TypeID // the types the code names (module edges)
}

type builder struct {
	u    *Universe
	t    *tmpl
	m    *Method
	bnds bounds
	rets []int32 // the return flow of the enclosing method or lambda, innermost last
	ylds []int32 // the result flow of the enclosing switch expressions, innermost last
}

// buildTemplates builds the template of every method with code, on workers goroutines. The templates depend only
// on the corpus and the universe, never on the worker count.
func buildTemplates(u *Universe, workers int) []*tmpl {
	out := make([]*tmpl, len(u.Methods))
	var todo []MethodID
	for _, m := range u.Methods {
		if hasTemplate(u, m) {
			todo = append(todo, m.ID)
		}
	}
	if workers < 1 {
		workers = 1
	}
	var wg sync.WaitGroup
	next := make(chan MethodID)
	for i := 0; i < workers; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for id := range next {
				out[id] = buildTemplate(u, u.Methods[id])
			}
		}()
	}
	for _, id := range todo {
		next <- id
	}
	close(next)
	wg.Wait()
	return out
}

func hasTemplate(u *Universe, m *Method) bool {
	switch m.kind {
	case mClinit, mInstInit:
		return true
	case mNormal, mCtor:
		return m.Node != nil && m.Node.Body != nil
	}
	return false
}

func buildTemplate(u *Universe, m *Method) *tmpl {
	t := &tmpl{method: m.ID, locals: map[string]int32{}, this: -1, ret: -1}
	b := &builder{u: u, t: t, m: m, bnds: m.bnds}
	owner := u.Types[m.Owner]
	if !m.static {
		t.this = b.flow(m.Owner)
		t.locals["L0"] = t.this
	}
	if isRef(m.Ret) {
		t.ret = b.flow(u.descType(m.Ret))
	}
	b.rets = append(b.rets, t.ret)
	switch m.kind {
	case mClinit, mInstInit:
		static := m.kind == mClinit
		for _, mem := range owner.Node.Members {
			switch mem.K {
			case "Field":
				if mem.Init != nil && isStaticMember(owner.Node, mem) == static {
					v := b.expr(mem.Init)
					if f, ok := u.fieldBySym[mem.Sym]; ok && v >= 0 {
						t.fields = append(t.fields, tfield{field: f, flow: v, store: true})
					}
				}
			case "EnumConstant":
				if static && mem.Init != nil {
					v := b.expr(mem.Init)
					if f, ok := u.fieldBySym[mem.Sym]; ok && v >= 0 {
						t.fields = append(t.fields, tfield{field: f, flow: v, store: true})
					}
				}
			case "Init":
				if mem.Static == static {
					b.stmt(mem.Body)
				}
			}
		}
	default:
		n := m.Node
		for _, p := range n.Params {
			t.params = append(t.params, b.declare(p.Local, p.Type, false))
		}
		b.stmt(n.Body)
		if m.kind == mCtor && m.mandated && owner.is(tRecord) {
			// a record's implicit canonical constructor: javac writes its field stores after attribution (JLS 8.10.4)
			k := 0
			for _, mem := range owner.Node.Members {
				if mem.K != "Field" || isStaticMember(owner.Node, mem) {
					continue
				}
				if f, ok := u.fieldBySym[mem.Sym]; ok && k < len(t.params) && t.params[k] >= 0 {
					t.fields = append(t.fields, tfield{field: f, flow: t.params[k], store: true})
				}
				k++
			}
		}
	}
	return t
}

// flow adds a flow of a declared type (none: java.lang.Object's place, unfiltered).
func (b *builder) flow(declared TypeID) int32 {
	b.t.flows = append(b.t.flows, tflow{declared: declared})
	return int32(len(b.t.flows) - 1)
}

func (b *builder) edge(from, to int32) {
	if from >= 0 && to >= 0 && from != to {
		b.t.edges = append(b.t.edges, [2]int32{from, to})
	}
}

func (b *builder) erase(s string) string { return eraseSig(s, b.bnds) }

// typeOf is an expression's erased declared type, or none for a primitive.
func (b *builder) typeOf(sig string) TypeID {
	if sig == "N" {
		return b.u.object
	}
	d := b.erase(sig)
	if !isRef(d) {
		return none
	}
	if id := b.u.descType(d); id != none {
		return id
	}
	return b.u.object
}

func (b *builder) name(t TypeID) {
	if t != none {
		b.t.names = append(b.t.names, t)
	}
}

func (b *builder) mark(n *ir.Node, f int32) {
	if f >= 0 {
		b.t.marks = append(b.t.marks, nodeFlow{node: n, flow: f})
	}
}

// declare is a local's flow, created at its declaration with its declared type.
func (b *builder) declare(local, typ string, nonNull bool) int32 {
	d := b.typeOf(typ)
	if d == none {
		return -1
	}
	if f, ok := b.t.locals[local]; ok {
		return f
	}
	f := b.flow(d)
	b.t.flows[f].nonNull = nonNull
	b.t.locals[local] = f
	if strings.HasPrefix(local, "K") {
		b.t.captures = append(b.t.captures, tcapture{flow: f, local: local})
	}
	return f
}

func (b *builder) source(f int32, typ TypeID) {
	if f >= 0 {
		b.t.sources = append(b.t.sources, tsource{flow: f, typ: typ})
		b.name(typ)
	}
}

func (b *builder) open(f int32) {
	if f >= 0 {
		b.t.sources = append(b.t.sources, tsource{flow: f, typ: none, open: true})
	}
}

func (b *builder) check(n *ir.Node, f int32, typ TypeID, kind byte) {
	if f >= 0 {
		b.t.checks = append(b.t.checks, tcheck{node: n, flow: f, typ: typ, kind: kind})
	}
}

// method is a method symbol's ID, or none.
func (b *builder) method(sym string) MethodID {
	if id, ok := b.u.methodBySym[sym]; ok {
		return id
	}
	return none
}

func (b *builder) stmts(list []*ir.Node) {
	for _, s := range list {
		b.stmt(s)
	}
}

func (b *builder) stmt(n *ir.Node) {
	if n == nil {
		return
	}
	switch n.K {
	case "Block":
		b.stmts(n.Stmts)
	case "Var":
		f := b.declare(n.Local, n.Type, false)
		if n.Init != nil {
			b.edge(b.expr(n.Init), f)
		}
	case "ExprStmt":
		b.expr(n.X)
	case "If":
		b.expr(n.Cond)
		b.stmt(n.Then)
		b.stmt(n.Else)
	case "While", "DoWhile":
		b.expr(n.Cond)
		b.stmt(n.Body)
	case "For":
		b.stmts(n.Inits)
		b.expr(n.Cond)
		b.stmts(n.Update)
		b.stmt(n.Body)
	case "ForEach":
		x := b.expr(n.X)
		b.check(n, x, none, 'n')
		v := b.declare(n.Var.Local, n.Var.Type, false)
		if n.Over == "array" {
			b.t.arrays = append(b.t.arrays, tarray{arr: x, val: b.via(v)})
		} else {
			it := b.implicitCall(n, "M:java.lang.Iterable.iterator()Ljava/util/Iterator;", x, nil, "Ljava/util/Iterator;")
			b.implicitCall(n, "M:java.util.Iterator.hasNext()Z", it, nil, "")
			b.edge(b.implicitCall(n, "M:java.util.Iterator.next()Ljava/lang/Object;", it, nil, "Ljava/lang/Object;"), v)
		}
		b.stmt(n.Body)
	case "Labeled":
		b.stmt(n.Body)
	case "Return":
		if n.X != nil {
			b.edge(b.expr(n.X), b.rets[len(b.rets)-1])
		}
	case "Throw":
		b.check(n, b.expr(n.X), none, 'n')
	case "Try":
		for _, r := range n.Resources {
			f := int32(-1)
			if r.K == "Var" {
				b.stmt(r)
				if local, ok := b.t.locals[r.Local]; ok {
					f = local
				}
			} else {
				f = b.expr(r)
			}
			b.implicitCall(r, "M:java.lang.AutoCloseable.close()V", f, nil, "")
		}
		b.stmt(n.Body)
		for _, c := range n.Catches {
			if c.Var != nil {
				// an exception may come from code outside the analysis or from the run time: open, of its type
				b.open(b.declare(c.Var.Local, c.Var.Type, true))
			}
			b.stmt(c.Body)
		}
		b.stmt(n.Finally)
	case "Switch":
		x := b.expr(n.X)
		b.cases(n.Cases, x)
	case "Yield":
		v := b.expr(n.X)
		if len(b.ylds) > 0 {
			b.edge(v, b.ylds[len(b.ylds)-1])
		}
	case "Synchronized":
		b.check(n, b.expr(n.Lock), none, 'n')
		b.stmt(n.Body)
	case "Assert":
		b.expr(n.Cond)
		b.expr(n.Detail)
	case "CtorCall":
		b.expr(n.Outer)
		target := b.method(n.Sym)
		b.invoke(n, target, true, b.t.this, n.Args, -1, false)
	case "LocalClass":
		// its methods are methods of the universe, with their own templates
	case "Refused":
		b.t.refused = append(b.t.refused, n)
	}
}

func (b *builder) cases(cases []*ir.Node, x int32) {
	for _, c := range cases {
		for _, l := range c.Labels {
			switch l.K {
			case "TypePattern":
				b.edge(x, b.declare(l.Var.Local, l.Var.Type, true))
			case "Refused":
				b.t.refused = append(b.t.refused, l)
			case "Default":
			default:
				b.expr(l)
			}
		}
		b.expr(c.Guard)
		b.stmts(c.Stmts)
		if c.Body != nil {
			if spec := ir.Spec(c.Body.K); spec != nil && spec.Category == ir.Expr {
				v := b.expr(c.Body)
				if len(b.ylds) > 0 {
					b.edge(v, b.ylds[len(b.ylds)-1])
				}
			} else {
				b.stmt(c.Body)
			}
		}
	}
}

// via is a flow standing for a store into a local: values flow from it into the local.
func (b *builder) via(local int32) int32 {
	if local < 0 {
		return -1
	}
	f := b.flow(b.t.flows[local].declared)
	b.edge(f, local)
	return f
}

// exprFlow is an expression node's own flow: its static type, filtered.
func (b *builder) exprFlow(n *ir.Node) int32 {
	d := b.typeOf(n.T)
	if d == none {
		return -1
	}
	f := b.flow(d)
	b.mark(n, f)
	return f
}

func (b *builder) exprs(list []*ir.Node) []int32 {
	out := make([]int32, len(list))
	for i, n := range list {
		out[i] = b.expr(n)
	}
	return out
}

// expr builds an expression's flows and returns the flow of its value (-1 for a primitive or void value).
func (b *builder) expr(n *ir.Node) int32 {
	if n == nil {
		return -1
	}
	switch n.K {
	case "Lit":
		if n.T == "N" {
			f := b.flow(b.u.object)
			b.t.sources = append(b.t.sources, tsource{flow: f, typ: none, null: true})
			b.mark(n, f)
			return f
		}
		f := b.exprFlow(n)
		b.source(f, b.typeOf(n.T)) // a String literal
		return f
	case "Local":
		f, ok := b.t.locals[n.Local]
		if !ok {
			f = b.declare(n.Local, n.T, false)
		}
		b.mark(n, f)
		return f
	case "This":
		if n.Depth == 0 && b.t.this >= 0 {
			b.mark(n, b.t.this)
			return b.t.this
		}
		// an enclosing instance: any instance of the enclosing class, as its extension policy allows
		f := b.exprFlow(n)
		b.open(f)
		return f
	case "GetField", "GetStatic":
		if n.Recv != nil {
			b.check(n, b.expr(n.Recv), none, 'n')
		}
		f := b.exprFlow(n)
		if n.C != "" {
			b.source(f, b.typeOf(n.T)) // a constant variable: javac folded it (a String)
			return f
		}
		if fid, ok := b.u.fieldBySym[n.Sym]; ok {
			b.name(b.u.Fields[fid].Owner)
			if f >= 0 {
				b.t.fields = append(b.t.fields, tfield{field: fid, flow: f})
			}
		} else {
			b.open(f)
		}
		return f
	case "ArrayGet":
		x := b.expr(n.X)
		b.check(n, x, none, 'n')
		b.expr(n.I)
		f := b.exprFlow(n)
		if f >= 0 {
			b.t.arrays = append(b.t.arrays, tarray{arr: x, val: f})
		}
		return f
	case "ArrayLen":
		b.check(n, b.expr(n.X), none, 'n')
		return -1
	case "Call":
		recv := int32(-1)
		if n.Recv != nil {
			recv = b.expr(n.Recv)
		}
		target := b.method(n.Sym)
		direct := n.Dispatch == "static" || n.Dispatch == "special" || n.Dispatch == "super"
		if n.Recv != nil && n.Dispatch != "static" {
			b.check(n, recv, none, 'n')
		}
		ret := b.exprFlow(n)
		_, name, _, _ := splitMethod(n.Sym)
		clone := strings.HasPrefix(n.Sym, "M:Array.") && name == "clone"
		if clone {
			b.edge(recv, ret)
		}
		b.invoke(n, target, direct, recv, n.Args, ret, n.Varargs)
		if clone {
			b.t.invokes[len(b.t.invokes)-1].clone = true
		}
		return ret
	case "New":
		b.expr(n.Outer)
		typ := b.typeOf(n.T)
		if n.Decl != nil {
			if id, ok := b.u.typeOfNode[n.Decl]; ok {
				typ = id
			}
		}
		f := b.flow(typ)
		b.t.flows[f].nonNull = true
		b.mark(n, f)
		b.source(f, typ)
		b.invoke(n, b.method(n.Sym), true, f, n.Args, -1, n.Varargs)
		if n.Decl != nil {
			// an anonymous class's own field initializers and instance blocks run in its implicit constructor
			if init, ok := b.u.instInit[typ]; ok {
				b.t.invokes = append(b.t.invokes, tinvoke{site: n, target: init, direct: true, recv: f, ret: -1,
					implicit: true})
			}
		}
		return f
	case "NewArray":
		b.exprs(n.Dims)
		typ := b.typeOf(n.T)
		f := b.flow(typ)
		b.t.flows[f].nonNull = true
		b.mark(n, f)
		b.source(f, typ)
		for _, e := range n.Elems {
			if v := b.expr(e); v >= 0 {
				b.t.arrays = append(b.t.arrays, tarray{arr: f, val: v, store: true})
			}
		}
		// new T[a][b]: the given dimensions beyond the first allocate the nested arrays
		outer, desc := f, b.erase(n.T)
		for i := 1; i < len(n.Dims) && strings.HasPrefix(desc, "[["); i++ {
			desc = desc[1:]
			inner := b.flow(b.u.descType(desc))
			b.source(inner, b.u.descType(desc))
			b.t.arrays = append(b.t.arrays, tarray{arr: outer, val: inner, store: true})
			outer = inner
		}
		return f
	case "Unary", "IncDec":
		b.expr(n.X)
		return -1
	case "Binary":
		b.expr(n.L)
		b.expr(n.R)
		return -1
	case "Assign":
		v := b.expr(n.Rhs)
		b.store(n.Lhs, v)
		f := b.exprFlow(n)
		b.edge(v, f)
		return f
	case "CompoundAssign":
		r := b.expr(n.Rhs)
		if n.OpType == "Ljava/lang/String;" {
			b.stringConversion(n, n.Rhs, r)
			f := b.exprFlow(n)
			b.source(f, b.u.str)
			b.store(n.Lhs, f)
			return f
		}
		b.store(n.Lhs, -1)
		return -1
	case "Cond":
		b.expr(n.Cond)
		t, e := b.expr(n.Then), b.expr(n.Else)
		f := b.exprFlow(n)
		b.edge(t, f)
		b.edge(e, f)
		return f
	case "InstanceOf":
		x := b.expr(n.X)
		typ := b.typeOf(n.Type)
		b.check(n, x, typ, 'i')
		b.name(typ)
		if n.Var != nil {
			b.edge(x, b.declare(n.Var.Local, n.Var.Type, true))
		}
		return -1
	case "Cast":
		x := b.expr(n.X)
		f := b.exprFlow(n)
		if f >= 0 {
			typ := b.typeOf(n.Type)
			b.check(n, x, typ, 'c')
			b.name(typ)
			b.edge(x, f)
		}
		return f
	case "Conv":
		x := b.expr(n.X)
		switch n.Kind {
		case "box":
			f := b.exprFlow(n)
			typ := b.typeOf(n.T)
			b.source(f, typ)
			if typ != none {
				box := strings.TrimPrefix(b.u.Types[typ].Sym, "T:")
				b.implicitCall(n, "M:"+box+".valueOf("+b.erase(n.X.T)+")"+b.erase(n.T), -1, nil, "")
			}
			return f
		case "unbox":
			b.check(n, x, none, 'n')
			if box := b.typeOf(n.X.T); box != none && len(n.T) == 1 {
				owner := strings.TrimPrefix(b.u.Types[box].Sym, "T:")
				b.implicitCall(n, "M:"+owner+"."+primKeyword(n.T[0])+"Value()"+n.T, x, nil, "")
			}
			return -1
		case "string":
			b.stringConversion(n, n.X, x)
			f := b.exprFlow(n)
			b.source(f, b.u.str)
			return f
		}
		f := b.exprFlow(n)
		b.edge(x, f)
		return f
	case "Concat":
		for i, a := range n.Args {
			b.stringConversion(n, n.Args[i], b.expr(a))
		}
		f := b.exprFlow(n)
		b.source(f, b.u.str)
		return f
	case "ClassLit":
		f := b.exprFlow(n)
		b.source(f, b.u.class)
		b.name(b.typeOf(n.Type))
		return f
	case "Lambda":
		return b.lambda(n)
	case "MethodRef":
		return b.methodRef(n)
	case "SwitchExpr":
		x := b.expr(n.X)
		f := b.exprFlow(n)
		b.ylds = append(b.ylds, f)
		b.cases(n.Cases, x)
		b.ylds = b.ylds[:len(b.ylds)-1]
		return f
	case "Refused":
		// a form the loader has no node for: its value is unknown to the analysis (counted in the census)
		b.t.refused = append(b.t.refused, n)
		f := b.flow(b.u.object)
		b.open(f)
		return f
	}
	return -1
}

// stringConversion is JLS 5.1.11 on a reference operand that isn't a String: its toString().
func (b *builder) stringConversion(at, operand *ir.Node, f int32) {
	if f < 0 || operand == nil || b.erase(operand.T) == "Ljava/lang/String;" || operand.T == "N" {
		return
	}
	b.implicitCall(at, "M:java.lang.Object.toString()Ljava/lang/String;", f, nil, "")
}

// implicitCall is a call the source doesn't spell; it returns the flow of its result (-1 without one).
func (b *builder) implicitCall(at *ir.Node, sym string, recv int32, args []int32, ret string) int32 {
	target := b.method(sym)
	if target == none {
		return -1
	}
	r := int32(-1)
	if isRef(ret) {
		r = b.flow(b.u.descType(ret))
	}
	m := b.u.Methods[target]
	b.t.invokes = append(b.t.invokes, tinvoke{site: at, target: target, direct: m.static || recv < 0, recv: recv,
		args: args, ret: r, implicit: true})
	b.name(m.Owner)
	return r
}

// store is an assignment's target: a local, a field, a static or an array element.
func (b *builder) store(lhs *ir.Node, v int32) {
	switch lhs.K {
	case "Local":
		f, ok := b.t.locals[lhs.Local]
		if !ok {
			f = b.declare(lhs.Local, lhs.T, false)
		}
		b.mark(lhs, f)
		b.edge(v, f)
	case "GetField", "GetStatic":
		if lhs.Recv != nil {
			b.check(lhs, b.expr(lhs.Recv), none, 'n')
		}
		if fid, ok := b.u.fieldBySym[lhs.Sym]; ok {
			b.name(b.u.Fields[fid].Owner)
			if v >= 0 {
				b.t.fields = append(b.t.fields, tfield{field: fid, flow: v, store: true})
			}
		}
	case "ArrayGet":
		x := b.expr(lhs.X)
		b.check(lhs, x, none, 'n')
		b.expr(lhs.I)
		if v >= 0 {
			b.t.arrays = append(b.t.arrays, tarray{arr: x, val: v, store: true})
		}
	default:
		b.expr(lhs)
	}
}

// invoke records a call; varargs packs the trailing arguments into the array the last parameter declares.
func (b *builder) invoke(site *ir.Node, target MethodID, direct bool, recv int32, argNodes []*ir.Node, ret int32,
	varargs bool) {
	args := b.exprs(argNodes)
	if target != none {
		m := b.u.Methods[target]
		b.name(m.Owner)
		if varargs && len(m.ParamDescs) > 0 {
			last := m.ParamDescs[len(m.ParamDescs)-1]
			fixed := len(m.ParamDescs) - 1
			if fixed <= len(args) && isRef(last) {
				arr := b.flow(b.u.descType(last))
				b.t.flows[arr].nonNull = true
				b.source(arr, b.u.descType(last))
				for _, a := range args[fixed:] {
					if a >= 0 {
						b.t.arrays = append(b.t.arrays, tarray{arr: arr, val: a, store: true})
					}
				}
				args = append(args[:fixed:fixed], arr)
			}
		}
		direct = direct || m.static
	}
	b.t.invokes = append(b.t.invokes, tinvoke{site: site, target: target, direct: direct, recv: recv, args: args,
		ret: ret})
}

// lambda is a lambda's value: an instance of its class, whose functional method's parameters are the lambda's
// parameters and whose result is what the body returns. The body shares the enclosing method's locals (captures
// are L<n>), so it is built into the enclosing method's template.
func (b *builder) lambda(n *ir.Node) int32 {
	typ, ok := b.u.typeOfNode[n]
	if !ok {
		return -1
	}
	f := b.flow(typ)
	b.t.flows[f].nonNull = true
	b.mark(n, f)
	b.source(f, typ)
	impl := b.lambdaImpl(typ)
	lt := tlambda{typ: typ, impl: impl, ret: -1}
	for _, p := range n.Params {
		lt.params = append(lt.params, b.declare(p.Local, p.Type, false))
	}
	if impl != none && isRef(b.u.Methods[impl].Ret) {
		lt.ret = b.flow(b.u.descType(b.u.Methods[impl].Ret))
	}
	b.rets = append(b.rets, lt.ret)
	if n.Body != nil {
		if spec := ir.Spec(n.Body.K); spec != nil && spec.Category == ir.Expr {
			b.edge(b.expr(n.Body), lt.ret)
		} else {
			b.stmt(n.Body)
		}
	}
	b.rets = b.rets[:len(b.rets)-1]
	b.t.lambdas = append(b.t.lambdas, lt)
	return f
}

func (b *builder) lambdaImpl(typ TypeID) MethodID {
	for _, ms := range b.u.Types[typ].byName {
		for _, id := range ms {
			if b.u.Methods[id].kind == mLambda {
				return id
			}
		}
	}
	return none
}

// methodRef is a method reference's value: an instance of its class, whose functional method forwards to the
// referenced method (static, bound, unbound, super, ctor or array_ctor, as jtree records it).
func (b *builder) methodRef(n *ir.Node) int32 {
	typ, ok := b.u.typeOfNode[n]
	if !ok {
		return -1
	}
	recv := int32(-1)
	if n.Recv != nil {
		recv = b.expr(n.Recv)
		b.check(n, recv, none, 'n')
	}
	f := b.flow(typ)
	b.t.flows[f].nonNull = true
	b.mark(n, f)
	b.source(f, typ)
	impl := b.lambdaImpl(typ)
	if impl == none {
		return f
	}
	im := b.u.Methods[impl]
	lt := tlambda{typ: typ, impl: impl, ret: -1}
	for _, p := range im.ParamDescs {
		pf := int32(-1)
		if isRef(p) {
			pf = b.flow(b.u.descType(p))
		}
		lt.params = append(lt.params, pf)
	}
	if isRef(im.Ret) {
		lt.ret = b.flow(b.u.descType(im.Ret))
	}
	target := b.method(n.Sym)
	args := append([]int32(nil), lt.params...)
	var invRecv int32 = -1
	direct := false
	switch n.Kind {
	case "bound":
		invRecv = recv
	case "super":
		invRecv, direct = b.t.this, true
	case "unbound":
		if len(args) > 0 {
			invRecv, args = args[0], args[1:]
		}
	case "ctor":
		if target != none {
			owner := b.u.Methods[target].Owner
			alloc := b.flow(owner)
			b.t.flows[alloc].nonNull = true
			b.source(alloc, owner)
			b.edge(alloc, lt.ret)
			invRecv, direct = alloc, true
		}
	case "array_ctor":
		if lt.ret >= 0 {
			b.source(lt.ret, b.t.flows[lt.ret].declared)
		}
		b.t.lambdas = append(b.t.lambdas, lt)
		return f
	}
	if target != none {
		tm := b.u.Methods[target]
		if tm.static {
			invRecv, direct = -1, true
		} else if tm.private {
			direct = true
		}
		r := int32(-1)
		if n.Kind != "ctor" && isRef(tm.Ret) {
			r = b.flow(b.u.descType(tm.Ret))
			b.edge(r, lt.ret)
		}
		b.name(tm.Owner)
		b.t.invokes = append(b.t.invokes, tinvoke{site: n, target: target, direct: direct, recv: invRecv, args: args,
			ret: r, implicit: true})
	}
	b.t.lambdas = append(b.t.lambdas, lt)
	return f
}

// captureIndex is the n of a local class's K<n> local: its n-th capture.
func captureIndex(local string) (int, bool) {
	if !strings.HasPrefix(local, "K") {
		return 0, false
	}
	i, err := strconv.Atoi(local[1:])
	return i, err == nil
}
