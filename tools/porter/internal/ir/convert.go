// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"sort"
	"strings"
)

// ConvertName is the convert pass's name.
const ConvertName = "convert"

// ConvertPass is L8 (compiler-ir.md 2.1): javac's conversions and casts in D. Widening stays implicit, as D widens
// too; a constant narrowed in an assignment is D's cast; boxing and unboxing are B35's Nullable (R5); primitive
// casts are B14 (floating to integral through flint.java.internal.primitives); an upcast javac proves is B34's
// unchanged operand. String conversion stays for operators (B19's Cat).
var ConvertPass = &Pass{Name: ConvertName, Version: 1, Stage: StageJL, Needs: []string{"fir", "world"},
	Gives: []string{"convert"}, After: []string{WorldName, DesugarName}, Run: func(s *State) error {
		decls := s.decls()
		eachCode(s.Corpus, func(cd code) { convertCode(cd, decls) })
		return nil
	}}

func convertCode(cd code, decls Decls) {
	cd.library = libMode(decls)
	if cd.library {
		erasedFields(cd, decls, ConvertName)
	}
	contexts(cd, decls, ConvertName)
	lowerExprs(cd, ConvertName, func(cd code, n *Node) *Node { return convert(cd, decls, n) })
}

func convert(cd code, decls Decls, n *Node) *Node {
	switch n.K {
	case "Conv":
		return conv(cd, n)
	case "Cast":
		if cd.library && n.Kind == "downcast" {
			return downcast(cd, decls, n)
		}
		return cast(cd, n)
	}
	return n
}

// LibraryCast is the whole-library compile's checked downcast, in its runtime casts module (LibraryCastModule).
const (
	LibraryCast       = "javaCast"
	LibraryCastModule = "flint.java.internal.casts"
)

// downcast is B25 in the whole-library compile: Java's `(C) x` to a class or interface type is the runtime's
// javaCast!(C)(x, "C's Java name"), D's dynamic cast that throws the compiled ClassCastException with HotSpot's
// message where D's yields null (null itself passes, as in Java). A cast to a type variable (unchecked), from a
// String, an array, a primitive or a type variable's value, waits.
func downcast(cd code, decls Decls, n *Node) *Node {
	x := n.X
	src := unconv(x).T
	if !classType(n.Type) || strings.HasPrefix(n.Type, "T") || n.Type == sigString || !classType(src) ||
		src == sigString || strings.HasPrefix(src, "T") || isAny(cd, decls, unconv(x)) {
		return refused(n, Defer("B5", "B25", "reference cast", "%s (%s)", n.Kind, n.Type), ConvertName)
	}
	dtype, imports, r := decls.TypeD(cd.owner, cd.member, n.Type)
	if r != nil {
		return refused(n, r, ConvertName)
	}
	for _, imp := range imports {
		addImportEntry(cd.owner, imp)
	}
	addImport(cd.owner, LibraryCast, LibraryCastModule)
	name := n.Type[1:]
	if i := strings.IndexAny(name, "<;"); i >= 0 {
		name = name[:i]
	}
	lit := &Node{K: "Lit", T: sigString, C: StringConst(strings.ReplaceAll(name, "/", ".")), Implicit: true}
	out := &Node{K: "DCall", Callee: LibraryCast + "!(" + dtype + ")", Args: []*Node{x, lit}, T: n.Type, P: n.P,
		Implicit: n.Implicit, By: ConvertName}
	out.Rules = append(out.Rules, n.Rules...)
	tag(out, "B25")
	return keepParens(n, out)
}

// keepParens moves a dropped node's Java parentheses onto what replaces it.
func keepParens(from, to *Node) *Node {
	to.Parens += from.Parens
	return to
}

func conv(cd code, n *Node) *Node {
	if cd.library {
		switch n.Kind {
		case "box":
			return boxCall(n, n.X, n.T)
		case "unbox":
			return unboxCall(n, n.X, n.T)
		}
	}
	switch n.Kind {
	case "widen", "unchecked", "string":
		return n // D widens implicitly; an unchecked conversion has no run-time form; string conversion is B19's
	case "narrow":
		// JLS 5.2: an int constant assigned to a byte, short or char variable; D wants the cast
		if !isPrim(n.T) {
			return refused(n, Refuse("conversion", "narrowing to %s", n.T), ConvertName)
		}
		n.DType = primD(n.T)
		return n
	case "box":
		return box(cd, n, n.X, n.T)
	case "unbox":
		return unbox(cd, n, n.X, n.T)
	}
	return refused(n, Refuse("conversion", "%s", n.Kind), ConvertName)
}

// box is B35: a primitive boxed to java.lang.Integer and the like is R5's Nullable!int holding it.
func box(cd code, at, x *Node, to string) *Node {
	prim, ok := boxes[to]
	if !ok {
		return refused(at, Refuse("boxing", "to %s (no R5 Nullable for it)", to), ConvertName)
	}
	if x.T != prim {
		return refused(at, Refuse("boxing", "of %s to %s", x.T, to), ConvertName)
	}
	addImport(cd.owner, "Nullable", "std.typecons")
	out := &Node{K: "DCall", Callee: "Nullable!" + primD(prim), Args: []*Node{x}, T: to, P: at.P, Implicit: at.Implicit}
	tag(out, "B35")
	return keepParens(at, out)
}

// unbox is B35: unboxing a Nullable throws NullPointerException for null, as Java does (R8), through the shared
// cold helper; the operand is read twice, so it must be a variable (an expression with an effect waits for B5's
// order pass, which gives it a temporary).
func unbox(cd code, at, x *Node, to string) *Node {
	prim, ok := boxes[x.T]
	if !ok || prim != to {
		return refused(at, Refuse("unboxing", "of %s to %s (no R5 Nullable for it)", x.T, to), ConvertName)
	}
	if !variable(x) {
		return refused(at, Defer("B5", "B35", "unboxing", "of a %s, which order must evaluate once", x.K), ConvertName)
	}
	addImport(cd.owner, "throwNullPointerException", helperModule("throwNullPointerException"))
	test := &Node{K: "DCall", Recv: x, Callee: "isNull", T: "Z", Implicit: true}
	throw := &Node{K: "DCall", Callee: "throwNullPointerException", T: to, Implicit: true}
	get := &Node{K: "DCall", Recv: copyNode(x), Callee: "get", T: to, Implicit: true}
	out := &Node{K: "Cond", Cond: test, Then: throw, Else: get, T: to, P: at.P, Implicit: at.Implicit}
	tag(out, "B35")
	return keepParens(at, out)
}

// variable reports whether an expression is a variable read with no effect: a local, a field of this object or a
// static field.
func variable(n *Node) bool {
	switch n.K {
	case "Local", "GetStatic":
		return true
	case "GetField":
		return n.Recv != nil && n.Recv.K == "This"
	}
	return false
}

// CopyNode is a deep copy of a subtree.
func CopyNode(n *Node) *Node { return copyNode(n) }

func copyNode(n *Node) *Node {
	if n == nil {
		return nil
	}
	c := *n
	if c.origin == nil {
		c.origin = n // the copy holds the original's value: its analysis facts' J origin is the original's (I12)
	}
	c.Rules = append([]string(nil), n.Rules...)
	c.P = append([]int(nil), n.P...)
	c.Imports = append([]string(nil), n.Imports...)
	c.Attrs = append([]string(nil), n.Attrs...)
	c.Conv = append([]string(nil), n.Conv...)
	// the lists of nodes are the copy's own, so lowering the copy never writes into the original
	for _, list := range []*[]*Node{&c.Args, &c.Dims, &c.Elems, &c.Stmts, &c.Inits, &c.Update, &c.Cases, &c.Labels,
		&c.Catches, &c.Resources, &c.Params, &c.Members, &c.TypeParams, &c.Annotations} {
		if *list != nil {
			*list = append([]*Node(nil), *list...)
		}
	}
	(&c).mapChildren(func(ch *Node) *Node { return copyNode(ch) })
	return &c
}

// implicitCopy is a deep copy the lowering makes up (the variable a compound assignment reads back): no source
// position, and not a read the source wrote (no B3).
func implicitCopy(n *Node) *Node {
	c := copyNode(n)
	c.Implicit, c.P = true, nil
	return c
}

// cast is B14 (primitive casts), B34 (an upcast javac proves) and B35 (a boxing or unboxing cast).
func cast(cd code, n *Node) *Node {
	x := n.X
	if cd.library {
		switch n.Kind {
		case "box":
			return boxCall(n, x, n.Type)
		case "unbox":
			return unboxCall(n, x, n.Type)
		}
	}
	switch n.Kind {
	case "box":
		return box(cd, n, x, n.Type)
	case "unbox":
		return unbox(cd, n, x, n.Type)
	case "upcast", "identity":
		if !isPrim(n.Type) {
			// B34: a reference cast that always succeeds changes only the static type, which D converts implicitly
			if !classType(n.Type) || !classType(x.T) || anyField(cd, x) {
				return refused(n, Defer("B5", "B25", "reference cast", "(%s)", n.Type), ConvertName)
			}
			tag(x, "B34")
			return keepParens(n, x)
		}
	case "widen", "narrow":
	default:
		return refused(n, Defer("B5", "B25", "reference cast", "%s (%s)", n.Kind, n.Type), ConvertName)
	}
	tag(n, "B14")
	switch {
	case n.Type == "Z" && x.T == "Z":
		tag(x, "B14")
		return keepParens(n, x)
	case !isNumeric(n.Type) || !isNumeric(x.T):
		return refused(n, Refuse("cast", "%s to %s", x.T, n.Type), ConvertName)
	case isFloating(x.T) && isIntegral(n.Type):
		// JLS 5.1.3: to int or long through Flint's saturating helper, then an ordinary narrowing
		wide, to := "d2i", "I"
		if n.Type == "J" {
			wide, to = "d2l", "J"
		}
		addImport(cd.owner, wide, helperModule(wide))
		call := &Node{K: "DCall", Callee: wide, Args: []*Node{x}, T: to, P: n.P, Implicit: n.Implicit}
		tag(call, "B14")
		if n.Type == "I" || n.Type == "J" {
			return keepParens(n, call)
		}
		call.Implicit, call.P = true, nil
		n.X, n.Kind, n.DType = call, "narrow", primD(n.Type)
		return n
	}
	n.DType = primD(n.Type)
	return n
}

// classType reports whether a signature names a class or interface type B34 may upcast between: not String, an
// array, a type variable or the null type.
func classType(sig string) bool {
	return len(sig) > 1 && sig[0] == 'L' && sig != sigString
}

// anyField reports whether an expression reads an Object-typed field of the class, which is R23's Any.
func anyField(cd code, x *Node) bool {
	return x.K == "GetField" && x.T == sigObject && !cd.library
}

// contexts checks the assignment and return contexts B1, B8 and B9 convert into (JLS 5.2): null into a String is
// R26's difference and is refused (a null D string is ""), null into R23's Any is Any.init, and any other value
// into Any waits for R23's AnyOf.
func contexts(cd code, decls Decls, pass string) {
	for _, root := range codeRoots(cd.member) {
		*root = rewrite(*root, func(n *Node) *Node {
			switch n.K {
			case "Return":
				if n.X != nil && cd.member.K == "Method" {
					n.X = context(cd, decls, n.X, cd.member.Returns, false, pass)
					if cd.library && cd.member.Returns == sigObject {
						n.X = toObject(cd, decls, n.X, pass) // ADR-038 decision 2: Object is the root class
					}
				}
			case "Var":
				if n.Init != nil {
					n.Init = context(cd, decls, n.Init, n.Type, false, pass)
					if cd.library && n.Type == sigObject {
						n.Init = toObject(cd, decls, n.Init, pass)
					}
				}
			case "Assign":
				n.Rhs = context(cd, decls, n.Rhs, n.Lhs.T, isAny(cd, decls, n.Lhs), pass)
				if cd.library && n.Lhs.T == sigObject {
					n.Rhs = toObject(cd, decls, n.Rhs, pass)
				}
			}
			return n
		})
	}
}

// isAny reports whether a field read or write is R23's Any storage.
func isAny(cd code, decls Decls, n *Node) bool {
	if cd.library {
		return false // ADR-038 decision 2: Object is the compiled root class, not R23's Any
	}
	if (n.K == "ArrayGet" || n.K == "CheckedIndex") && n.T == sigObject {
		return true // an element of Java's Object[], R23's Any[] (B43: a type variable's value stored in it needs AnyOf)
	}
	if (n.K != "GetField" && n.K != "GetStatic") || n.T != sigObject {
		return false
	}
	f, r := decls.Field(cd.owner, n.Sym)
	return r == nil && f.Any
}

func context(cd code, decls Decls, x *Node, target string, any bool, pass string) *Node {
	if x.K == "Refused" {
		return x
	}
	switch {
	case x.T == sigNull && target == sigString:
		return refused(x, Refuse("null String", "R26: a null String in an assignment or return"), pass)
	case x.T == sigNull && any:
		addImport(cd.owner, "Any", "flint.engine.aot.any")
		out := &Node{K: "DSym", Callee: "Any.init", T: sigNull, P: x.P, Implicit: x.Implicit}
		out.Rules = append(out.Rules, x.Rules...)
		tag(out, "B2")
		return keepParens(x, out)
	case any && x.T != sigNull && !isAny(cd, decls, x):
		return refused(x, Refuse("conversion", "%s to R23's Any", x.T), pass)
	case x.T == sigNull && boxes[target] != "" && !cd.library:
		return refused(x, Refuse("null boxed value", "%s (B35: a null Nullable is .init)", target), pass)
	}
	return x
}

// addImport records a D import a lowered form needs on its type: NAME=module.NAME, sorted by name.
func addImport(t *Node, name, module string) {
	entry := name + "=" + module + "." + name
	for _, have := range t.Imports {
		if have == entry {
			return
		}
	}
	t.Imports = append(t.Imports, entry)
	sort.Strings(t.Imports)
}

// libMode reports whether the facts are the whole-library compile's (ADR-038), whose analysis refuses what the
// hand-port rules let D's own conversions decide.
func libMode(d Decls) bool {
	l, ok := d.(interface{ LibraryMode() bool })
	return ok && l.LibraryMode()
}

// boxNames are each boxed class's primitive accessor (JLS 5.1.7, 5.1.8: what javac's boxing and unboxing call).
var boxNames = map[string]string{"Z": "booleanValue", "B": "byteValue", "S": "shortValue", "C": "charValue",
	"I": "intValue", "J": "longValue", "F": "floatValue", "D": "doubleValue"}

// boxCall is R5 for compiled code (ADR-038 decision 2): boxing is Java's own `Integer.valueOf(x)`, which the calls
// pass resolves to the compiled class's declaration.
func boxCall(at, x *Node, to string) *Node {
	prim := boxes[to]
	if to == "Ljava/lang/Character;" {
		prim = "C"
	}
	if prim == "" || x.T != prim {
		return refused(at, Refuse("boxing", "of %s to %s", x.T, to), ConvertName)
	}
	owner := strings.ReplaceAll(strings.TrimSuffix(strings.TrimPrefix(to, "L"), ";"), "/", ".")
	call := &Node{K: "Call", Sym: "M:" + owner + ".valueOf(" + prim + ")" + to, Dispatch: "static", Args: []*Node{x},
		T: to, P: at.P, Implicit: true}
	tag(call, "R5")
	return keepParens(at, call)
}

// unboxCall is R5 for compiled code: unboxing is Java's `x.intValue()`, whose receiver check throws
// NullPointerException for null as Java does (the nulls pass, B22).
func unboxCall(at, x *Node, to string) *Node {
	prim := boxes[x.T]
	if x.T == "Ljava/lang/Character;" {
		prim = "C"
	}
	if prim == "" {
		return refused(at, Refuse("unboxing", "of %s to %s", x.T, to), ConvertName)
	}
	owner := strings.ReplaceAll(strings.TrimSuffix(strings.TrimPrefix(x.T, "L"), ";"), "/", ".")
	call := &Node{K: "Call", Sym: "M:" + owner + "." + boxNames[prim] + "()" + prim, Dispatch: "virtual", Recv: x,
		T: prim, P: at.P, Implicit: true}
	tag(call, "R5")
	return keepParens(at, call)
}

// toObject converts a value into Java's Object in the whole-library compile (ADR-038 decision 2): an interface or a
// type variable through D's dynamic cast to the root class, a library class implicitly; anything else is refused.
func toObject(cd code, decls Decls, x *Node, pass string) *Node {
	conv, ok := decls.(objectConversion)
	if !ok || x.K == "Refused" {
		return x
	}
	if inner := erasedRead(x); inner != nil && x.Facts[ErasedFact] == sigObject {
		inner.T = sigObject
		return inner // CL97: an erased field read as Object is its storage, with no cast either way
	}
	needCast, dtype, imports, r := conv.ObjectConversion(cd.owner, unconv(x).T)
	if r != nil {
		return refused(x, r, pass)
	}
	if !needCast {
		return x
	}
	for _, imp := range imports {
		addImportEntry(cd.owner, imp)
	}
	out := &Node{K: "DynCast", Type: sigObject, DType: dtype, X: x, T: sigObject, P: x.P, Implicit: true, By: pass}
	tag(out, "R23")
	return out
}

// objectConversion is the optional ObjectConversion of a declaration-facts provider (the whole-library compile's).
type objectConversion interface {
	ObjectConversion(owner *Node, sig string) (bool, string, []string, *Refusal)
}

// LibraryMode and ObjectConversion pass through a lambda's facts (B50) to the enclosing member's: a lambda body of
// the whole-library compile is lowered as the library's (ADR-038 decision 2).
func (l *lambdaDecls) LibraryMode() bool { return libMode(l.Decls) }

func (l *lambdaDecls) ObjectConversion(owner *Node, sig string) (bool, string, []string, *Refusal) {
	if c, ok := l.Decls.(objectConversion); ok {
		return c.ObjectConversion(owner, sig)
	}
	return false, "", nil, nil
}

// LibraryMode and ObjectConversion pass through a local or anonymous class's facts (B49) the same way.
func (l *localClassDecls) LibraryMode() bool { return libMode(l.Decls) }

func (l *localClassDecls) ObjectConversion(owner *Node, sig string) (bool, string, []string, *Refusal) {
	if c, ok := l.Decls.(objectConversion); ok {
		return c.ObjectConversion(owner, sig)
	}
	return false, "", nil, nil
}

// interfaceAdapter is the optional InterfaceAdapter of a declaration-facts provider (the whole-library compile's).
type interfaceAdapter interface {
	InterfaceAdapter(owner *Node, sig string) (string, []string, *Refusal)
}

// adapterOf is the base class of a lambda's or a local class's declaration implementing an interface in the
// whole-library compile (ADR-038, R3): the interface's adapter, an abstract class of the root class that mixes the
// interface's default methods in once (a lambda inside a default method can't mix them in again: D's mixin would
// recurse). "" when the interface declares no default methods.
func adapterOf(decls Decls, owner *Node, sig string) (string, []string, *Refusal) {
	a, ok := decls.(interfaceAdapter)
	if !ok || !libMode(decls) {
		return "", nil, nil
	}
	return a.InterfaceAdapter(owner, sig)
}

// AdapterFact is the fact a lambda's or a local class's declaration carries when its base class is an interface's
// adapter (its value is that base): the adapter already mixes the interface's Defaults in and forwards the root
// class's equals, hashCode and toString, so nothing may mix them into the declaration again.
const AdapterFact = "R3.adapter"

// markAdapter records on a declaration that its base class is the adapter base.
func markAdapter(t *Node, base string) {
	if t.Facts == nil {
		t.Facts = map[string]string{}
	}
	t.Facts[AdapterFact] = base
}

func (l *lambdaDecls) InterfaceAdapter(owner *Node, sig string) (string, []string, *Refusal) {
	return adapterOf(l.Decls, owner, sig)
}

func (l *localClassDecls) InterfaceAdapter(owner *Node, sig string) (string, []string, *Refusal) {
	return adapterOf(l.Decls, owner, sig)
}

// erasedFields is CL97 in the whole-library compile: a field declared at its type variable's erasure (ErasedFact) is
// read through a checked cast back to the variable's instance, the runtime's javaCast (a static upcast where the
// instance is the erasure itself), and written with its value converted to the erasure (toObject: CL55's dynamic
// cast of a type variable's value, under its static if). A compound assignment or ++/-- of one has no reference form.
func erasedFields(cd code, decls Decls, pass string) {
	for _, root := range codeRoots(cd.member) {
		targets := map[*Node]bool{}
		Walk(*root, "", func(_ string, n *Node) bool {
			switch n.K {
			case "Assign", "CompoundAssign":
				targets[n.Lhs] = true
			case "IncDec":
				targets[n.X] = true
			}
			return true
		})
		*root = rewrite(*root, func(n *Node) *Node {
			switch n.K {
			case "Assign":
				if erasure := erasedOf(cd, decls, n.Lhs); erasure != "" {
					if erasure == sigObject {
						n.Rhs = toObject(cd, decls, n.Rhs, pass)
					}
				}
			case "CompoundAssign":
				if erasedOf(cd, decls, n.Lhs) != "" {
					return refused(n, Refuse("compound assignment", "of an erased field (CL97)"), pass)
				}
			case "IncDec":
				if erasedOf(cd, decls, n.X) != "" {
					return refused(n, Refuse("++/--", "of an erased field (CL97)"), pass)
				}
			case "GetField":
				if targets[n] {
					return n
				}
				if erasure := erasedOf(cd, decls, n); erasure != "" {
					return erasedCast(cd, decls, n, erasure, pass)
				}
			}
			return n
		})
	}
}

// erasedOf is the erasure a field access's storage is declared at (CL97), "" for any other access.
func erasedOf(cd code, decls Decls, n *Node) string {
	if n == nil || n.K != "GetField" || n.Recv == nil {
		return ""
	}
	if e, ok := decls.(erasedFielder); ok {
		return e.ErasedField(n.Sym)
	}
	return ""
}

// erasedFielder is the optional ErasedField of a declaration-facts provider (the whole-library compile's).
type erasedFielder interface {
	ErasedField(sym string) string
}

// ErasedField is CL97's erasure of a declared field by symbol, "" when the field isn't erased storage.
func (f *DeclFacts) ErasedField(sym string) string {
	if !Library(f.d.in) {
		return ""
	}
	if _, m := f.fieldDecl(sym); m != nil && m.K == "Field" {
		return m.Facts[ErasedFact]
	}
	return ""
}

// ErasedField passes through a lambda's and a local class's facts (B50, B49) to the enclosing member's.
func (l *lambdaDecls) ErasedField(sym string) string {
	if e, ok := l.Decls.(erasedFielder); ok {
		return e.ErasedField(sym)
	}
	return ""
}

func (l *localClassDecls) ErasedField(sym string) string {
	if e, ok := l.Decls.(erasedFielder); ok {
		return e.ErasedField(sym)
	}
	return ""
}

// erasedCast is an erased field's read as its Java type in this context: javaCast!(T)(read, "T's Java name"). A
// type variable's Java name is its erasure's (no other is known where the instance is a template's).
func erasedCast(cd code, decls Decls, n *Node, erasure, pass string) *Node {
	if n.T == erasure {
		return n // read where the variable is bound to its erasure: no cast
	}
	if n.T == sigString || strings.HasPrefix(n.T, "[") || isPrim(n.T) {
		return refused(n, Refuse("erased field", "read as %s, which no reference cast gives (CL97, R14)", n.T), pass)
	}
	dtype, imports, r := decls.TypeD(cd.owner, cd.member, n.T)
	if r != nil {
		return refused(n, r, pass)
	}
	erasedD, erasedImports, r := decls.TypeD(cd.owner, cd.member, erasure)
	if r != nil {
		return refused(n, r, pass)
	}
	for _, imp := range append(imports, erasedImports...) {
		addImportEntry(cd.owner, imp)
	}
	addImport(cd.owner, LibraryCast, LibraryCastModule)
	name := n.T
	if strings.HasPrefix(name, "T") {
		name = erasure
	}
	name = name[1:]
	if i := strings.IndexAny(name, "<;"); i >= 0 {
		name = name[:i]
	}
	lit := &Node{K: "Lit", T: sigString, C: StringConst(strings.ReplaceAll(name, "/", ".")), Implicit: true}
	out := &Node{K: "DCall", Callee: LibraryCast + "!(" + dtype + ")", Args: []*Node{n, lit}, T: n.T, P: n.P,
		Implicit: n.Implicit, By: pass, Facts: map[string]string{ErasedFact: erasure, ErasedDFact: erasedD}}
	out.Parens, n.Parens = n.Parens, 0
	tag(out, "B25")
	return out
}

// ErasedDFact is an erased read's erasure as D spells it there (CL55's condition: the instances whose argument
// converts to it).
const ErasedDFact = "compile-library.erasedD"

// erasedRead is the field read under an erased field's cast (erasedCast), nil for any other node.
func erasedRead(x *Node) *Node {
	if x == nil || x.K != "DCall" || x.Facts[ErasedFact] == "" || len(x.Args) != 2 {
		return nil
	}
	return x.Args[0]
}
