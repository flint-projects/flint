// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"strconv"
	"strings"

	"flint/tools/porter/internal/tables"
)

// CallsName is the calls pass's name.
const CallsName = "calls"

// CallsPass is L10 (compiler-ir.md 2.1, 1.10). B4 built its B3 part: a local or parameter reads by its D name (the
// control pass names it); a field of the class names its D storage (R24's name_), bare unless a local of that D name
// hides it; a static of another type is spelled through its row; an array variable's length is `cast(int) a.length`
// (R26: a null D array is empty).
//
// B5 adds the calls. javac's resolved method (the call's sym) is mapped to its D target through the declaration facts
// (Decls.Callee): a method of the class, a mapped member of another type through its row, or an engine binding;
// javac's symbol owner says whether it is inherited (B30), so no supertype is walked and no overload is chosen again
// (B12, B34). A call through a class reference is B22 (nulls places its check), on a call's result B29 (order gives
// the receiver a temporary), on a String variable B21 or B24, on an array clone() B31's dup; `super.m()` is B34;
// `new` (B12) and `throw new` (B11) take the constructor javac chose; a constructor's this(...) or super(...) is B23,
// with R8's file and line for a Throwable; `Objects.requireNonNull` as a statement, and a String or array guard
// `if (x == null) throw new NullPointerException(...)`, are B18; a field of another object of the class is B26; a
// field of a supertype named without its type is B30, and a static of another type named so is B34; `instanceof`
// gets its D type (B25; nulls lowers it). The arguments are checked in the invocation context (JLS 5.3, I2) as the D
// parameters take them.
var CallsPass = &Pass{Name: CallsName, Version: 2, Stage: StageJL, Needs: []string{"fir", "operators"},
	Gives: []string{"calls"}, After: []string{OperatorsName}, Run: func(s *State) error {
		decls := s.decls()
		eachCode(s.Corpus, func(cd code) { callsCode(cd, decls) })
		return nil
	}}

func callsCode(cd code, decls Decls) {
	cd.library = libMode(decls)
	c := &calls{cd: cd, decls: decls, thrown: map[*Node]bool{}, statementForm: map[*Node]bool{}, plainStore: map[*Node]bool{},
		atomic: map[*Node]*FieldFact{}, assignStmt: map[*Node]bool{},
		handles: map[*Node]string{}, consumed: map[*Node]bool{}}
	c.handleScan(cd)
	if cd.library {
		c.formatterScan(cd)
	}
	for _, root := range codeRoots(cd.member) {
		Walk(*root, "", func(_ string, n *Node) bool {
			switch n.K {
			case "Throw":
				if n.X != nil && n.X.K == "New" {
					c.thrown[n.X] = true // `throw new X(...)` is B11's form, not B12's object creation
				}
			case "ExprStmt":
				if n.X != nil && n.X.K == "Assign" {
					c.assignStmt[n.X] = true
					if l := n.X.Lhs; cd.library && l != nil && l.K == "GetField" && l.Recv != nil && l.Recv.K != "This" &&
						simpleValue(n.X.Rhs) {
						c.plainStore[l] = true // CL86: a write of another object's field whose value has no effect
					}
				}
				if requireNonNull(n.X) {
					c.statementForm[n.X] = true
				} else if n.X.K == "Assign" && requireNonNull(n.X.Rhs) {
					c.statementForm[n.X.Rhs] = true
				}
			}
			return n.K != "Refused"
		})
	}
	names := &scopes{decls: decls, cd: cd}
	names.walk(func(n *Node, sc *scopes) *Node { return c.expr(n, sc) })
	if m := cd.member; (m.K == "Method" || m.K == "Init") && m.Body != nil {
		c.statements(m.Body)
	}
}

type calls struct {
	cd    code
	decls Decls
	sc    *scopes // the locals visible at the call being lowered (a local hides a function of its name)
	// thrown are the objects `throw new` creates; statementForm are the Objects.requireNonNull calls B18 lowers as
	// statements (calls's statement walk takes them after the expressions).
	thrown        map[*Node]bool
	statementForm map[*Node]bool
	// atomic are the volatile fields' writes field lowered (decision 4: B46 takes their assignment); assignStmt are
	// the assignments that are a whole statement.
	atomic     map[*Node]*FieldFact
	assignStmt map[*Node]bool
	// plainStore are the targets of whole-statement assignments to another object's field whose value has no effect
	// (CL86): Java's NullPointerException for a null object comes after the value, which then can't be observed
	plainStore map[*Node]bool
	// handles are the reads of R29's VarHandle and Unsafe handles, by node, with their specs; consumed are those B47
	// takes (a handle call's receiver and handle arguments).
	handles  map[*Node]string
	consumed map[*Node]bool
	// formatters are CL100's calls whose last argument is a formatter field library.json's intrinsic names, with the
	// template argument it picks; formatterArgs are those arguments, which the call drops.
	formatters    map[*Node]string
	formatterArgs map[*Node]bool
}

func callsRefuse(n *Node, r *Refusal) *Node { return refused(n, r, CallsName) }

// localClass reports whether a member symbol's owner is a local or anonymous class (javac's binary name Outer$1Name).
func localClass(sym string) bool {
	owner := symOwner(sym)
	for i := 0; i+1 < len(owner); i++ {
		if owner[i] == '$' && owner[i+1] >= '0' && owner[i+1] <= '9' {
			return true
		}
	}
	return false
}

// supertypesD refuses a local or anonymous class (R13) whose superclass or interfaces have no D declaration yet (B3's
// facts, B7's for a generic one): R13 lowers the class only over declared bases.
func supertypesD(cd code, decls Decls, t *Node) *Refusal {
	if t == nil {
		return nil
	}
	for _, s := range append([]string{t.Super}, t.Interfaces...) {
		if s == "" || s == sigObject {
			continue
		}
		if _, _, r := decls.TypeD(cd.owner, cd.member, s); r != nil {
			return r
		}
	}
	return nil
}

// refusedBelow reports whether a node's operands hold a refusal at any depth.
func refusedBelow(n *Node) bool {
	for _, ch := range n.Children() {
		if holdsRefusal(ch.Node) {
			return true
		}
	}
	return false
}

// keep is a refusal of a form B5's passes keep (no rule takes it yet), as Refuse is B4's.
func keep(form, format string, args ...any) *Refusal {
	r := Refuse(form, format, args...)
	r.Slice = "B5"
	return r
}

// expr lowers one expression, children first, with the locals visible where it stands.
func (c *calls) expr(n *Node, sc *scopes) *Node {
	cd, decls := c.cd, c.decls
	target := sc.targets[n]
	switch n.K {
	case "Local":
		if !target && !n.Implicit {
			tag(n, "B3")
		}
	case "This":
		if n.Depth > 0 {
			if _, r := outerType(cd, n); r != nil {
				return callsRefuse(n, r)
			}
			if cd.member.K == "Method" && contains(cd.member.Mods, "static") {
				return callsRefuse(n, Refuse("this in a static member", ""))
			}
			if !n.Implicit {
				tag(n, "B3", "B48") // R13's outer instance: D's `this.outer`
			}
			return n
		}
		if cd.member.K == "Method" && contains(cd.member.Mods, "static") {
			return callsRefuse(n, Refuse("this in a static member", ""))
		}
		tag(n, "B3")
	case "GetField":
		x := field(cd, decls, n, sc, target, target && c.plainStore[n])
		if x != n || x.K != "GetField" {
			return x
		}
		owner := cd.owner
		if n.Recv != nil && n.Recv.K == "This" && n.Recv.Depth > 0 {
			// B48's `this.outer.f`: the field's facts are the enclosing class's, so a volatile one is B46's atomic
			// access there too (ScheduledThreadPoolExecutor.ScheduledFutureTask#cancel's removeOnCancel)
			if outer, r := outerType(cd, n.Recv); r == nil {
				owner = outer
			}
		}
		if f, r := decls.Field(owner, n.Sym); r == nil && f.Atomic != "" {
			if target {
				c.atomic[n] = f // its assignment takes it (B46)
				return n
			}
			return atomicRead(f, n)
		}
		return n
	case "Assign":
		if f := c.atomic[n.Lhs]; f != nil {
			return c.atomicWrite(n, f)
		}
	case "CompoundAssign":
		if c.atomic[n.Lhs] != nil {
			return callsRefuse(n, keep("volatile compound assignment", "%s (B46: an atomic read-modify-write)",
				n.Lhs.DName))
		}
	case "IncDec":
		if c.atomic[n.X] != nil {
			return callsRefuse(n, keep("volatile ++/--", "%s (B46: an atomic read-modify-write)", n.X.DName))
		}
	case "GetStatic":
		if c.formatterArgs[n] {
			return n // CL100: the intrinsic's formatter, which its call drops
		}
		if c.consumed[n] {
			tag(n, "R29") // B47 takes it: the handle call's receiver or field offset
			return n
		}
		return static(cd, decls, n, target)
	case "ArrayLen":
		x := n.X
		if x.K == "Refused" {
			return n
		}
		lengthOf := func(x *Node) bool {
			return x.K == "Local" || (x.K == "GetField" && x.Recv != nil && x.Recv.K == "This" && x.Recv.Depth == 0) ||
				(x.K == "GetField" && contains(x.Rules, "B26")) || (x.K == "GetStatic" && own(cd.owner, x.Sym))
		}
		// CL99: the length of an element of such an array (CRC32C's byteTables[0].length), its index without effect:
		// the arrays pass checks the index as for any element read
		element := cd.library && x.K == "ArrayGet" && x.X != nil && lengthOf(x.X) && x.I != nil && !hasEffect(x.I)
		if !lengthOf(x) && !element {
			return callsRefuse(n, Refuse("field access", "length of a %s", x.K))
		}
		tag(n, "B3")
		addAdapted(cd, "R26") // a null array's length is 0 in D, NullPointerException in Java
	case "Call", "New", "InstanceOf":
		if (n.K == "New" || n.K == "Call") && localClass(n.Sym) && !(cd.owner.By == DesugarName && own(cd.owner, n.Sym)) {
			// a local class's: control refuses its declaration (B6), so nothing may still name its constructor or
			// its methods
			return callsRefuse(n, Defer("B6", "R13", "local class", "%s", symName(n.Sym)))
		}
		if refusedBelow(n) {
			return n // an operand's operand is refused: the first refusal is that one
		}
	}
	switch n.K {
	case "Call":
		if c.cd.library && n.Sym == "M:jdk.internal.reflect.Reflection.getCallerClass()Ljava/lang/Class;" &&
			tables.CallerClassNull(cd.member.Element) != "" {
			// library.json's callerClassNull (coordinator decision): no SecurityManager, the caller class is null
			lit := &Node{K: "Lit", T: sigNull, P: n.P, Implicit: n.Implicit, Parens: n.Parens}
			tag(lit, "B2")
			return lit
		}
		if c.statementForm[n] {
			return n // Objects.requireNonNull as a statement: the statement walk lowers it (B18)
		}
		if n.Recv != nil && c.consumed[n.Recv] {
			return c.handleCall(n, sc)
		}
		c.sc = sc
		return c.call(n)
	case "New":
		return c.newObject(n)
	case "InstanceOf":
		return c.instanceOf(n)
	case "Lambda", "MethodRef":
		// R9 lowers to a D delegate where the callee takes one, else to an anonymous class implementing the
		// interface; both need the interface's D declaration first (B3's facts, B7's for a generic one)
		if _, _, r := decls.TypeD(cd.owner, cd.member, n.Iface); r != nil {
			return callsRefuse(n, r)
		}
		return callsRefuse(n, Defer("B6", "R9", "lambda or method reference", "%s", n.Iface))
	case "SwitchExpr":
		return callsRefuse(n, Defer("B6", "B15", "switch expression", ""))
	case "ClassLit":
		return callsRefuse(n, Defer("B3", "R4", "class literal", "%s", n.Type))
	}
	return n
}

// field is B3's read or write of a field of this object, B30's read of a supertype's, and B26's read of a field of
// another object of the class.
func field(cd code, decls Decls, n *Node, sc *scopes, target, store bool) *Node {
	recv := n.Recv
	if recv.K == "Refused" {
		return n
	}
	if recv.K == "This" {
		recv.Rules = without(recv.Rules, "B3") // the field's read is the B3 form, not its receiver
	}
	if recv.K != "This" {
		return otherField(cd, decls, n, target, store)
	}
	if recv.Depth > 0 {
		return outerField(cd, decls, n, target)
	}
	if !own(cd.owner, n.Sym) {
		return inheritedField(cd, decls, n, sc, target)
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
	hideThis(n, recv, sc, f.DName)
	return n
}

// atomicRead is B46 (decision 4): a volatile field's read is its flint:conc storage's sequentially consistent load,
// ProcessSlot's getVolatile, or ProcessWord's get as the field's Java type: a boolean is the word's non-zero, an int,
// short, byte or char its narrowing, a long the word itself.
func atomicRead(f *FieldFact, n *Node) *Node {
	get := &Node{K: "DCall", Callee: "get", Recv: n, T: "J", Implicit: true, By: CallsName}
	var out *Node
	switch {
	case f.Atomic == "slot":
		get.Callee, get.T = "getVolatile", n.T
		out = get
	case n.T == "J":
		out = get
	case n.T == "Z":
		zero := &Node{K: "Lit", T: "I", C: "0", Implicit: true}
		out = &Node{K: "Binary", Op: "!=", OpType: "J", L: get, R: zero, T: "Z", Implicit: true, By: CallsName}
	default:
		out = &Node{K: "Conv", Kind: "narrow", X: get, T: n.T, DType: primD(n.T), Implicit: true,
			By: CallsName}
	}
	out.P, out.Implicit = n.P, n.Implicit
	if len(out.P) != 2 {
		out.Implicit = true
	}
	tag(out, "B46")
	out.Parens, n.Parens = n.Parens, 0
	return out
}

// atomicWrite is B46 (decision 4): a volatile field's assignment statement is its storage's sequentially consistent
// store, ProcessSlot's setVolatile or ProcessWord's set (D widens a boolean, an int, a short, a byte or a char to the
// word's long). An assignment used as a value is refused: the store returns nothing.
func (c *calls) atomicWrite(n *Node, f *FieldFact) *Node {
	if !c.assignStmt[n] {
		return callsRefuse(n, keep("volatile write inside an expression", "%s (B46)", n.Lhs.DName))
	}
	if refusedBelow(n) {
		return n
	}
	set := &Node{K: "DCall", Callee: "set", Recv: n.Lhs, Args: []*Node{n.Rhs}, T: "V", P: n.P, Implicit: n.Implicit,
		By: CallsName}
	if f.Atomic == "slot" {
		set.Callee = "setVolatile"
	}
	set.Rules = append(set.Rules, n.Rules...)
	tag(set, "B46")
	return set
}

// typeSig is a Type's own class type as a signature.
func typeSig(t *Node) string {
	return "L" + strings.ReplaceAll(strings.TrimPrefix(t.Sym, "T:"), ".", "/") + ";"
}

// hideThis: `this.key = key`: a local of the field's D name hides it, so the field keeps `this.`; otherwise it is
// bare.
func hideThis(n, recv *Node, sc *scopes, d string) {
	recv.Implicit = !sc.visible(d)
	if !recv.Implicit && len(recv.P) != 2 {
		recv.P = append([]int(nil), n.P...)
	}
}

// writableInherited reports a supertype's field the whole-library compile lets a class write as Java does: the
// supertype is compiled and the field a plain D field (GZIPOutputStream's usesDefaultDeflater), not final, static,
// atomic or another type's spelling.
func writableInherited(decls Decls, owner *Node, sym string) bool {
	f, r := decls.Inherited(owner, sym)
	return r == nil && f != nil && !f.Final && !f.Static && f.Atomic == "" && f.Callee == "" && f.Handle == ""
}

// inheritedField is B30: a supertype's field the class names without its type (javac's owner is the supertype), read
// through its mapped D member; Java may write it, the D port of the supertype may not let it (R24).
func inheritedField(cd code, decls Decls, n *Node, sc *scopes, target bool) *Node {
	if target && !(cd.library && writableInherited(decls, cd.owner, n.Sym)) {
		return callsRefuse(n, keep("inherited field write", "%s", symName(n.Sym)))
	}
	f, r := decls.Inherited(cd.owner, n.Sym)
	if r != nil {
		return callsRefuse(n, r)
	}
	for _, imp := range f.Imports {
		addImportEntry(cd.owner, imp)
	}
	if !n.Implicit {
		tag(n, "B3", "B30")
	}
	n.DName = f.DName
	hideThis(n, n.Recv, sc, f.DName)
	return n
}

// simpleValue reports a Java value whose evaluation has no effect and can't throw (CL86's stores): a literal, a local,
// a field of this object, and the operators and primitive conversions over them, division and unboxing excepted.
func simpleValue(n *Node) bool {
	ok := true
	Walk(n, "", func(_ string, x *Node) bool {
		switch x.K {
		case "Lit", "Local", "This":
		case "GetField":
			ok = ok && x.Recv != nil && x.Recv.K == "This" && x.Recv.Depth == 0
		case "Unary":
			ok = ok && !strings.Contains(x.Op, "++") && !strings.Contains(x.Op, "--")
		case "Binary":
			ok = ok && x.Op != "/" && x.Op != "%"
		case "Conv":
			ok = ok && (x.Kind == "widen" || x.Kind == "narrow")
		case "Cast":
			ok = ok && isPrim(x.Type)
		default:
			ok = false
		}
		return ok
	})
	return ok
}

// otherField is B26: a field of another object of the class (`other.x` in equals), read through its D storage. nulls
// decides its check (Java throws NullPointerException for a null object).
func otherField(cd code, decls Decls, n *Node, target, store bool) *Node {
	recv := n.Recv
	if target && !store {
		return callsRefuse(n, keep("assignment target", "a field of another object"))
	}
	if !variable(recv) && !(recv.K == "GetField" && contains(recv.Rules, "B26")) {
		return callsRefuse(n, keep("field access", "of a %s", recv.K))
	}
	if recv.Parens > 0 || recv.T != typeSig(cd.owner) || !own(cd.owner, n.Sym) {
		// a field of another class's object: its D storage is that class's fact (B3); the whole-library compile
		// declares every class, so it reads one D lets the reader see (CL86), with B26's null check
		if o, ok := decls.(interface {
			OtherField(*Node, string) (*FieldFact, *Refusal)
		}); ok && cd.library && recv.Parens == 0 && classType(recv.T) {
			f, r := o.OtherField(cd.owner, n.Sym)
			if r != nil {
				return callsRefuse(n, r)
			}
			if target && f.Final {
				return callsRefuse(n, Refuse("final field write", "%s", f.DName))
			}
			tag(n, "B3", "B26")
			n.DName = f.DName
			return n
		}
		return callsRefuse(n, Defer("B3", "B22", "field of a reference", "%s", symName(n.Sym)))
	}
	f, r := decls.Field(cd.owner, n.Sym)
	if r != nil {
		return callsRefuse(n, r)
	}
	if f.Static {
		return callsRefuse(n, keep("static field through a reference", "%s", symName(n.Sym)))
	}
	for _, imp := range f.Imports {
		addImportEntry(cd.owner, imp)
	}
	tag(n, "B3", "B26")
	n.DName = f.DName
	return n
}

// static is B3's read of a static field: the class's own by its D name, another type's through its row. A static of
// another type named without its type is B30's when a supertype declares it, else B34's (a static import, an outer
// or interface constant javac resolved), spelled through its row.
func static(cd code, decls Decls, n *Node, target bool) *Node {
	if !target && n.C != "" && libMode(decls) && (isPrim(n.T) || n.T == sigString) {
		// C1 (JLS 13.1): a constant variable's read is its value, as javac compiles it: the whole-library compile
		// writes the literal, so the reader imports nothing for it (Object#wait's Long.MAX_VALUE pulled java.lang's
		// core into every class's closure)
		lit := &Node{K: "Lit", T: n.T, C: n.C, P: n.P, Implicit: n.Implicit, Parens: n.Parens}
		tag(lit, "B2")
		return lit
	}
	var f *FieldFact
	var r *Refusal
	rules := []string{"B3"}
	if !own(cd.owner, n.Sym) && span(n) == len(symName(n.Sym)) {
		if target && cd.library {
			// B30 in the whole-library compile: the supertype is compiled, its field a plain D field the class
			// may write as Java does (GZIPOutputStream's usesDefaultDeflater); a final, static or atomic one waits
			if f, _ := decls.Inherited(cd.owner, n.Sym); writableInherited(decls, cd.owner, n.Sym) {
				for _, imp := range f.Imports {
					addImportEntry(cd.owner, imp)
				}
				n.DName = f.DName
				if !n.Implicit {
					tag(n, "B3", "B30")
				}
				return n
			}
		}
		if target {
			return callsRefuse(n, keep("inherited field write", "%s", symName(n.Sym)))
		}
		f, r = decls.Inherited(cd.owner, n.Sym)
		switch {
		case r == nil:
			rules = append(rules, "B30")
			n.DName = f.DName
		case r.Form == "inherited or outer field":
			f, r = decls.Field(cd.owner, n.Sym)
			rules = append(rules, "B34")
		}
		if r != nil {
			return constantOr(decls, n, r, target)
		}
		for _, imp := range f.Imports {
			addImportEntry(cd.owner, imp)
		}
		if !n.Implicit {
			tag(n, rules...)
		}
		if n.DName == "" {
			n.Callee = f.Callee
			if n.Callee == "" {
				n.DName = f.DName
			}
		}
		return n
	}
	f, r = decls.Field(cd.owner, n.Sym)
	if r != nil {
		return constantOr(decls, n, r, target)
	}
	if f.Handle != "" {
		// R29: a VarHandle or Unsafe handle has no declaration; only B47's calls on it lower
		return callsRefuse(n, handleRefuse("handle as a value", "%s (%s)", symName(n.Sym), f.Handle))
	}
	if target {
		switch {
		case f.Runtime && f.Final && own(cd.owner, n.Sym) && cd.member.Facts[ClassInitFact] != "":
			// CL75: the class initializer assigns its class's final statics, as Java's <clinit> does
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
		tag(n, rules...)
	}
	if f.Callee != "" {
		n.Callee = f.Callee
	} else {
		n.DName = f.DName
	}
	return n
}

// ---- calls ----

// unqualified reports whether a static call is written without its type (a sibling's, a static import's, an outer
// type's): its source text starts with the method's name. javac's tree keeps the qualifier only as a span.
func unqualified(n *Node) bool {
	name := symName(n.Sym)
	if len(n.P) != 2 || n.P[0] < 0 {
		return false
	}
	if len(n.Args) == 0 {
		return n.P[1]-n.P[0] == len(name)+2
	}
	a := n.Args[0]
	return len(a.P) == 2 && a.P[0]-n.P[0] == len(name)+1
}

// receiverVariable reports whether a call's receiver is a variable the translator reads as one (B22, B21): a local
// or parameter, a field of this object or a supertype's, a field of another object of the class, or a static of
// the class named without its type; written without parentheses.
func receiverVariable(cd code, r *Node) bool {
	if r.Parens > 0 {
		return false
	}
	switch r.K {
	case "Local":
		return true
	case "GetField":
		return (r.Recv != nil && r.Recv.K == "This" && r.Recv.Depth == 0) || contains(r.Rules, "B26")
	case "GetStatic":
		return own(cd.owner, r.Sym) && span(r) == len(symName(r.Sym))
	}
	return false
}

// call lowers a Call javac resolved (B12): the shape follows its receiver.
func (c *calls) call(n *Node) *Node {
	if len(n.TypeArgs) > 0 {
		return callsRefuse(n, Defer("B7", "R27", "explicit type arguments", "%s", n.Sym))
	}
	if strings.HasPrefix(n.Sym, "M:java.util.Objects.requireNonNull(") && n.Recv == nil && !unqualified(n) &&
		!c.cd.library { // the whole-library compile calls library.json's intrinsic (C11)
		return callsRefuse(n, keep("Objects.requireNonNull as an expression", ""))
	}
	if n.Dispatch == "super" {
		return c.superCall(n)
	}
	if strings.HasPrefix(n.Sym, "M:java.lang.invoke.VarHandle.") {
		// B47 lowers a VarHandle's access only on an R29 handle of the batch (handleCall)
		return callsRefuse(n, handleRefuse("VarHandle call", "%s: its receiver is not an R29 handle of the batch",
			symName(n.Sym)))
	}
	recv := n.Recv
	if c.cd.library && recv != nil && recv.T == sigString && !receiverVariable(c.cd, recv) && stringOperand(recv) {
		return c.stringOperandCall(n)
	}
	switch {
	case recv == nil, recv.K == "This" && recv.Depth == 0:
		return c.ownOrStatic(n)
	case recv.K == "This":
		return c.outerCall(n)
	case recv.K == "DCall" && recv.Sym != "", recv.K == "Access":
		return c.chained(n)
	case receiverVariable(c.cd, recv):
		return c.referenceCall(n, false)
	case recv.K == "GetStatic":
		return c.referenceCall(n, true) // B34: javac reads Type.FIELD.m() as a call on another type's static
	}
	what := recv.K
	if recv.Parens > 0 {
		what = "parenthesized expression"
	}
	return callsRefuse(n, keep("call on "+what, "%s", symName(n.Sym)))
}

// callee asks the facts for a call's D target; an engine binding is lowered here when the receiver's shape admits
// one (the receiver is the class, a type, or a variable).
func (c *calls) callee(n *Node, recvType string) (*CalleeFact, *Node) {
	f, r := c.decls.Callee(c.cd.owner, n.Sym, recvType)
	if r != nil {
		return nil, callsRefuse(n, r)
	}
	if kind, ok := c.formatters[n]; ok && len(n.Args) > 0 {
		// CL100: the formatter picks the runtime function's instance and is not passed
		g := *f
		g.D += "!" + strconv.Quote(kind)
		f = &g
		n.Args = n.Args[:len(n.Args)-1]
	}
	if (f.Varargs || n.Varargs) && !(f.Packed && f.Varargs) {
		return nil, callsRefuse(n, Defer("B3", "R7", "varargs call", "%s (R7's variadic facade)", symName(n.Sym)))
	}
	for _, imp := range f.Imports {
		addImportEntry(c.cd.owner, imp)
	}
	return f, nil
}

// packVarargs is B57 (J2ObjC's VarargsRewriter): a call javac marks as varargs passes its trailing arguments as an
// array of the varargs parameter's erased type, which the arrays pass writes as a D array literal (none: null, R26's
// empty array). Each element must have the component type itself, or a primitive that widens to it, so D's literal
// has the parameter's type; a call that passes the array itself (javac's flag unset) is an ordinary argument.
func (c *calls) packVarargs(n *Node, f *CalleeFact) *Node {
	if !n.Varargs || !f.Packed || len(f.Params) == 0 || len(n.Args) < len(f.Params)-1 {
		return nil
	}
	k := len(f.Params) - 1
	p := f.Params[k]
	if !isArray(p) {
		return callsRefuse(n, keep("varargs call", "%s: the varargs parameter is %s", symName(n.Sym), p))
	}
	comp := p[1:]
	trailing := append([]*Node(nil), n.Args[k:]...)
	for _, a := range trailing {
		if at := unconv(a).T; at != comp && !(isNumeric(at) && isNumeric(comp) && widens(at, comp)) {
			return callsRefuse(a, keep("varargs element", "%s to %s", at, comp))
		}
	}
	pack := &Node{K: "NewArray", Elems: trailing, T: p, Implicit: true, By: CallsName}
	tag(pack, "B57")
	n.Args = append(n.Args[:k:k], pack)
	return nil
}

// ownOrStatic is a call of the class's own method or a supertype's (unqualified or through this: B12, B30), a
// static method of another type (B12; B34 when named without its type), or an engine binding.
func (c *calls) ownOrStatic(n *Node) *Node {
	recv := "" // a static named with its type
	if n.Recv != nil || unqualified(n) {
		recv = "this" // named without a type, or through this: the class's own or a supertype's (B30)
	}
	f, refusal := c.callee(n, recv)
	if refusal != nil {
		return refusal
	}
	if f.Template != "" {
		return c.bound(n, f)
	}
	if !f.Static && c.cd.member.K == "Method" && contains(c.cd.member.Mods, "static") {
		return callsRefuse(n, keep("instance method from a static member", "%s", symName(n.Sym)))
	}
	args, b34, r := c.arguments(n, f)
	if r != nil {
		return r
	}
	rules := []string{"B12"}
	switch {
	case f.Inherited:
		rules = append(rules, "B30")
	case n.Recv == nil && !own(c.cd.owner, n.Sym) && unqualified(n):
		rules = append(rules, "B34") // javac's static import or outer type's static, named without its type
	}
	if b34 {
		rules = append(rules, "B34")
	}
	var out *Node
	if f.Access != "" {
		out = &Node{K: "Access", Sym: n.Sym, Callee: f.Access, Args: args}
	} else {
		d := f.D
		if c.sc != nil && !strings.Contains(d, ".") && own(c.cd.owner, n.Sym) && c.sc.visible(d) {
			// a local of the function's D name hides it (Math#clamp's parameters min and max): the class's own
			// function is named through the class, or through this
			if f.Static {
				d = dNameOrName(c.cd.owner) + "." + d
			} else {
				d = "this." + d
			}
		}
		out = &Node{K: "DCall", Sym: n.Sym, Callee: d, Args: args}
	}
	return lowered(n, out, rules...)
}

// lowered gives a call's replacement the call's type, position and parentheses.
func lowered(n, out *Node, rules ...string) *Node {
	out.T, out.P, out.Implicit = n.T, n.P, n.Implicit
	tag(out, rules...)
	return keepParens(n, out)
}

// referenceCall is a call through a class reference held in a variable (B22; nulls places Java's
// NullPointerException check), a String variable's isEmpty, equals and length (B21, B24), an array's clone (B31),
// or an engine binding keyed by the receiver's type.
func (c *calls) referenceCall(n *Node, typedStatic bool) *Node {
	recv := n.Recv
	name := symName(n.Sym)
	if recv.K == "GetField" && recv.T == sigObject && !contains(recv.Rules, "B26") && isAny(c.cd, c.decls, recv) {
		return callsRefuse(n, keep("call on an R23 Any", "%s", name))
	}
	switch {
	case isArray(recv.T):
		if name == "clone" && len(n.Args) == 0 && !typedStatic {
			// B31: a copy of the elements; a null D slice copies to null where Java throws (R26)
			addAdapted(c.cd, "R26")
			return lowered(n, &Node{K: "Dup", X: recv}, "B12", "B31")
		}
		return callsRefuse(n, keep("array method", "%s", name))
	case recv.T == sigString:
		if !typedStatic {
			if out := c.stringCall(n); out != nil {
				return out
			}
			if c.cd.library {
				// a library.json intrinsic on the String receiver (String#coder, String#getBytes): the runtime's
				// function over the D string, its receiver as $0; a null String is empty (R26)
				if f, r := c.decls.Callee(c.cd.owner, n.Sym, recv.T); r == nil && f != nil && strings.Contains(f.Template, "$0") {
					for _, imp := range f.Imports {
						addImportEntry(c.cd.owner, imp)
					}
					addAdapted(c.cd, "R26")
					return c.bound(n, f)
				}
			}
		}
		return callsRefuse(n, keep("instance call on a reference", "%s of String", name))
	case !classType(recv.T):
		return callsRefuse(n, keep("instance call on a reference", "%s of %s", name, recv.T))
	}
	f, refusal := c.callee(n, recv.T)
	if refusal != nil {
		return refusal
	}
	if f.Template != "" {
		return c.bound(n, f)
	}
	if f.Static {
		return callsRefuse(n, keep("static method through a reference", "%s", name))
	}
	if c.cd.library && symOwner(n.Sym) == "java.lang.Object" && recv.T != sigObject {
		// ADR-038 decision 2: Object's members reach an interface or type-variable receiver through the root
		// class's dynamic cast (a class receiver extends it already)
		conv := toObject(c.cd, c.decls, recv, CallsName)
		if conv.K == "Refused" {
			return conv
		}
		recv = conv
		n.Recv = conv
	}
	args, b34, r := c.arguments(n, f)
	if r != nil {
		return r
	}
	rules := []string{"B12", "B22"}
	if typedStatic || b34 {
		rules = append(rules, "B34")
	}
	var out *Node
	if f.Access != "" {
		out = &Node{K: "Access", Sym: n.Sym, Callee: f.Access, Recv: recv, Args: args}
	} else {
		out = &Node{K: "DCall", Sym: n.Sym, Callee: f.D, Recv: recv, Args: args}
	}
	return lowered(n, out, rules...)
}

// stringCall is B21 (isEmpty, equals of a String) and B24 (length, in UTF-16 units) on a String variable. A D string
// can't be null apart from empty, so Java's NullPointerException for a null receiver is R26's difference.
func (c *calls) stringCall(n *Node) *Node {
	recv := n.Recv
	switch {
	case n.Sym == "M:java.lang.String.length()I":
		addAdapted(c.cd, "R26")
		addImport(c.cd.owner, "javaLength", "flint.java.internal.integers")
		call := &Node{K: "DCall", Callee: "javaLength", Args: []*Node{recv}, T: "I", Implicit: true}
		return lowered(n, &Node{K: "Cast", Kind: "narrow", Type: "I", DType: "int", X: call}, "B12", "B24")
	case n.Sym == "M:java.lang.String.isEmpty()Z":
		addAdapted(c.cd, "R26")
		length := &Node{K: "DMember", X: recv, DName: "length", T: "I", Implicit: true}
		zero := &Node{K: "Lit", T: "I", C: "0", Implicit: true}
		return lowered(n, &Node{K: "Binary", Op: "==", OpType: "I", L: length, R: zero}, "B12", "B21")
	case c.cd.library && n.Sym == "M:java.lang.String.charAt(I)C" && len(n.Args) == 1 && n.Args[0].T == "I":
		// R14: Java's UTF-16 index over D's UTF-8, through the tree's javaCharAt (StringIndexOutOfBoundsException
		// with Java's message; a null String is empty, R26)
		addAdapted(c.cd, "R14")
		addAdapted(c.cd, "R26")
		addImport(c.cd.owner, "javaCharAt", LibraryStringModule)
		return lowered(n, &Node{K: "DCall", Callee: "javaCharAt", Args: []*Node{recv, n.Args[0]}, T: "C"}, "B12", "B24")
	case n.Sym == "M:java.lang.String.equals(Ljava/lang/Object;)Z" && len(n.Args) == 1 && n.Args[0].T == sigString:
		addAdapted(c.cd, "R26")
		return lowered(n, &Node{K: "Binary", Op: "==", OpType: sigString, L: recv, R: n.Args[0]}, "B12", "B21")
	}
	return nil
}

// stringOperand reports a String receiver CL85 calls a String member on as the runtime function's first argument: a
// literal, a concatenation, a call's result, an element or another object's field, in parentheses or not. D
// evaluates a call's arguments left to right, so the receiver is evaluated before the arguments, as in Java; a null
// String is empty (R26).
func stringOperand(r *Node) bool {
	switch r.K {
	case "Lit", "Concat", "Cat", "DCall", "Access", "ArrayGet", "CheckedIndex", "GetField", "Cond", "Local":
		return true
	case "GetStatic":
		return r.Parens > 0
	}
	return false
}

// stringOperandCall is CL85: a String member on a String operand that isn't a variable (`"...".equals(s)`,
// `("...").toCharArray()`, `s.trim().length()`): as on a variable (B21, B24, library.json's intrinsics). A literal's
// toCharArray is its UTF-16 units written as an array, lone surrogates included (R14 would make them U+FFFD).
func (c *calls) stringOperandCall(n *Node) *Node {
	recv := n.Recv
	if n.Sym == "M:java.lang.String.toCharArray()[C" && recv.K == "Lit" {
		if units, ok := StringUnits(recv.C); ok && len(units) > 0 {
			elems := make([]*Node, len(units))
			for i, u := range units {
				elems[i] = &Node{K: "Lit", T: "C", C: strconv.Itoa(int(u)), Implicit: true}
			}
			return lowered(n, &Node{K: "NewArray", T: "[C", Elems: elems, Implicit: true, By: CallsName}, "B12", "R14")
		}
	}
	if out := c.stringCall(n); out != nil {
		return out
	}
	if f, r := c.decls.Callee(c.cd.owner, n.Sym, recv.T); r == nil && f != nil && strings.Contains(f.Template, "$0") {
		for _, imp := range f.Imports {
			addImportEntry(c.cd.owner, imp)
		}
		addAdapted(c.cd, "R26")
		return c.bound(n, f)
	}
	return callsRefuse(n, keep("instance call on a reference", "%s of String", symName(n.Sym)))
}

// chained is B29: a call on a call's result. order moves the receiver call in front of the statement into a
// temporary (it must be the statement's first effect), and nulls checks the temporary.
func (c *calls) chained(n *Node) *Node {
	recv := n.Recv
	if !classType(recv.T) {
		return callsRefuse(n, keep("chained call", "on %s", recv.T))
	}
	f, refusal := c.callee(n, recv.T)
	if refusal != nil {
		return refusal
	}
	if f.Template != "" {
		return callsRefuse(n, keep("engine binding", "%s on a call's result", symName(n.Sym)))
	}
	if f.Static {
		return callsRefuse(n, keep("unknown method", "%s is static", symName(n.Sym)))
	}
	if c.cd.library && symOwner(n.Sym) == "java.lang.Object" && recv.T != sigObject {
		// ADR-038 decision 2, as referenceCall: Object's members reach an interface or type-variable result through
		// the root class's dynamic cast (AbstractMap.ViewCollection#toString's view().toString())
		conv := toObject(c.cd, c.decls, recv, CallsName)
		if conv.K == "Refused" {
			return conv
		}
		recv = conv
		n.Recv = conv
	}
	args, b34, r := c.arguments(n, f)
	if r != nil {
		return r
	}
	rules := []string{"B12", "B29"}
	if b34 {
		rules = append(rules, "B34")
	}
	var out *Node
	if f.Access != "" {
		out = &Node{K: "Access", Sym: n.Sym, Callee: f.Access, Recv: recv, Args: args}
	} else {
		out = &Node{K: "DCall", Sym: n.Sym, Callee: f.D, Recv: recv, Args: args}
	}
	return lowered(n, out, rules...)
}

// superCall is B34: `super.m(args)` calls the superclass method javac resolved without dynamic dispatch, D's
// `super.m(args)`. A default method of an interface (`I.super.m()`), a static method, an R28 forwarder or a binding
// is refused.
func (c *calls) superCall(n *Node) *Node {
	if c.cd.library && n.Sym == "M:java.lang.Throwable.fillInStackTrace()Ljava/lang/Throwable;" && n.Recv != nil &&
		n.Recv.K == "This" {
		// R8: Java's Throwable.fillInStackTrace records the stack and returns this; druntime has no such step
		this := &Node{K: "This", T: typeSig(c.cd.owner), Implicit: true}
		tag(this, "B3")
		return lowered(n, this, "B34")
	}
	if c.cd.library && n.Sym == "M:java.lang.Throwable.getMessage()Ljava/lang/String;" && n.Recv != nil &&
		n.Recv.K == "This" {
		// R8: Java's Throwable.getMessage is the detail message, druntime's msg
		this := &Node{K: "This", T: typeSig(c.cd.owner), Implicit: true}
		return lowered(n, &Node{K: "DMember", X: this, DName: "msg", T: sigString}, "B34")
	}
	if n.Recv == nil || n.Recv.K != "This" || n.Recv.T != c.cd.owner.Super {
		return callsRefuse(n, keep("call on super", "%s", symName(n.Sym)))
	}
	if c.cd.member.K == "Method" && contains(c.cd.member.Mods, "static") {
		return callsRefuse(n, Refuse("this in a static member", ""))
	}
	f, refusal := c.callee(n, n.Recv.T)
	if refusal != nil {
		return refusal
	}
	if c.cd.library && strings.HasPrefix(n.Sym, "M:java.lang.Throwable.") && strings.Contains(f.Template, "$0") &&
		c.decls.Throwable(c.cd.owner) && n.Recv.T != "Ljava/lang/Throwable;" && n.Recv.T != "Ljava/lang/Exception;" {
		// CL62: a compiled throwable's base declares Throwable's members (getCause, initCause...), so
		// super.getCause() is the base's own member, not the receiver intrinsic (UncheckedIOException, C11)
		args, _, r := c.arguments(n, f)
		if r != nil {
			return r
		}
		super := &Node{K: "DSym", Callee: "super", T: n.Recv.T, Implicit: true}
		return lowered(n, &Node{K: "DCall", Sym: n.Sym, Callee: symName(n.Sym), Recv: super, Args: args}, "B12", "B34")
	}
	if f.Static || f.Access != "" || f.Template != "" {
		return callsRefuse(n, keep("call on super", "%s", symName(n.Sym)))
	}
	args, _, r := c.arguments(n, f) // a reference widened is B34's, as the call is
	if r != nil {
		return r
	}
	super := &Node{K: "DSym", Callee: "super", T: n.Recv.T, Implicit: true}
	return lowered(n, &Node{K: "DCall", Sym: n.Sym, Callee: f.D, Recv: super, Args: args}, "B12", "B34")
}

// bound is B12 through an engine binding (docs/spring/phase2/jdk-engines.md): the binding's template takes the
// arguments as $1..$N; the Java receiver is evaluated only when the template names it as $0.
func (c *calls) bound(n *Node, f *CalleeFact) *Node {
	args, _, r := c.arguments(n, f)
	if r != nil {
		return r
	}
	out := &Node{K: "DCall", Sym: n.Sym, Callee: f.D, Text: f.Template, Args: args}
	if strings.Contains(f.Template, "$0") {
		switch recv := n.Recv; {
		case recv == nil || recv.K == "This":
			if c.cd.member.K == "Method" && contains(c.cd.member.Mods, "static") {
				return callsRefuse(n, keep("engine binding", "%s names the receiver ($0) in a static member",
					symName(n.Sym)))
			}
			out.Recv = &Node{K: "DSym", Callee: "this", T: typeSig(c.cd.owner),
				Implicit: true}
		case recv.K == "Local":
			out.Recv = copyNode(recv) // the translator names a local receiver by its D name, as no read
			out.Recv.Rules = nil
		default:
			// CL85: a String receiver of any form is a runtime intrinsic's first argument (a field, a call's result)
			if !(classType(recv.T) || c.cd.library && recv.T == sigString) || isAny(c.cd, c.decls, recv) {
				return callsRefuse(n, keep("engine binding", "%s names the receiver ($0) of a %s",
					symName(n.Sym), recv.T))
			}
			out.Recv = recv
		}
	}
	return lowered(n, out, "B12")
}

// newObject is a `new X(args)` of the constructor javac chose (B12; B11 when thrown).
func (c *calls) newObject(n *Node) *Node {
	switch {
	case n.Decl != nil:
		if r := supertypesD(c.cd, c.decls, n.Decl); r != nil {
			return callsRefuse(n, r)
		}
		return callsRefuse(n, Defer("B6", "R13", "anonymous class", "%s", n.T))
	case n.Outer != nil:
		return callsRefuse(n, Defer("B6", "R13", "inner class creation", "%s", n.T))
	}
	f, refusal := c.callee(n, "")
	if refusal != nil {
		return refusal
	}
	d := f.D
	generic := strings.Contains(n.T, "<")
	if generic {
		// B44 (R27): a generic class's constructor on its template instance, the type javac inferred (a diamond too)
		td, imports, r := c.decls.TypeD(c.cd.owner, c.cd.member, n.T)
		if r != nil {
			return callsRefuse(n, r)
		}
		if i := strings.Index(td, "!"); i < 0 || lastOf(f.D) != td[:i] {
			return callsRefuse(n, Defer("B7", "R27", "generic type", "new %s: %s is not %s's template", n.T, td, f.D))
		}
		for _, imp := range imports {
			addImportEntry(c.cd.owner, imp)
		}
		d = td
	}
	args, b34, r := c.arguments(n, f)
	if r != nil {
		return r
	}
	n.Args, n.DType = args, d
	if generic {
		tag(n, "B44")
	}
	if !c.thrown[n] {
		tag(n, "B12")
	}
	if b34 {
		tag(n, "B34")
	}
	return n
}

// instanceOf is B25's D type: `x instanceof T` on a class reference variable; nulls lowers it to D's dynamic cast.
func (c *calls) instanceOf(n *Node) *Node {
	x := n.X
	self := x.K == "This" && x.Depth == 0 && !(c.cd.member.K == "Method" && contains(c.cd.member.Mods, "static"))
	if !(receiverVariable(c.cd, x) || self) || !classType(x.T) || isAny(c.cd, c.decls, x) {
		return callsRefuse(n, keep("instanceof", "of a %s %s", x.K, x.T))
	}
	if self {
		tag(x, "B3") // `this instanceof C` (SQLException's constructors test their own subclass): cast(C) this
	}
	if !classType(n.Type) {
		return callsRefuse(n, keep("instanceof", "a %s", n.Type))
	}
	if strings.Contains(n.Type, "<") {
		return callsRefuse(n, Defer("B7", "R27", "generic type", "instanceof %s", n.Type))
	}
	d, imports, r := c.decls.TypeD(c.cd.owner, c.cd.member, n.Type)
	if r != nil {
		return callsRefuse(n, r)
	}
	for _, imp := range imports {
		addImportEntry(c.cd.owner, imp)
	}
	n.DType = d
	if n.Var != nil {
		n.Var.DType = d
	}
	tag(n, "B25")
	return n
}

// ---- the invocation context (JLS 5.3, I2) ----

// arguments checks each argument against the D parameter it passes to, as the D callee takes it: identity,
// primitive widening, null to a class reference (R26: never to a String), an array to its supertypes; a class
// reference widened to a supertype (no conversion javac wrote) is B34's (javac's choice where the source can't tell).
func (c *calls) arguments(n *Node, f *CalleeFact) ([]*Node, bool, *Node) {
	if r := c.packVarargs(n, f); r != nil {
		return nil, false, r
	}
	if len(f.Params) != len(n.Args) {
		return nil, false, callsRefuse(n, keep("unresolved call", "%s with %d arguments for %d parameters",
			symName(n.Sym), len(n.Args), len(f.Params)))
	}
	b34 := false
	unknown := false
	var arrays []string // the AnyArray arguments' types, in order: an intrinsic's source and destination
	for _, p := range f.Params {
		unknown = unknown || p == "?"
	}
	for i, a := range n.Args {
		p := f.Params[i]
		at := unconv(a).T
		switch {
		case p == AnyArray:
			// an intrinsic's array parameter (library.json, System.arraycopy's): D's template takes typed arrays
			if !isArray(at) {
				return nil, false, callsRefuse(a, keep("conversion", "%s to an array parameter", at))
			}
			arrays = append(arrays, at)
		case strings.ReplaceAll(at, "$", "/") == strings.ReplaceAll(p, "$", "/"): // a nested class by either name
		case p == "?":
			if isPrim(at) || isAny(c.cd, c.decls, unconv(a)) {
				return nil, false, callsRefuse(a, keep("conversion", "%s to an unresolved parameter", at))
			}
		case at == sigNull && libMode(c.decls) && p == sigObject:
			// the whole-library compile (G9, V11): R23's Any is a struct, which null doesn't convert to
			return nil, false, callsRefuse(a, keep("conversion", "null to R23's Any in argument"))
		case libMode(c.decls) && i < len(f.Wildcard) && f.Wildcard[i] && strings.Contains(at, "<") &&
			!rootInstance(at):
			// CL91 (G9, V11): `Iterator<?>` is D's Iterator!Object_, and an Iterator!E converts to it only when E is
			// the root class (AbstractCollection#toArray's finishToArray(r, it))
			return nil, false, callsRefuse(a, keep("conversion", "%s to the wildcard instance %s in argument", at, p))
		case libMode(c.decls) && at == sigString && p != sigString && p != "?" && classType(p):
			// the whole-library compile (G9, V11): R14's string is no class, so it is no CharSequence, Comparable or Any
			return nil, false, callsRefuse(a, keep("conversion", "R14's string to %s in argument", p))
		case at == sigNull:
			if p == sigString {
				return nil, false, callsRefuse(a, keep("null String", "R26: a null String argument"))
			}
			if isPrim(p) {
				return nil, false, callsRefuse(a, keep("conversion", "null to %s", p))
			}
		case isNumeric(at) && isNumeric(p) && widens(at, p):
		case libMode(c.decls) && isArray(at) && anyArrayTarget(at, p):
			// the whole-library compile (G9, V11): no array of class references converts to an Object[] (D's arrays
			// aren't covariant), nor an array to R23's Any
			return nil, false, callsRefuse(a, keep("conversion", "%s to %s in argument", at, p))
		case isArray(at) && arrayWidens(at, p) && !(c.cd.library && p == sigObject):
		case c.cd.library && p == sigObject:
			// ADR-038 decision 2: an Object parameter takes the root class (an interface or type variable cast)
			if conv := toObject(c.cd, c.decls, a, CallsName); conv.K == "Refused" {
				return nil, false, conv
			} else if conv != a {
				n.Args[i] = conv
			}
		case c.cd.library && strings.HasPrefix(p, "T") && objectInstance(n, p):
			// ADR-038 decision 2: the receiver binds the class's type variable to Object (Comparable<Object>'s
			// compareTo(T)), so its D parameter is Object_ and an interface or type variable argument casts to it
			if conv := toObject(c.cd, c.decls, a, CallsName); conv.K == "Refused" {
				return nil, false, conv
			} else if conv != a {
				n.Args[i] = conv
			}
		case c.cd.library && strings.HasPrefix(p, "T"):
			// a template's own parameter: the instance's D type checks the argument (G9's instantiated-type rules)
			if up := inferredUpcast(c, n, p, a); up != nil {
				n.Args[i] = up
			}
		case classType(at) && classType(p) && !isAny(c.cd, c.decls, unconv(a)) && !unknown &&
			(boxes[at] == "" || c.cd.library):
			b34 = true // the argument passes as the subtype it is; D converts a derived class reference implicitly
		default:
			return nil, false, callsRefuse(a, keep("conversion", "%s to %s in argument", at, p))
		}
	}
	if len(arrays) == 2 && arrays[0] != arrays[1] {
		// D converts a source element to the destination's only when they are one type or the destination is the
		// root class and the source a class (no interface, String, array or primitive)
		src, dst := arrays[0][1:], arrays[1][1:]
		cast, _, _, r := objectConversionOf(c.decls, c.cd.owner, src)
		if !(dst == sigObject && classType(src) && src != sigString && r == nil && !cast) {
			return nil, false, callsRefuse(n, keep("conversion", "%s elements to %s in %s", src, dst, symName(n.Sym)))
		}
	}
	return n.Args, b34, nil
}

// rootInstance reports a parameterized type whose every type argument is a wildcard or Object, the instance a
// wildcard parameter's D type is (CL91).
func rootInstance(sig string) bool {
	open := strings.Index(sig, "<")
	if open < 0 {
		return true
	}
	depth, start := 0, open+1
	for i := open; i < len(sig); i++ {
		switch sig[i] {
		case '<':
			depth++
		case '>':
			depth--
			if depth == 0 {
				return rootArg(sig[start:i])
			}
		case ';':
			if depth == 1 {
				if !rootArg(sig[start : i+1]) {
					return false
				}
				start = i + 1
			}
		}
	}
	return false
}

func rootArg(a string) bool {
	a = strings.TrimPrefix(a, "!")
	return a == "" || a == "*" || a == sigObject || strings.HasPrefix(a, "+") && strings.TrimPrefix(a, "+") == sigObject
}

// WildcardSig reports a Java type with an unbounded wildcard argument (`Ljava/util/Iterator<*>;`), which the
// whole-library compile spells as the root class's instance; a bounded one (`? extends E`, `? super E`) is spelled
// with its bound, which an instance of the bound's type passes as it is.
func WildcardSig(sig string) bool {
	return strings.Contains(sig, "<*") || strings.Contains(sig, ";*")
}

// AnyArray is an intrinsic's parameter that takes any array (library.json).
const AnyArray = "[*"

// objectConversionOf asks the facts how a type converts to Object (the whole-library compile's); outside it, a
// refusal.
func objectConversionOf(decls Decls, owner *Node, sig string) (bool, string, []string, *Refusal) {
	if c, ok := decls.(objectConversion); ok {
		return c.ObjectConversion(owner, sig)
	}
	return false, "", nil, Refuse("conversion to Object", "%s", sig)
}

// widens is JLS 5.1.2's primitive widening.
func widens(from, to string) bool {
	order := map[string]int{"B": 1, "S": 2, "I": 3, "J": 4, "F": 5, "D": 6}
	switch {
	case from == to:
		return true
	case from == "C":
		return to == "I" || to == "J" || to == "F" || to == "D"
	case to == "C" || from == "Z" || to == "Z":
		return false
	case from == "S" && to == "B":
		return false
	}
	return order[from] < order[to]
}

// arraySupertype reports whether every array type widens to a reference type (JLS 4.10.3, 5.1.5;
// api/compiler/java-object.json's arraySupertypes).
func arraySupertype(sig string) bool {
	return strings.HasPrefix(sig, "L") && strings.HasSuffix(sig, ";") &&
		tables.ArraySupertype(strings.ReplaceAll(sig[1:len(sig)-1], "/", "."))
}

// arrayWidens is JLS 5.1.5's widening reference conversion from an array type: to Object, Cloneable and
// Serializable, and from SC[] to TC[] when SC widens to TC as a reference type (a primitive element only to itself).
func arrayWidens(a, p string) bool {
	switch {
	case arraySupertype(p):
		return true
	case !isArray(p):
		return false
	}
	ae, pe := a[1:], p[1:]
	if isPrim(ae) || isPrim(pe) {
		return ae == pe
	}
	return ae == pe || (isArray(ae) && arrayWidens(ae, pe)) || pe == sigObject
}

// anyArrayTarget reports whether an array argument meets R23's Any: an Object (or an array supertype that R23 spells
// as Any) parameter, or an Object[] parameter for an array of references.
func anyArrayTarget(a, p string) bool {
	if p == sigObject {
		return true
	}
	if !isArray(p) {
		return false
	}
	ae, pe := a[1:], p[1:]
	if isPrim(ae) || isPrim(pe) {
		return false
	}
	if pe == sigObject {
		return ae != sigObject
	}
	return isArray(ae) && isArray(pe) && anyArrayTarget(ae, pe)
}

// ---- statements: B18's forms and B23 ----

// requireNonNull reports whether an expression is `Objects.requireNonNull(x)` or `(x, message)` of a local or
// parameter, written with its type: B18's statement form.
func requireNonNull(n *Node) bool {
	if n == nil || n.K != "Call" || n.Recv != nil || !strings.HasPrefix(n.Sym, "M:java.util.Objects.requireNonNull(") ||
		unqualified(n) || len(n.Args) < 1 || len(n.Args) > 2 {
		return false
	}
	return n.Args[0].K == "Local" && n.Args[0].Parens == 0
}

// statements lowers B18's and B23's statements in a block, in place.
func (c *calls) statements(b *Node) {
	switch b.K {
	case "Block":
		var out []*Node
		for _, s := range b.Stmts {
			out = append(out, c.statement(s)...)
		}
		b.Stmts = out
	default:
		for _, ch := range b.Children() {
			if spec := Spec(ch.Node.K); spec != nil && spec.Category == Stmt {
				b.setChild(ch, c.nested(ch.Node))
			}
		}
	}
}

// nested is an if's, loop's or else's body: one statement, or a block when it became several.
func (c *calls) nested(s *Node) *Node {
	if s.K == "Block" {
		c.statements(s)
		return s
	}
	list := c.statement(s)
	if len(list) == 1 {
		return list[0]
	}
	return &Node{K: "Block", Stmts: list, Implicit: true, By: CallsName}
}

func (c *calls) statement(s *Node) []*Node {
	switch s.K {
	case "ExprStmt":
		if c.statementForm[s.X] {
			return c.requireNonNullStmt(s, s.X, nil)
		}
		if s.X.K == "Assign" && c.statementForm[s.X.Rhs] {
			return c.requireNonNullStmt(s, s.X.Rhs, s.X)
		}
	case "If":
		if c.nullGuard(s) {
			return []*Node{gone(s)}
		}
	case "CtorCall":
		return []*Node{c.delegation(s)}
	case "Block":
		c.statements(s)
		return []*Node{s}
	}
	c.statements(s)
	return []*Node{s}
}

// requireNonNullStmt is B18's statement form: `Objects.requireNonNull(x[, "message"])`, alone or assigned. A class
// reference is checked and NullPointerException thrown as Java does (R8); a D string or array cannot be null apart
// from empty, so the check goes and the row cites R26.
func (c *calls) requireNonNullStmt(s, call, assign *Node) []*Node {
	x := call.Args[0]
	var message []*Node
	if len(call.Args) == 2 {
		m := call.Args[1]
		if m.K != "Lit" || m.T != sigString || contains(m.Rules, "B19") {
			return []*Node{refused(s, keep("requireNonNull message", "not a string literal"), CallsName)}
		}
		message = []*Node{m}
	}
	var out []*Node
	switch {
	case x.T == sigString || isArray(x.T):
		addAdapted(c.cd, "R26")
		if assign == nil {
			return []*Node{gone(s)}
		}
	case classType(x.T):
		sym := "M:java.lang.NullPointerException.<init>()V"
		if len(message) == 1 {
			sym = "M:java.lang.NullPointerException.<init>(Ljava/lang/String;)V"
		}
		f, r := c.decls.Callee(c.cd.owner, sym, "")
		if r != nil {
			return []*Node{refused(s, r, CallsName)}
		}
		for _, imp := range f.Imports {
			addImportEntry(c.cd.owner, imp)
		}
		null := &Node{K: "Lit", T: sigNull, Implicit: true}
		// R8's NullPointerException family is pure: what the translator writes, `throw new NullPointerException(...)`
		npe := &Node{K: "DNew", Callee: f.D, Args: message, T: "Ljava/lang/NullPointerException;", Implicit: true}
		throw := &Node{K: "Throw", X: npe, Implicit: true, By: CallsName}
		check := &Node{K: "If", Cond: &Node{K: "Is", L: copyNode(x), R: null, T: "Z", Implicit: true}, Then: throw,
			P: s.P, Implicit: s.Implicit, By: CallsName}
		tag(check, "B18")
		out = append(out, check)
	default:
		return []*Node{refused(s, keep("null check", "of %s", x.T), CallsName)}
	}
	if assign != nil {
		assign.Rhs = keepParens(call, x)
		tag(assign, "B18")
		out = append(out, s)
	}
	return out
}

// gone is what stands for a statement B18 drops: nothing, carrying the rule.
func gone(s *Node) *Node {
	e := &Node{K: "Empty", P: s.P, Implicit: s.Implicit, By: CallsName}
	tag(e, "B18")
	return e
}

// nullGuard is B18's if form: `if (x == null) throw new NullPointerException("...");` of a String or array local
// or parameter, which R26 drops (a null D slice is empty).
func (c *calls) nullGuard(s *Node) bool {
	cond := s.Cond
	if s.Else != nil || cond.K != "SliceIsNull" || cond.Neg || cond.X.K != "Local" || cond.X.Parens > 0 ||
		len(cond.P) != 2 || len(cond.X.P) != 2 || cond.X.P[0] != cond.P[0] {
		return false // `x == null`, x first
	}
	body := s.Then
	if body.K == "Block" && len(body.Stmts) == 1 {
		body = body.Stmts[0]
	}
	if body.K != "Throw" || body.X == nil || body.X.K != "New" ||
		!strings.HasPrefix(body.X.Sym, "M:java.lang.NullPointerException.<init>(") {
		return false
	}
	for _, a := range body.X.Args {
		if a.K != "Lit" || a.T != sigString || contains(a.Rules, "B19") {
			return false
		}
	}
	addAdapted(c.cd, "R26")
	return true
}

// delegation is B23: a constructor's this(...) or super(...) of the constructor javac chose. A Throwable's base
// takes R8's file and line among Java's arguments, javac's implicit super() included (`super(file, line)`); any
// other implicit super() is control's.
func (c *calls) delegation(s *Node) *Node {
	if s.Implicit && !(s.Kind == "super" && len(s.Args) == 0 && c.decls.Throwable(c.cd.owner)) {
		return s // javac's implicit super(): D's implicit one (control drops it)
	}
	// a Throwable's implicit super() is its base's R8 constructor: super(file, line)
	if refusedChild(s) {
		return s
	}
	if c.cd.member.K != "Method" || c.cd.member.Role != "ctor" || s.Outer != nil {
		return refused(s, keep("explicit constructor invocation", "%s", s.Kind), CallsName)
	}
	f, r := c.decls.Delegation(c.cd.owner, s.Sym, s.Kind == "this", len(s.Args))
	if r != nil {
		return refused(s, r, CallsName)
	}
	if f.Varargs {
		return refused(s, Defer("B3", "R7", "varargs call", "%s (R7's variadic facade)", s.Kind), CallsName)
	}
	for _, imp := range f.Imports {
		addImportEntry(c.cd.owner, imp)
	}
	probe := &Node{K: "Call", Sym: s.Sym, Args: s.Args}
	args, b34, refusal := c.arguments(probe, f)
	if refusal != nil {
		return refusal
	}
	if b34 {
		tag(s, "B34")
	}
	if len(f.Complete) > 0 {
		var out []*Node
		for _, item := range f.Complete {
			if i, err := strconv.Atoi(strings.TrimPrefix(item, "$")); err == nil && strings.HasPrefix(item, "$") &&
				i >= 1 && i <= len(args) {
				out = append(out, args[i-1])
				continue
			}
			if fn, arg, ok := strings.Cut(strings.TrimSuffix(item, ")"), "($"); ok && strings.HasSuffix(item, ")") {
				// a helper of one argument (R8's cause message: `causeMessage($1)`), imported by the fact
				if i, err := strconv.Atoi(arg); err == nil && i >= 1 && i <= len(args) {
					out = append(out, &Node{K: "DCall", Callee: fn, Args: []*Node{args[i-1]}, T: sigString,
						Implicit: true, By: CallsName})
					continue
				}
			}
			t := map[string]string{"file": sigString, "line": "I"}[item]
			if t == "" {
				t = sigNull
			}
			out = append(out, &Node{K: "DSym", Callee: item, T: t, Implicit: true})
		}
		args = out
	}
	s.Args = args
	s.By = CallsName
	tag(s, "B23")
	return s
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

// ---- B48: the enclosing instance of an inner class (R13, J2ObjC's OuterReferenceResolver) ----

// outerType is the type an enclosing instance `Outer.this` names, one step out of an inner member class: R13 makes
// an inner class a D nested class, whose `this.outer` is Java's enclosing instance, so the outer path J2ObjC builds
// as `this$0` is D's own. Deeper paths (`this$1.this$0`) and the outer instance of a local or anonymous class (whose
// D form is a static class with an explicit outer field, B49) are refused for now.
func outerType(cd code, n *Node) (*Node, *Refusal) {
	if n.Depth == 1 && (cd.owner.Nesting == "local" || cd.owner.Nesting == "anonymous") {
		// B49: a local or anonymous class B49 lowers holds its enclosing instance in outer_
		localOutersMu.Lock()
		outer := localOuters[cd.owner]
		localOutersMu.Unlock()
		if outer != nil && cd.owner.By == DesugarName {
			return outer, nil
		}
	}
	if n.Depth != 1 || cd.owner.Nesting != "inner" {
		return nil, Defer("B6", "R13", "outer instance", "this of an enclosing class %d out of a %s class (R13)",
			n.Depth, cd.owner.Nesting)
	}
	bin := strings.TrimPrefix(cd.owner.Sym, "T:")
	i := strings.LastIndex(bin, "$")
	if i < 0 {
		return nil, Defer("B6", "R13", "outer instance", "%s has no enclosing class", bin)
	}
	outer := &Node{K: "Type", Sym: "T:" + bin[:i], JavaKind: "class"}
	if base := strings.SplitN(n.T, "<", 2)[0]; strings.TrimSuffix(base, ";") != strings.TrimSuffix(typeSig(outer), ";") {
		return nil, Defer("B6", "R13", "outer instance", "%s is not %s's enclosing class", n.T, bin)
	}
	return outer, nil
}

// outerField is B48's field of the enclosing instance, read or written through D's `this.outer.f`, with the facts
// of the enclosing class's own field (an enclosing class's inherited field waits for B30 through it).
func outerField(cd code, decls Decls, n *Node, target bool) *Node {
	outer, r := outerType(cd, n.Recv)
	if r != nil {
		return callsRefuse(n, r)
	}
	if cd.member.K == "Method" && contains(cd.member.Mods, "static") {
		return callsRefuse(n, Refuse("this in a static member", ""))
	}
	if !own(outer, n.Sym) {
		return callsRefuse(n, Defer("B6", "R13", "inherited or outer field", "%s of a supertype of the enclosing class",
			symName(n.Sym)))
	}
	f, why := decls.Field(outer, n.Sym)
	if why != nil {
		return callsRefuse(n, why)
	}
	switch {
	case f.Static:
		return callsRefuse(n, Refuse("this.static", "%s", symName(n.Sym)))
	case target && f.Final:
		return callsRefuse(n, Refuse("final field write", "%s", f.DName))
	case f.Callee != "" || f.DName == "":
		return callsRefuse(n, Defer("B6", "R13", "inherited or outer field", "%s has no D field", symName(n.Sym)))
	}
	for _, imp := range f.Imports {
		addImportEntry(cd.owner, imp)
	}
	n.DName = f.DName
	n.Recv.Rules = without(n.Recv.Rules, "B3")
	if !target {
		tag(n, "B3")
	}
	tag(n, "B48")
	return n
}

// outerCall is B48's call of an enclosing instance's method: `this.outer.m(args)`, with the enclosing class's facts.
func (c *calls) outerCall(n *Node) *Node {
	outer, r := outerType(c.cd, n.Recv)
	if r != nil {
		return callsRefuse(n, r)
	}
	if c.cd.member.K == "Method" && contains(c.cd.member.Mods, "static") {
		return callsRefuse(n, Refuse("this in a static member", ""))
	}
	f, why := c.decls.Callee(outer, n.Sym, "this")
	if why != nil {
		return callsRefuse(n, why)
	}
	if f.Varargs || n.Varargs {
		return callsRefuse(n, Defer("B3", "R7", "varargs call", "%s (R7's variadic facade)", symName(n.Sym)))
	}
	if f.Template != "" || f.Static {
		return callsRefuse(n, Defer("B6", "R13", "outer instance", "%s of the enclosing class is a binding or static",
			symName(n.Sym)))
	}
	for _, imp := range f.Imports {
		addImportEntry(c.cd.owner, imp)
	}
	args, b34, refusal := c.arguments(n, f)
	if refusal != nil {
		return refusal
	}
	recv := n.Recv
	recv.Rules = without(recv.Rules, "B3")
	recv.Implicit = false // D names the enclosing instance: this.outer.m()
	rules := []string{"B12", "B48"}
	if f.Inherited {
		rules = append(rules, "B30") // a supertype's member of the enclosing class, through its D member name
	}
	if b34 {
		rules = append(rules, "B34")
	}
	if f.Access != "" {
		// R28: the enclosing class's member through its same-package forwarder, the enclosing instance first
		return lowered(n, &Node{K: "Access", Sym: n.Sym, Callee: f.Access, Recv: recv, Args: args}, rules...)
	}
	return lowered(n, &Node{K: "DCall", Sym: n.Sym, Callee: lastOf(f.D), Recv: recv, Args: args}, rules...)
}

// objectInstance reports whether a call's parameter p, a type variable, is Object for this call: the method is
// declared by the receiver's own generic type, every type argument of the receiver is Object, and p is no type
// variable of the method's own (javac inferred none of that name, and the call passes no explicit type arguments).
func objectInstance(n *Node, p string) bool {
	if n.Recv == nil || len(n.TypeArgs) > 0 || !strings.HasSuffix(p, ";") {
		return false
	}
	name := p[1 : len(p)-1]
	for _, inf := range n.Inferred {
		if strings.HasPrefix(inf, name+"=") {
			return false
		}
	}
	t := unconv(n.Recv).T
	open := strings.Index(t, "<")
	if !strings.HasPrefix(t, "L") || open < 0 || !strings.HasSuffix(t, ">;") ||
		strings.ReplaceAll(t[1:open], "/", ".") != symOwner(n.Sym) {
		return false
	}
	args := t[open+1 : len(t)-2]
	if args == "" {
		return false
	}
	for args != "" {
		if !strings.HasPrefix(args, sigObject) {
			return false
		}
		args = args[len(sigObject):]
	}
	return true
}

// constantOr is M1 for the whole-library compile: a static the compiled tree can't declare (a JDK internal, a
// language type's member) is its value when javac recorded one (a compile-time constant, JLS 13.1: DoubleConsts'
// MAG_BIT_MASK, String.LATIN1) or library.json gives one (String.COMPACT_STRINGS, set by String's static block);
// anything else keeps its refusal.
func constantOr(decls Decls, n *Node, r *Refusal, target bool) *Node {
	if target || !libMode(decls) {
		return callsRefuse(n, r)
	}
	value := n.C
	if value == "" {
		if c := tables.LibraryConstant(n.Sym); c != nil {
			value = c.Value
		}
	}
	if value == "" || !isPrim(n.T) && n.T != sigString {
		return callsRefuse(n, r)
	}
	lit := &Node{K: "Lit", T: n.T, C: value, P: n.P, Implicit: n.Implicit, Parens: n.Parens}
	tag(lit, "B2")
	return lit
}

// inferredUpcast is CL98: an argument to a member template's own type variable whose type is a subclass of javac's
// inferred argument for it (Collections.<Map.Entry<K,V>>singleton(new SimpleImmutableEntry<>(k, v))) is cast up to
// the inferred type, so D's deduction instantiates what javac did and the result's instance is the expected one;
// nil when the types agree or the inferred type has no D spelling.
func inferredUpcast(c *calls, n *Node, p string, a *Node) *Node {
	if !strings.HasSuffix(p, ";") || strings.ContainsAny(p, "<[") {
		return nil
	}
	name, inferred := p[1:len(p)-1], ""
	for _, inf := range n.Inferred {
		if strings.HasPrefix(inf, name+"=") {
			inferred = inf[len(name)+1:]
		}
	}
	at := unconv(a).T
	if inferred == "" || inferred == at || !classType(inferred) || !classType(at) || inferred == sigObject ||
		strings.ContainsAny(inferred, "!*+-") {
		return nil
	}
	dtype, imports, r := c.decls.TypeD(c.cd.owner, c.cd.member, inferred)
	if r != nil {
		return nil
	}
	for _, imp := range imports {
		addImportEntry(c.cd.owner, imp)
	}
	out := &Node{K: "DynCast", Type: inferred, DType: dtype, X: a, T: inferred, P: a.P, Implicit: true, By: CallsName}
	tag(out, "B34")
	return out
}

// formatterScan finds CL100's calls: an intrinsic with formatters (Preconditions.checkFromIndexSize(off, len, n,
// Preconditions.AIOOBE_FORMATTER)) whose last argument is one of its formatter fields, or null.
func (c *calls) formatterScan(cd code) {
	c.formatters, c.formatterArgs = map[*Node]string{}, map[*Node]bool{}
	for _, root := range codeRoots(cd.member) {
		Walk(*root, "", func(_ string, n *Node) bool {
			if n.K != "Call" || len(n.Args) == 0 || !strings.HasPrefix(n.Sym, "M:") {
				return n.K != "Refused"
			}
			in := tables.Intrinsic(SpellMethodSym(n.Sym))
			if in == nil || len(in.Formatters) == 0 {
				return true
			}
			last := unconv(n.Args[len(n.Args)-1])
			key := ""
			switch {
			case last.K == "GetStatic":
				key = symOwner(last.Sym) + "." + symName(last.Sym)
			case last.K == "Lit" && last.T == sigNull:
				key = "null"
			}
			if kind, ok := in.Formatters[key]; ok {
				c.formatters[n] = kind
				if last.K == "GetStatic" {
					c.formatterArgs[last] = true
				}
			}
			return true
		})
	}
}
