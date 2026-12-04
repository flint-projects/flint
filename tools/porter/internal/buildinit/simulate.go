// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package buildinit

import (
	"fmt"
	"math"
	"sort"
	"strconv"
	"strings"

	"flint/tools/porter/internal/ir"
)

// The simulator (tier 1, graalvm-design.md 7.2): it interprets a build class's <clinit> over stage J for a closed
// subset, with no JVM. Allocation of corpus classes and their constructors, arithmetic in Java's semantics, string
// concatenation of integral, char, boolean and String operands, arrays, bounded loops, calls of corpus methods with
// bodies (dispatched on the receiver's exact class), and reads of other build classes' statics, which it initializes
// first. Anything else aborts the simulation (an exception, a lambda, a class literal, a float printed as text, an
// inner class's outer instance, a call outside the corpus), and tier 2 decides the class. It is deterministic.

// prim is a Java primitive value: its descriptor letter and its bits (integers sign-extended, floats as IEEE bits).
type prim struct {
	t byte
	v uint64
}

// jstr is a Java String's UTF-16 units (Strings are values here: D strings have no identity either).
type jstr struct{ u []uint16 }

// obj is a corpus object.
type obj struct {
	class  string
	fields map[string]any // F: -> value (absent: the default)
}

// arr is a Java array.
type arr struct {
	elem string // the element descriptor
	vals []any
}

// abort ends a simulation.
type abort struct{ why string }

func abortf(format string, a ...any) { panic(abort{fmt.Sprintf(format, a...)}) }

// control is how a statement completed.
type control struct {
	kind  int // ctlNormal, ctlBreak, ctlContinue, ctlReturn
	label string
	value any
}

const (
	ctlNormal = iota
	ctlBreak
	ctlContinue
	ctlReturn
)

// frame is one method activation.
type frame struct {
	this   *obj
	locals map[string]any
	method string
}

// Simulator holds the simulated static state.
type Simulator struct {
	X       *Index
	Plan    *Plan
	Policy  *Policy
	statics map[string]any // F: -> value
	state   map[string]int // T: -> 0 none, 1 initializing, 2 done
	steps   int
	budget  int
	boxes   map[string]*obj // the box caches: Integer.valueOf(1) is one object, as Java's IntegerCache
	depth   int
}

// NewSimulator is a simulator over a plan's build classes.
func NewSimulator(x *Index, plan *Plan, p *Policy) *Simulator {
	return &Simulator{X: x, Plan: plan, Policy: p, statics: map[string]any{}, state: map[string]int{},
		budget: p.Budgets.SimulatorSteps, boxes: map[string]*obj{}}
}

// SimulateClass initializes one build class (and the classes it triggers) and snapshots it, or says why not. The
// simulator's state carries across classes, as one JVM's does.
func (s *Simulator) SimulateClass(sym string) (snap *ClassSnap, why string) {
	defer func() {
		if r := recover(); r != nil {
			a, ok := r.(abort)
			if !ok {
				panic(r)
			}
			snap, why = nil, a.why
			s.forget(sym)
		}
	}()
	s.steps = 0
	s.initClass(sym)
	return s.snapshot(sym), ""
}

// forget drops a class whose simulation aborted (and whatever it left half-initialized), so a later class that
// triggers it aborts too instead of reading partial state.
func (s *Simulator) forget(sym string) {
	for k, v := range s.state {
		if v == 1 {
			s.state[k] = 3
		}
	}
	s.state[sym] = 3
}

// initClass runs JLS 12.4.2 for a class: supertypes first, then the static initializer in source order.
func (s *Simulator) initClass(sym string) {
	switch s.state[sym] {
	case 1, 2:
		return // initialized, or initializing on this thread (a recursive request sees the current state)
	case 3:
		abortf("needs %s, whose simulation aborted", strings.TrimPrefix(sym, "T:"))
	}
	t := s.X.Types[sym]
	if t == nil {
		abortf("initializes %s, outside the corpus", strings.TrimPrefix(sym, "T:"))
	}
	if HasClinit(t) {
		cp := s.Plan.Class(sym)
		if cp == nil || cp.Init != InitBuild {
			abortf("initializes %s, which initializes at run time", strings.TrimPrefix(sym, "T:"))
		}
	}
	s.state[sym] = 1
	if !t.Interface() && t.Super != "" {
		s.initClass(t.Super)
	}
	f := &frame{locals: map[string]any{}, method: sym}
	ordinal := 0
	for _, m := range t.Node.Members {
		switch {
		case m.K == "Field" && (hasMod(m, "static") || t.Interface()):
			if m.C != "" {
				s.statics[m.Sym] = s.constant(m.C, ir.Erase(m.Type, nil))
				continue
			}
			if m.Init == nil {
				continue
			}
			if s.Policy.HandleField(m) {
				continue // R29: not run
			}
			s.statics[m.Sym] = s.coerce(s.eval(f, m.Init), ir.Erase(m.Type, nil))
		case m.K == "Init" && m.Static:
			if c := s.exec(f, m.Body); c.kind != ctlNormal {
				abortf("a static block completed abruptly")
			}
		case m.K == "EnumConstant":
			s.statics[m.Sym] = s.enumConstant(f, t, m, ordinal)
			ordinal++
		}
	}
	s.state[sym] = 2
}

// enumConstant allocates one enum constant: Enum's name and ordinal, then the enum's constructor.
func (s *Simulator) enumConstant(f *frame, t *Type, m *ir.Node, ordinal int) *obj {
	n := m.Init
	if n == nil || n.K != "New" || n.Decl != nil {
		abortf("an enum constant with a body")
	}
	o := &obj{class: t.Sym, fields: map[string]any{
		"F:java.lang.Enum.name:Ljava/lang/String;": &jstr{utf16(m.Name)},
		"F:java.lang.Enum.ordinal:I":               prim{'I', uint64(int64(ordinal))},
	}}
	args := s.args(f, n.Args)
	s.construct(o, n.Sym, args)
	return o
}

func utf16(s string) []uint16 {
	units, _ := ir.StringUnits(ir.StringConst(s))
	return units
}

func (s *Simulator) step() {
	s.steps++
	if s.steps > s.budget {
		abortf("over the step budget (%d)", s.budget)
	}
}

// constant is a javac constant's value (the c text) as a descriptor's value.
func (s *Simulator) constant(c, desc string) any {
	if units, ok := ir.StringUnits(c); ok {
		return &jstr{units}
	}
	switch {
	case c == "true":
		return prim{'Z', 1}
	case c == "false":
		return prim{'Z', 0}
	case strings.HasPrefix(c, "f:"):
		n, _ := strconv.ParseInt(c[2:], 10, 64)
		return prim{'F', uint64(uint32(int32(n)))}
	case strings.HasPrefix(c, "d:"):
		n, _ := strconv.ParseInt(c[2:], 10, 64)
		return prim{'D', uint64(n)}
	}
	n, err := strconv.ParseInt(c, 10, 64)
	if err != nil {
		abortf("constant %q", c)
	}
	t := byte('I')
	if len(desc) == 1 {
		t = desc[0]
	}
	return s.narrowTo(prim{'J', uint64(n)}, t)
}

// coerce converts a value to a field's descriptor where Java assignment conversion would (a constant int to a
// byte field, an int to a long).
func (s *Simulator) coerce(v any, desc string) any {
	p, ok := v.(prim)
	if !ok || len(desc) != 1 || p.t == desc[0] {
		return v
	}
	return s.convert(p, desc[0])
}

// --- statements ---

func (s *Simulator) exec(f *frame, n *ir.Node) control {
	if n == nil {
		return control{}
	}
	s.step()
	switch n.K {
	case "Block":
		for _, st := range n.Stmts {
			if c := s.exec(f, st); c.kind != ctlNormal {
				return c
			}
		}
	case "Var":
		var v any
		if n.Init != nil {
			v = s.coerce(s.eval(f, n.Init), ir.Erase(n.Type, nil))
		} else {
			v = s.zero(ir.Erase(n.Type, nil))
		}
		f.locals[n.Local] = v
	case "ExprStmt":
		s.eval(f, n.X)
	case "If":
		if s.truth(s.eval(f, n.Cond)) {
			return s.exec(f, n.Then)
		} else if n.Else != nil {
			return s.exec(f, n.Else)
		}
	case "While":
		for s.truth(s.eval(f, n.Cond)) {
			if c, done := loopControl(s.exec(f, n.Body), ""); done {
				return c
			}
		}
	case "DoWhile":
		for {
			if c, done := loopControl(s.exec(f, n.Body), ""); done {
				return c
			}
			if !s.truth(s.eval(f, n.Cond)) {
				break
			}
		}
	case "For":
		for _, i := range n.Inits {
			if isExpr(i) {
				s.eval(f, i)
			} else {
				s.exec(f, i)
			}
		}
		for n.Cond == nil || s.truth(s.eval(f, n.Cond)) {
			if c, done := loopControl(s.exec(f, n.Body), ""); done {
				return c
			}
			for _, u := range n.Update {
				if isExpr(u) {
					s.eval(f, u)
				} else {
					s.exec(f, u)
				}
			}
		}
	case "ForEach":
		a, ok := s.eval(f, n.X).(*arr)
		if !ok {
			abortf("a for-each over an Iterable")
		}
		for _, v := range a.vals {
			f.locals[n.Var.Local] = v
			if c, done := loopControl(s.exec(f, n.Body), ""); done {
				return c
			}
		}
	case "Labeled":
		c := s.labeled(f, n)
		if c.kind == ctlBreak && c.label == n.Label {
			return control{}
		}
		return c
	case "Break":
		return control{kind: ctlBreak, label: n.Label}
	case "Continue":
		return control{kind: ctlContinue, label: n.Label}
	case "Return":
		var v any
		if n.X != nil {
			v = s.eval(f, n.X)
		}
		return control{kind: ctlReturn, value: v}
	case "Throw":
		v := s.eval(f, n.X)
		if o, ok := v.(*obj); ok {
			abortf("throws %s", strings.TrimPrefix(o.class, "T:"))
		}
		abortf("throws")
	case "Try":
		if len(n.Resources) > 0 {
			abortf("try-with-resources")
		}
		c := s.exec(f, n.Body)
		if n.Finally != nil {
			if fc := s.exec(f, n.Finally); fc.kind != ctlNormal {
				return fc
			}
		}
		return c
	case "Switch":
		return s.switchStmt(f, n)
	case "Synchronized":
		s.eval(f, n.Lock)
		return s.exec(f, n.Body)
	case "Assert", "Empty":
		// assertions are disabled by default (JLS 14.10)
	case "CtorCall":
		s.ctorCall(f, n)
	case "LocalClass":
		abortf("a local class")
	default:
		abortf("statement %s", n.K)
	}
	return control{}
}

// labeled runs a labelled statement: a loop body's `continue label` continues that loop.
func (s *Simulator) labeled(f *frame, n *ir.Node) control {
	body := n.Body
	switch body.K {
	case "While", "DoWhile", "For", "ForEach":
		// re-run the loop with label-aware control
		return s.loop(f, body, n.Label)
	}
	return s.exec(f, body)
}

func (s *Simulator) loop(f *frame, n *ir.Node, label string) control {
	switch n.K {
	case "While":
		for s.truth(s.eval(f, n.Cond)) {
			if c, done := loopControl(s.exec(f, n.Body), label); done {
				return c
			}
		}
	case "DoWhile":
		for {
			if c, done := loopControl(s.exec(f, n.Body), label); done {
				return c
			}
			if !s.truth(s.eval(f, n.Cond)) {
				break
			}
		}
	case "For":
		for _, i := range n.Inits {
			if isExpr(i) {
				s.eval(f, i)
			} else {
				s.exec(f, i)
			}
		}
		for n.Cond == nil || s.truth(s.eval(f, n.Cond)) {
			if c, done := loopControl(s.exec(f, n.Body), label); done {
				return c
			}
			for _, u := range n.Update {
				if isExpr(u) {
					s.eval(f, u)
				} else {
					s.exec(f, u)
				}
			}
		}
	case "ForEach":
		a, ok := s.eval(f, n.X).(*arr)
		if !ok {
			abortf("a for-each over an Iterable")
		}
		for _, v := range a.vals {
			f.locals[n.Var.Local] = v
			if c, done := loopControl(s.exec(f, n.Body), label); done {
				return c
			}
		}
	}
	return control{}
}

// loopControl reads a loop body's completion: done when the loop ends (a break of it, or anything that leaves it).
func loopControl(c control, label string) (control, bool) {
	switch c.kind {
	case ctlNormal:
		return c, false
	case ctlBreak:
		if c.label == "" {
			return control{}, true
		}
		return c, true
	case ctlContinue:
		if c.label == "" || c.label == label {
			return control{}, false
		}
		return c, true
	}
	return c, true
}

func (s *Simulator) switchStmt(f *frame, n *ir.Node) control {
	if n.Kind != "int" && n.Kind != "char" && n.Kind != "string" {
		abortf("a %s switch", n.Kind)
	}
	sel := s.eval(f, n.X)
	match := -1
	for i, c := range n.Cases {
		for _, l := range c.Labels {
			if l.K == "Default" {
				if match < 0 {
					match = -2 - i
				}
				continue
			}
			if s.equalValues(sel, s.eval(f, l)) {
				match = i
			}
		}
		if c.Guard != nil {
			abortf("a guarded case")
		}
		if match >= 0 {
			break
		}
	}
	if match < -1 {
		match = -2 - match
	}
	if match < 0 {
		return control{}
	}
	for _, c := range n.Cases[match:] {
		var res control
		if c.Body != nil {
			res = s.exec(f, c.Body)
		}
		for _, st := range c.Stmts {
			if res.kind != ctlNormal {
				break
			}
			res = s.exec(f, st)
		}
		if res.kind == ctlBreak && res.label == "" {
			return control{}
		}
		if res.kind != ctlNormal || c.Arrow {
			return res
		}
	}
	return control{}
}

// --- expressions ---

func (s *Simulator) eval(f *frame, n *ir.Node) any {
	if n == nil {
		abortf("a missing expression")
	}
	s.step()
	if n.C != "" && n.K != "Lit" {
		return s.constant(n.C, ir.Erase(n.T, nil))
	}
	switch n.K {
	case "Lit":
		if n.C == "" {
			return nil // null
		}
		return s.constant(n.C, ir.Erase(n.T, nil))
	case "Local":
		v, ok := f.locals[n.Local]
		if !ok {
			abortf("an unassigned local %s", n.Local)
		}
		return v
	case "This":
		if n.Depth != 0 || f.this == nil {
			abortf("an enclosing instance")
		}
		return f.this
	case "GetField":
		o := s.objectOf(s.eval(f, n.Recv))
		return s.field(o, n.Sym)
	case "GetStatic":
		return s.getStatic(n.Sym)
	case "ArrayGet":
		a := s.arrayOf(s.eval(f, n.X))
		i := s.index(a, s.eval(f, n.I))
		return a.vals[i]
	case "ArrayLen":
		return prim{'I', uint64(int64(len(s.arrayOf(s.eval(f, n.X)).vals)))}
	case "Assign":
		return s.assign(f, n.Lhs, func(any) any { return s.eval(f, n.Rhs) })
	case "CompoundAssign":
		return s.assign(f, n.Lhs, func(old any) any {
			return s.compound(f, n, old)
		})
	case "IncDec":
		var before any
		after := s.assign(f, n.X, func(old any) any {
			before = old
			p := old.(prim)
			one := s.convert(prim{'I', 1}, p.t)
			if p.t == 'B' || p.t == 'S' || p.t == 'C' {
				r := s.binary(strings.Trim(n.Op, "post")[:1], 'I', s.convert(p, 'I'), prim{'I', 1})
				return s.convert(r.(prim), p.t)
			}
			return s.binary(strings.Trim(n.Op, "post")[:1], p.t, p, one)
		})
		if strings.HasPrefix(n.Op, "post") {
			return before
		}
		return after
	case "Unary":
		return s.unary(n.Op, s.eval(f, n.X))
	case "Binary":
		switch n.Op {
		case "&&":
			return boolean(s.truth(s.eval(f, n.L)) && s.truth(s.eval(f, n.R)))
		case "||":
			return boolean(s.truth(s.eval(f, n.L)) || s.truth(s.eval(f, n.R)))
		}
		l := s.eval(f, n.L)
		r := s.eval(f, n.R)
		if n.Op == "==" || n.Op == "!=" {
			if _, ok := l.(prim); !ok {
				eq := s.same(l, r)
				return boolean(eq == (n.Op == "=="))
			}
		}
		op := ir.Erase(n.OpType, nil)
		if len(op) != 1 {
			abortf("an operator over %s", n.OpType)
		}
		return s.binary(n.Op, op[0], l, r)
	case "Cond":
		if s.truth(s.eval(f, n.Cond)) {
			return s.eval(f, n.Then)
		}
		return s.eval(f, n.Else)
	case "InstanceOf":
		v := s.eval(f, n.X)
		ok := v != nil && s.instanceOf(v, ir.Erase(n.Type, nil))
		if ok && n.Var != nil {
			f.locals[n.Var.Local] = v
		}
		return boolean(ok)
	case "Cast":
		v := s.eval(f, n.X)
		to := ir.Erase(n.Type, nil)
		if p, ok := v.(prim); ok && len(to) == 1 {
			return s.convert(p, to[0])
		}
		if v != nil && !s.instanceOf(v, to) {
			abortf("throws ClassCastException")
		}
		return v
	case "Conv":
		return s.conv(f, n)
	case "Concat":
		var units []uint16
		for _, a := range n.Args {
			units = append(units, s.toText(s.eval(f, a))...)
		}
		return &jstr{units}
	case "New":
		return s.newObject(f, n)
	case "NewArray":
		return s.newArray(f, n)
	case "Call":
		return s.call(f, n)
	case "Lambda", "MethodRef":
		abortf("a lambda or method reference (B6)")
	case "ClassLit":
		abortf("a class literal")
	}
	abortf("expression %s", n.K)
	return nil
}

func boolean(b bool) prim {
	if b {
		return prim{'Z', 1}
	}
	return prim{'Z', 0}
}

func (s *Simulator) truth(v any) bool {
	p, ok := v.(prim)
	if !ok || p.t != 'Z' {
		abortf("a condition that isn't boolean")
	}
	return p.v != 0
}

func (s *Simulator) objectOf(v any) *obj {
	switch o := v.(type) {
	case *obj:
		return o
	case nil:
		abortf("throws NullPointerException")
	}
	abortf("a field of a %T", v)
	return nil
}

func (s *Simulator) arrayOf(v any) *arr {
	switch a := v.(type) {
	case *arr:
		return a
	case nil:
		abortf("throws NullPointerException")
	}
	abortf("an array that isn't one")
	return nil
}

func (s *Simulator) index(a *arr, v any) int {
	i := int64(v.(prim).v)
	i = int64(int32(i))
	if i < 0 || i >= int64(len(a.vals)) {
		abortf("throws ArrayIndexOutOfBoundsException")
	}
	return int(i)
}

// field reads an instance field (its default when never set).
func (s *Simulator) field(o *obj, sym string) any {
	if v, ok := o.fields[sym]; ok {
		return v
	}
	_, _, desc := SplitField(sym)
	return s.zero(desc)
}

func (s *Simulator) getStatic(sym string) any {
	owner, _, desc := SplitField(sym)
	if f := s.X.Fields[sym]; f != nil && f.C != "" {
		return s.constant(f.C, desc)
	}
	s.initClass(owner)
	if v, ok := s.statics[sym]; ok {
		return v
	}
	if s.X.Fields[sym] == nil {
		abortf("reads %s outside the corpus", sym)
	}
	return s.zero(desc)
}

// zero is a descriptor's default value.
func (s *Simulator) zero(desc string) any {
	if len(desc) == 1 {
		return prim{desc[0], 0}
	}
	return nil
}

// assign stores into a local, field, static or array element, computing the new value from the old one.
func (s *Simulator) assign(f *frame, lhs *ir.Node, value func(old any) any) any {
	switch lhs.K {
	case "Local":
		old := f.locals[lhs.Local]
		v := value(old)
		if p, ok := v.(prim); ok {
			if op, ok2 := old.(prim); ok2 && op.t != p.t {
				v = s.convert(p, op.t)
			}
		}
		f.locals[lhs.Local] = v
		return v
	case "GetField":
		o := s.objectOf(s.eval(f, lhs.Recv))
		_, _, desc := SplitField(lhs.Sym)
		v := s.coerce(value(s.field(o, lhs.Sym)), desc)
		o.fields[lhs.Sym] = v
		return v
	case "GetStatic":
		owner, _, desc := SplitField(lhs.Sym)
		if f := s.X.Fields[lhs.Sym]; f != nil && s.Policy.HandleField(f) {
			return nil // R29: a handle static is never stored
		}
		s.initClass(owner)
		old, ok := s.statics[lhs.Sym]
		if !ok {
			old = s.zero(desc)
		}
		v := s.coerce(value(old), desc)
		s.statics[lhs.Sym] = v
		return v
	case "ArrayGet":
		a := s.arrayOf(s.eval(f, lhs.X))
		i := s.index(a, s.eval(f, lhs.I))
		v := s.coerce(value(a.vals[i]), a.elem)
		if v != nil && len(a.elem) > 1 && !s.instanceOf(v, a.elem) {
			abortf("throws ArrayStoreException")
		}
		a.vals[i] = v
		return v
	}
	abortf("an assignment to %s", lhs.K)
	return nil
}

func (s *Simulator) compound(f *frame, n *ir.Node, old any) any {
	rhs := s.eval(f, n.Rhs)
	op := strings.TrimSuffix(n.Op, "=")
	if js, ok := old.(*jstr); ok || old == nil && op == "+" {
		if !ok {
			js = &jstr{utf16("null")}
		}
		return &jstr{append(append([]uint16{}, js.u...), s.toText(rhs)...)}
	}
	ot := ir.Erase(n.OpType, nil)
	if len(ot) != 1 {
		abortf("a compound assignment over %s", n.OpType)
	}
	p := old.(prim)
	l := any(s.convert(p, ot[0]))
	if op == "<<" || op == ">>" || op == ">>>" {
		l = s.convert(p, promote(p.t))
	}
	r := s.binary(op, ot[0], l, rhs)
	return s.convert(r.(prim), p.t)
}

func promote(t byte) byte {
	switch t {
	case 'B', 'S', 'C':
		return 'I'
	}
	return t
}

func (s *Simulator) conv(f *frame, n *ir.Node) any {
	v := s.eval(f, n.X)
	to := ir.Erase(n.T, nil)
	switch n.Kind {
	case "widen", "narrow":
		if p, ok := v.(prim); ok && len(to) == 1 {
			return s.convert(p, to[0])
		}
		return v
	case "box":
		p, ok := v.(prim)
		if !ok {
			abortf("boxing a reference")
		}
		return s.box(p)
	case "unbox":
		o := s.objectOf(v)
		for k, val := range o.fields {
			if strings.HasSuffix(k, ".value:"+string([]byte{val.(prim).t})) {
				return val
			}
		}
		_, ok := boxClass[o.class]
		if !ok {
			abortf("unboxing a %s", o.class)
		}
		return prim{boxClass[o.class], 0}
	case "string":
		return &jstr{s.toText(v)}
	}
	return v
}

var boxClass = map[string]byte{"T:java.lang.Integer": 'I', "T:java.lang.Long": 'J', "T:java.lang.Short": 'S',
	"T:java.lang.Byte": 'B', "T:java.lang.Character": 'C', "T:java.lang.Boolean": 'Z', "T:java.lang.Float": 'F',
	"T:java.lang.Double": 'D'}

var boxOf = map[byte]string{'I': "Integer", 'J': "Long", 'S': "Short", 'B': "Byte", 'C': "Character",
	'Z': "Boolean", 'F': "Float", 'D': "Double"}

// box is valueOf: the cached object for the values Java caches (JLS 5.1.7), a new one otherwise.
func (s *Simulator) box(p prim) *obj {
	name := boxOf[p.t]
	class := "T:java.lang." + name
	o := &obj{class: class, fields: map[string]any{"F:java.lang." + name + ".value:" + string([]byte{p.t}): p}}
	cached := false
	switch p.t {
	case 'Z':
		cached = true
	case 'C':
		cached = p.v <= 127
	case 'B', 'S', 'I', 'J':
		cached = int64(p.v) >= -128 && int64(p.v) <= 127
	}
	if cached {
		key := fmt.Sprintf("%c%d", p.t, p.v)
		if c := s.boxes[key]; c != nil {
			return c
		}
		s.boxes[key] = o
	}
	return o
}

// toText is String.valueOf of a concatenation operand.
func (s *Simulator) toText(v any) []uint16 {
	switch x := v.(type) {
	case nil:
		return utf16("null")
	case *jstr:
		return x.u
	case prim:
		switch x.t {
		case 'Z':
			if x.v != 0 {
				return utf16("true")
			}
			return utf16("false")
		case 'C':
			return []uint16{uint16(x.v)}
		case 'F', 'D':
			abortf("a float as text")
		}
		return utf16(strconv.FormatInt(int64(x.v), 10))
	case *obj:
		if t, ok := boxClass[x.class]; ok && t != 'F' && t != 'D' {
			for _, val := range x.fields {
				return s.toText(val)
			}
		}
		abortf("toString of a %s", strings.TrimPrefix(x.class, "T:"))
	}
	abortf("an array as text")
	return nil
}

func (s *Simulator) unary(op string, v any) any {
	p, ok := v.(prim)
	if !ok {
		abortf("a unary operator on a reference")
	}
	switch op {
	case "!":
		return boolean(p.v == 0)
	case "+":
		return p
	case "-":
		switch p.t {
		case 'I':
			return prim{'I', uint64(int64(-int32(p.v)))}
		case 'J':
			return prim{'J', uint64(-int64(p.v))}
		case 'F':
			return prim{'F', uint64(math.Float32bits(-math.Float32frombits(uint32(p.v))))}
		case 'D':
			return prim{'D', math.Float64bits(-math.Float64frombits(p.v))}
		}
	case "~":
		switch p.t {
		case 'I':
			return prim{'I', uint64(int64(^int32(p.v)))}
		case 'J':
			return prim{'J', ^p.v}
		}
	}
	abortf("unary %s on %c", op, p.t)
	return nil
}

// binary applies a binary operator at a promoted type (JLS 15.17-15.24).
func (s *Simulator) binary(op string, t byte, lv, rv any) any {
	l, ok1 := lv.(prim)
	r, ok2 := rv.(prim)
	if !ok1 || !ok2 {
		abortf("an operator on references")
	}
	if op == "<<" || op == ">>" || op == ">>>" {
		l = s.convert(l, promote(l.t))
		shift := uint(int64(r.v))
		switch l.t {
		case 'I':
			x := int32(l.v)
			shift &= 31
			switch op {
			case "<<":
				return prim{'I', uint64(int64(x << shift))}
			case ">>":
				return prim{'I', uint64(int64(x >> shift))}
			default:
				return prim{'I', uint64(int64(int32(uint32(x) >> shift)))}
			}
		case 'J':
			x := int64(l.v)
			shift &= 63
			switch op {
			case "<<":
				return prim{'J', uint64(x << shift)}
			case ">>":
				return prim{'J', uint64(x >> shift)}
			default:
				return prim{'J', uint64(x) >> shift}
			}
		}
		abortf("a shift of %c", l.t)
	}
	l, r = s.convert(l, t), s.convert(r, t)
	switch t {
	case 'Z':
		a, b := l.v != 0, r.v != 0
		switch op {
		case "&":
			return boolean(a && b)
		case "|":
			return boolean(a || b)
		case "^":
			return boolean(a != b)
		case "==":
			return boolean(a == b)
		case "!=":
			return boolean(a != b)
		}
	case 'I':
		a, b := int32(l.v), int32(r.v)
		switch op {
		case "+":
			return prim{'I', uint64(int64(a + b))}
		case "-":
			return prim{'I', uint64(int64(a - b))}
		case "*":
			return prim{'I', uint64(int64(a * b))}
		case "/", "%":
			if b == 0 {
				abortf("throws ArithmeticException")
			}
			if a == math.MinInt32 && b == -1 {
				if op == "/" {
					return prim{'I', uint64(int64(a))}
				}
				return prim{'I', 0}
			}
			if op == "/" {
				return prim{'I', uint64(int64(a / b))}
			}
			return prim{'I', uint64(int64(a % b))}
		case "&":
			return prim{'I', uint64(int64(a & b))}
		case "|":
			return prim{'I', uint64(int64(a | b))}
		case "^":
			return prim{'I', uint64(int64(a ^ b))}
		case "==", "!=", "<", "<=", ">", ">=":
			return boolean(compareInts(op, int64(a), int64(b)))
		}
	case 'J':
		a, b := int64(l.v), int64(r.v)
		switch op {
		case "+":
			return prim{'J', uint64(a + b)}
		case "-":
			return prim{'J', uint64(a - b)}
		case "*":
			return prim{'J', uint64(a * b)}
		case "/", "%":
			if b == 0 {
				abortf("throws ArithmeticException")
			}
			if a == math.MinInt64 && b == -1 {
				if op == "/" {
					return prim{'J', uint64(a)}
				}
				return prim{'J', 0}
			}
			if op == "/" {
				return prim{'J', uint64(a / b)}
			}
			return prim{'J', uint64(a % b)}
		case "&":
			return prim{'J', uint64(a & b)}
		case "|":
			return prim{'J', uint64(a | b)}
		case "^":
			return prim{'J', uint64(a ^ b)}
		case "==", "!=", "<", "<=", ">", ">=":
			return boolean(compareInts(op, a, b))
		}
	case 'F':
		a, b := math.Float32frombits(uint32(l.v)), math.Float32frombits(uint32(r.v))
		var x float32
		switch op {
		case "+":
			x = float32(a + b)
		case "-":
			x = float32(a - b)
		case "*":
			x = float32(a * b)
		case "/":
			x = float32(a / b)
		case "%":
			x = float32(math.Mod(float64(a), float64(b)))
		case "==", "!=", "<", "<=", ">", ">=":
			return boolean(compareFloats(op, float64(a), float64(b)))
		default:
			abortf("float %s", op)
		}
		return prim{'F', uint64(math.Float32bits(x))}
	case 'D':
		a, b := math.Float64frombits(l.v), math.Float64frombits(r.v)
		var x float64
		switch op {
		case "+":
			x = float64(a + b)
		case "-":
			x = float64(a - b)
		case "*":
			x = float64(a * b)
		case "/":
			x = float64(a / b)
		case "%":
			x = math.Mod(a, b)
		case "==", "!=", "<", "<=", ">", ">=":
			return boolean(compareFloats(op, a, b))
		default:
			abortf("double %s", op)
		}
		return prim{'D', math.Float64bits(x)}
	}
	abortf("operator %s at %c", op, t)
	return nil
}

func compareInts(op string, a, b int64) bool {
	switch op {
	case "==":
		return a == b
	case "!=":
		return a != b
	case "<":
		return a < b
	case "<=":
		return a <= b
	case ">":
		return a > b
	}
	return a >= b
}

func compareFloats(op string, a, b float64) bool {
	switch op {
	case "==":
		return a == b
	case "!=":
		return a != b
	case "<":
		return a < b
	case "<=":
		return a <= b
	case ">":
		return a > b
	}
	return a >= b
}

// convert is a primitive conversion (JLS 5.1.2, 5.1.3): widening and narrowing between any two numeric types,
// with Java's float-to-integer rule (NaN to 0, saturation).
func (s *Simulator) convert(p prim, to byte) prim {
	if p.t == to {
		return p
	}
	if p.t == 'Z' || to == 'Z' {
		abortf("a conversion between boolean and %c", to)
	}
	var i int64
	var d float64
	isFloat := false
	switch p.t {
	case 'F':
		d, isFloat = float64(math.Float32frombits(uint32(p.v))), true
	case 'D':
		d, isFloat = math.Float64frombits(p.v), true
	case 'C':
		i = int64(uint16(p.v))
	default:
		i = int64(p.v)
	}
	switch to {
	case 'F':
		if isFloat {
			return prim{'F', uint64(math.Float32bits(float32(d)))}
		}
		return prim{'F', uint64(math.Float32bits(float32(i)))}
	case 'D':
		if isFloat {
			return prim{'D', math.Float64bits(d)}
		}
		return prim{'D', math.Float64bits(float64(i))}
	}
	if isFloat {
		i = javaFloatToLong(d, to)
	}
	return s.narrowTo(prim{'J', uint64(i)}, to)
}

// javaFloatToLong is JLS 5.1.3's float-to-integral step: to int (for byte, short, char and int) or long.
func javaFloatToLong(d float64, to byte) int64 {
	if math.IsNaN(d) {
		return 0
	}
	if to == 'J' {
		switch {
		case d >= math.MaxInt64:
			return math.MaxInt64
		case d <= math.MinInt64:
			return math.MinInt64
		}
		return int64(d)
	}
	switch {
	case d >= math.MaxInt32:
		return math.MaxInt32
	case d <= math.MinInt32:
		return math.MinInt32
	}
	return int64(int32(d))
}

func (s *Simulator) narrowTo(p prim, to byte) prim {
	i := int64(p.v)
	switch to {
	case 'B':
		return prim{'B', uint64(int64(int8(i)))}
	case 'S':
		return prim{'S', uint64(int64(int16(i)))}
	case 'C':
		return prim{'C', uint64(uint16(i))}
	case 'I':
		return prim{'I', uint64(int64(int32(i)))}
	case 'J':
		return prim{'J', uint64(i)}
	}
	return s.convert(p, to)
}

// same is reference equality (==); strings compare by value only when both are compile-time constants in Java,
// which a simulation can't tell apart, so comparing two strings aborts.
func (s *Simulator) same(l, r any) bool {
	if l == nil || r == nil {
		return l == nil && r == nil
	}
	if _, ok := l.(*jstr); ok {
		abortf("== on strings")
	}
	return l == r
}

func (s *Simulator) equalValues(l, r any) bool {
	if a, ok := l.(*jstr); ok {
		b, ok := r.(*jstr)
		return ok && unitsEqual(a.u, b.u)
	}
	lp, ok1 := l.(prim)
	rp, ok2 := r.(prim)
	if !ok1 || !ok2 {
		abortf("a switch label that isn't a constant")
	}
	return int64(s.convert(lp, 'J').v) == int64(s.convert(rp, 'J').v)
}

func unitsEqual(a, b []uint16) bool {
	if len(a) != len(b) {
		return false
	}
	for i := range a {
		if a[i] != b[i] {
			return false
		}
	}
	return true
}

// instanceOf is a runtime type test of a non-null value against a descriptor.
func (s *Simulator) instanceOf(v any, desc string) bool {
	switch x := v.(type) {
	case *jstr:
		switch desc {
		case "Ljava/lang/String;", "Ljava/lang/Object;", "Ljava/lang/CharSequence;", "Ljava/lang/Comparable;",
			"Ljava/io/Serializable;":
			return true
		}
		return false
	case *arr:
		if desc == "Ljava/lang/Object;" || desc == x.elem || desc == "["+x.elem {
			return true
		}
		if strings.HasPrefix(desc, "[") && len(x.elem) > 1 && len(desc) > 1 {
			return x.elem == desc[1:] || desc[1:] == "Ljava/lang/Object;"
		}
		return desc == "Ljava/lang/Cloneable;" || desc == "Ljava/io/Serializable;"
	case *obj:
		want := TypeOfSig(desc)
		if want == "T:java.lang.Object" {
			return true
		}
		return s.subtype(x.class, want)
	}
	return false
}

func (s *Simulator) subtype(sym, want string) bool {
	if sym == want {
		return true
	}
	t := s.X.Types[sym]
	if t == nil {
		return false
	}
	if t.Super != "" && s.subtype(t.Super, want) {
		return true
	}
	for _, i := range t.Ifaces {
		if s.subtype(i, want) {
			return true
		}
	}
	return false
}

func (s *Simulator) args(f *frame, list []*ir.Node) []any {
	out := make([]any, len(list))
	for i, a := range list {
		out[i] = s.eval(f, a)
	}
	return out
}

// newObject is `new C(args)`: C is initialized, the object allocated with default fields, and the constructor run.
func (s *Simulator) newObject(f *frame, n *ir.Node) any {
	if n.Decl != nil || n.Outer != nil {
		abortf("an anonymous or inner class instance")
	}
	owner, _, _ := SplitMethod(n.Sym)
	t := s.X.Types[owner]
	if t == nil {
		abortf("allocates %s, outside the corpus", strings.TrimPrefix(owner, "T:"))
	}
	if t.Node.Nesting == "inner" || t.Node.Nesting == "local" || t.Node.Nesting == "anonymous" {
		abortf("allocates the inner class %s", strings.TrimPrefix(owner, "T:"))
	}
	if hasMod(t.Node, "abstract") || t.Interface() {
		abortf("instantiates an abstract class")
	}
	if fb := s.Policy.ForbiddenType(s.X, owner); fb != "" {
		abortf("allocates a %s (S5)", fb)
	}
	args := s.args(f, n.Args)
	s.initClass(owner)
	o := &obj{class: owner, fields: map[string]any{}}
	s.construct(o, n.Sym, args)
	return o
}

// construct runs a constructor on o: its explicit or implicit this(...) or super(...) call, then (after a
// super(...)) the class's instance field initializers and instance blocks, then the rest of its body.
func (s *Simulator) construct(o *obj, ctor string, args []any) {
	owner, _, _ := SplitMethod(ctor)
	if owner == "T:java.lang.Object" || owner == "T:java.lang.Enum" {
		return // Object's constructor does nothing; Enum's name and ordinal are set by enumConstant
	}
	t := s.X.Types[owner]
	if t == nil {
		abortf("a constructor outside the corpus: %s", ctor)
	}
	m := s.X.Methods[ctor]
	s.depth++
	defer func() { s.depth-- }()
	if s.depth > 200 {
		abortf("constructor recursion")
	}
	f := &frame{this: o, locals: map[string]any{}, method: ctor}
	if m == nil {
		// an implicit constructor javac didn't record
		if t.Super != "" {
			s.construct(o, "M:"+strings.TrimPrefix(t.Super, "T:")+".<init>()V", nil)
		}
		s.instanceInits(f, t)
		return
	}
	s.bind(f, m, args)
	if m.Origin == "mandated" && t.Node.JavaKind == "record" {
		// the canonical constructor javac generates: super(), then each component's field from its parameter
		if t.Super != "" {
			s.construct(o, "M:"+strings.TrimPrefix(t.Super, "T:")+".<init>()V", nil)
		}
		for _, p := range m.Params {
			for _, fd := range t.Fields {
				if !hasMod(fd, "static") && fd.Name == p.Name {
					o.fields[fd.Sym] = f.locals[p.Local]
				}
			}
		}
		return
	}
	stmts := m.Body.Stmts
	start := 0
	if len(stmts) > 0 && stmts[0].K == "CtorCall" {
		cc := stmts[0]
		s.ctorCall(f, cc)
		start = 1
		if cc.Kind == "super" {
			s.instanceInits(f, t)
		}
	} else {
		if t.Super != "" {
			s.construct(o, "M:"+strings.TrimPrefix(t.Super, "T:")+".<init>()V", nil)
		}
		s.instanceInits(f, t)
	}
	for _, st := range stmts[start:] {
		c := s.exec(f, st)
		if c.kind == ctlReturn {
			break
		}
		if c.kind != ctlNormal {
			abortf("a constructor completed abruptly")
		}
	}
}

// ctorCall runs this(...) or super(...) on the frame's object.
func (s *Simulator) ctorCall(f *frame, n *ir.Node) {
	if n.Outer != nil {
		abortf("an outer instance in a constructor call")
	}
	args := s.args(f, n.Args)
	s.construct(f.this, n.Sym, args)
}

func (s *Simulator) instanceInits(f *frame, t *Type) {
	for _, m := range t.Node.Members {
		switch {
		case m.K == "Field" && !hasMod(m, "static") && m.Init != nil:
			f.this.fields[m.Sym] = s.coerce(s.eval(f, m.Init), ir.Erase(m.Type, nil))
		case m.K == "Init" && !m.Static:
			s.exec(f, m.Body)
		}
	}
}

func (s *Simulator) bind(f *frame, m *ir.Node, args []any) {
	if len(m.Params) != len(args) {
		abortf("%s takes %d arguments, given %d", m.Sym, len(m.Params), len(args))
	}
	for i, p := range m.Params {
		f.locals[p.Local] = s.coerce(args[i], ir.Erase(p.Type, nil))
	}
}

func (s *Simulator) newArray(f *frame, n *ir.Node) any {
	t := ir.Erase(n.T, nil)
	if !strings.HasPrefix(t, "[") {
		abortf("an array of type %s", n.T)
	}
	if len(n.Elems) > 0 || len(n.Dims) == 0 {
		a := &arr{elem: t[1:]}
		for _, e := range n.Elems {
			var v any
			if e.K == "NewArray" && e.T == "" {
				abortf("a nested array initializer without a type")
			}
			v = s.coerce(s.eval(f, e), t[1:])
			a.vals = append(a.vals, v)
		}
		return a
	}
	dims := make([]int, len(n.Dims))
	for i, d := range n.Dims {
		v := int32(s.eval(f, d).(prim).v)
		if v < 0 {
			abortf("throws NegativeArraySizeException")
		}
		if v > 1<<20 {
			abortf("an array of %d elements", v)
		}
		dims[i] = int(v)
	}
	return s.makeArray(t, dims)
}

func (s *Simulator) makeArray(t string, dims []int) *arr {
	a := &arr{elem: t[1:], vals: make([]any, dims[0])}
	for i := range a.vals {
		if len(dims) > 1 {
			a.vals[i] = s.makeArray(t[1:], dims[1:])
		} else {
			a.vals[i] = s.zero(t[1:])
		}
	}
	return a
}

// call runs a method call: static and special calls go to javac's method, virtual and interface calls to the
// receiver's exact class's implementation.
func (s *Simulator) call(f *frame, n *ir.Node) any {
	owner, name, desc := SplitMethod(n.Sym)
	if p := s.Policy.UnsafeCall(n.Sym); p != "" {
		abortf("calls %s (S3)", n.Sym)
	}
	if s.Policy.HandleCall(n.Sym) {
		return nil // R29: the handle disappears
	}
	var recv any
	if n.Dispatch != "static" {
		if n.Recv != nil {
			recv = s.eval(f, n.Recv)
		} else {
			recv = f.this
		}
	}
	args := s.args(f, n.Args)
	if v, ok := s.intrinsic(n.Sym, recv, args); ok {
		return v
	}
	var m *ir.Node
	switch n.Dispatch {
	case "static":
		s.initClass(owner)
		m = s.X.Methods[n.Sym]
	case "special":
		m = s.X.Methods[n.Sym]
	case "super":
		m = s.X.Resolve(owner, name+params(desc))
	default:
		o, ok := recv.(*obj)
		if !ok {
			if recv == nil {
				abortf("throws NullPointerException")
			}
			abortf("calls %s on a %T", n.Sym, recv)
		}
		m = s.X.Resolve(o.class, name+params(desc))
	}
	if m != nil && m.Body == nil && m.Origin == "mandated" && len(m.Params) == 0 {
		// a record's generated accessor reads the component's field
		if o, ok := recv.(*obj); ok {
			if t := s.X.Owner[m]; t != nil && t.Node.JavaKind == "record" {
				for _, fd := range t.Fields {
					if !hasMod(fd, "static") && fd.Name == m.Name {
						return s.field(o, fd.Sym)
					}
				}
			}
		}
	}
	if m == nil || m.Body == nil {
		abortf("calls %s, which has no body here", n.Sym)
	}
	if hasMod(m, "native") {
		abortf("calls the native %s", m.Sym)
	}
	fr := &frame{locals: map[string]any{}, method: m.Sym}
	if !hasMod(m, "static") {
		o, ok := recv.(*obj)
		if !ok {
			abortf("an instance call on a %T", recv)
		}
		fr.this = o
	}
	s.bind(fr, m, args)
	s.depth++
	defer func() { s.depth-- }()
	if s.depth > 200 {
		abortf("call recursion")
	}
	c := s.exec(fr, m.Body)
	if c.kind == ctlReturn {
		return s.coerce(c.value, ir.Erase(m.Returns, nil))
	}
	return nil
}

// intrinsic answers the String methods a simulation can (Strings are values here, not the JDK's byte arrays).
func (s *Simulator) intrinsic(sym string, recv any, args []any) (any, bool) {
	str, ok := recv.(*jstr)
	if !ok {
		if recv == nil && strings.HasPrefix(sym, "M:java.lang.String.") && !strings.Contains(sym, "valueOf") {
			if strings.HasPrefix(sym, "M:java.lang.String.") {
				abortf("throws NullPointerException")
			}
		}
		return nil, false
	}
	switch sym {
	case "M:java.lang.String.length()I":
		return prim{'I', uint64(len(str.u))}, true
	case "M:java.lang.String.isEmpty()Z":
		return boolean(len(str.u) == 0), true
	case "M:java.lang.String.charAt(I)C":
		i := int64(int32(args[0].(prim).v))
		if i < 0 || i >= int64(len(str.u)) {
			abortf("throws StringIndexOutOfBoundsException")
		}
		return prim{'C', uint64(str.u[i])}, true
	case "M:java.lang.String.equals(Ljava/lang/Object;)Z":
		o, ok := args[0].(*jstr)
		return boolean(ok && unitsEqual(o.u, str.u)), true
	case "M:java.lang.String.hashCode()I":
		var h int32
		for _, u := range str.u {
			h = 31*h + int32(u)
		}
		return prim{'I', uint64(int64(h))}, true
	case "M:java.lang.String.toString()Ljava/lang/String;", "M:java.lang.String.intern()Ljava/lang/String;":
		return str, true
	case "M:java.lang.String.toCharArray()[C":
		// CL83: a new array of the units (CharacterData's tables, `("...").toCharArray()`)
		a := &arr{elem: "C", vals: make([]any, len(str.u))}
		for i, u := range str.u {
			a.vals[i] = prim{'C', uint64(u)}
		}
		return a, true
	}
	abortf("calls %s (String is a value in the simulator)", sym)
	return nil, false
}

// --- snapshot ---

// snapshot writes a simulated class's statics in the canonical form (snapshot.go).
func (s *Simulator) snapshot(sym string) *ClassSnap {
	t := s.X.Types[sym]
	cs := &ClassSnap{Class: sym, Status: SnapOK}
	w := &simWalk{s: s, ids: map[any]int{}, cs: cs}
	for _, m := range t.Node.Members {
		if m.K != "EnumConstant" && (m.K != "Field" || (!hasMod(m, "static") && !t.Interface())) {
			continue
		}
		if m.K == "Field" && (s.Policy.HandleField(m) || s.mutable(m)) {
			continue
		}
		v, ok := s.statics[m.Sym]
		if !ok {
			v = s.zero(ir.Erase(m.Type, nil))
		}
		mark := len(cs.Objects)
		ids := len(w.ids)
		w.refused, w.self = "", ""
		if m.K == "EnumConstant" {
			w.self = m.Sym
		}
		val := w.value(v)
		w.self = ""
		if w.refused != "" {
			// as the driver does: a refused field's graph isn't part of the snapshot
			for _, o := range cs.Objects[mark:] {
				for k, id := range w.ids {
					if id == o.ID {
						delete(w.ids, k)
					}
				}
			}
			cs.Objects = cs.Objects[:mark]
			_ = ids
			cs.Fields = append(cs.Fields, SnapField{Field: m.Sym, Refused: w.refused})
			continue
		}
		cs.Fields = append(cs.Fields, SnapField{Field: m.Sym, Value: val})
	}
	cs.countRefs()
	return cs
}

// mutable reports whether a static's form is mutable: its value isn't static data, so it isn't snapshotted (and a
// JVM that ran code before the driver may have changed it).
func (s *Simulator) mutable(f *ir.Node) bool {
	cp := s.Plan.Class(s.X.Owner[f].Sym)
	if cp == nil {
		return false
	}
	fp := cp.Field(f.Sym)
	return fp != nil && fp.Form == FormMutable
}

type simWalk struct {
	s       *Simulator
	ids     map[any]int
	cs      *ClassSnap
	refused string // why the field being walked can't be snapshotted
	self    string // the enum constant whose own static is being walked: its object, not its name
}

func (w *simWalk) value(v any) string {
	switch x := v.(type) {
	case nil:
		return "null"
	case prim:
		return primText(x)
	case *jstr:
		return unitsText(x.u)
	case *obj:
		if e := w.enumRef(x); e != "" {
			// an enum's own constant is walked as its object (as the driver does); every other reference names it
			if e != "e:"+w.self {
				return e
			}
			w.self = "" // consumed: a deeper reference to the constant names it
		}
		if id, ok := w.ids[x]; ok {
			return "@" + strconv.Itoa(id)
		}
		if st := w.s.Policy.StatefulType(w.s.X, x.class); st != "" && w.refused == "" {
			w.refused = "a " + st + " (S5)"
		}
		o := &SnapObj{ID: len(w.cs.Objects) + 1, Class: x.class}
		w.ids[x] = o.ID
		w.cs.Objects = append(w.cs.Objects, o)
		for _, f := range w.s.instanceFields(x.class) {
			val, ok := x.fields[f]
			if !ok {
				_, _, desc := SplitField(f)
				val = w.s.zero(desc)
			}
			o.Fields = append(o.Fields, [2]string{f, w.value(val)})
		}
		return "@" + strconv.Itoa(o.ID)
	case *arr:
		if id, ok := w.ids[x]; ok {
			return "@" + strconv.Itoa(id)
		}
		o := &SnapObj{ID: len(w.cs.Objects) + 1, Array: "[" + x.elem}
		w.ids[x] = o.ID
		w.cs.Objects = append(w.cs.Objects, o)
		for _, e := range x.vals {
			o.Values = append(o.Values, w.value(e))
		}
		return "@" + strconv.Itoa(o.ID)
	}
	return "?"
}

// enumClass is java.lang.Enum, whose fields every enum constant's object carries first (CL78), sorted by symbol.
const enumClass = "T:java.lang.Enum"

var enumFields = []string{"F:java.lang.Enum.hash:I", "F:java.lang.Enum.name:Ljava/lang/String;",
	"F:java.lang.Enum.ordinal:I"}

// enumRef names an enum constant of another class (or of this one) by its field.
func (w *simWalk) enumRef(o *obj) string {
	t := w.s.X.Types[o.class]
	if t == nil || !t.Enum() {
		return ""
	}
	for _, m := range t.Node.Members {
		if m.K == "EnumConstant" && w.s.statics[m.Sym] == any(o) {
			return "e:" + m.Sym
		}
	}
	return ""
}

// instanceFields are a class's instance fields in the canonical order: from the top superclass down, each class's
// sorted by symbol.
func (s *Simulator) instanceFields(sym string) []string {
	return instanceFieldOrder(s.X, sym)
}

func instanceFieldOrder(x *Index, sym string) []string {
	var chain []*Type
	for t := x.Types[sym]; t != nil; t = x.Types[t.Super] {
		chain = append(chain, t)
		if t.Super == "" {
			break
		}
	}
	var out []string
	if n := len(chain); n > 0 && chain[n-1].Super == enumClass && x.Types[enumClass] == nil {
		out = append(out, enumFields...) // a corpus without java.lang.Enum (a golden case): its fields as Temurin's
	}
	for i := len(chain) - 1; i >= 0; i-- {
		var names []string
		for _, f := range chain[i].Fields {
			if !hasMod(f, "static") {
				names = append(names, f.Sym)
			}
		}
		sort.Strings(names)
		out = append(out, names...)
	}
	return out
}

func primText(p prim) string {
	switch p.t {
	case 'Z':
		if p.v != 0 {
			return "true"
		}
		return "false"
	case 'C':
		return strconv.FormatUint(uint64(uint16(p.v)), 10)
	case 'F':
		return "f:" + strconv.FormatInt(int64(int32(uint32(p.v))), 10)
	case 'D':
		return "d:" + strconv.FormatInt(int64(p.v), 10)
	}
	return strconv.FormatInt(int64(p.v), 10)
}

func unitsText(u []uint16) string {
	parts := make([]string, len(u))
	for i, x := range u {
		parts[i] = strconv.FormatUint(uint64(x), 16)
	}
	return "s:" + strings.Join(parts, " ")
}
