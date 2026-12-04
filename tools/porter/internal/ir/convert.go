// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import "sort"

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
	contexts(cd, decls, ConvertName)
	lowerExprs(cd, ConvertName, func(cd code, n *Node) *Node { return convert(cd, decls, n) })
}

func convert(cd code, decls Decls, n *Node) *Node {
	switch n.K {
	case "Conv":
		return conv(cd, n)
	case "Cast":
		return cast(cd, n)
	}
	return n
}

// keepParens moves a dropped node's Java parentheses onto what replaces it.
func keepParens(from, to *Node) *Node {
	to.Parens += from.Parens
	return to
}

func conv(cd code, n *Node) *Node {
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
	return x.K == "GetField" && x.T == sigObject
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
					// the whole-library compile: a method returning Object returns R23's Any, which a class
					// reference doesn't convert to without AnyOf
					any := libMode(decls) && cd.member.Returns == sigObject
					n.X = context(cd, decls, n.X, cd.member.Returns, any, pass)
				}
			case "Var":
				if n.Init != nil {
					n.Init = context(cd, decls, n.Init, n.Type, false, pass)
				}
			case "Assign":
				n.Rhs = context(cd, decls, n.Rhs, n.Lhs.T, isAny(cd, decls, n.Lhs), pass)
			}
			return n
		})
	}
}

// isAny reports whether a field read or write is R23's Any storage.
func isAny(cd code, decls Decls, n *Node) bool {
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
	case x.T == sigNull && boxes[target] != "":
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
