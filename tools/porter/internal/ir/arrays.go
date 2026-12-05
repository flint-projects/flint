// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import "strings"

// ArraysName is the arrays pass's name.
const ArraysName = "arrays"

// ArraysPass is L12 (compiler-ir.md 2.1, 1.11): B31's arrays, as the body translator writes them.
//   - `a[i]` on an array variable is `a[checkIndex(i, a.length)]` (CheckedIndex), so an index outside the array throws
//     ArrayIndexOutOfBoundsException as Java does; a null D array is empty, so Java's NullPointerException becomes that
//     exception (R26). A store `a[i] = v`, or a compound one `a[i] op= v`, is refused when v has an effect: Java
//     checks the index after evaluating the value of a simple store and before it of a compound one, and D's order
//     differs.
//   - `new T[n]` is `new T[](checkSize(n))` (NegativeArraySizeException for a negative size) when D's default element
//     is Java's (not float, double or char); `new T[] {...}` and an array initializer are a D array literal, and an
//     empty one is null (R26).
var ArraysPass = &Pass{Name: ArraysName, Version: 1, Stage: StageJL, Needs: []string{"fir", "nulls"},
	Gives: []string{"arrays"}, After: []string{NullsName}, Run: func(s *State) error {
		decls := s.decls()
		eachCode(s.Corpus, func(cd code) { arraysCode(cd, decls) })
		return nil
	}}

const arraysHelpers = "flint.java.internal.arrays"

func arraysCode(cd code, decls Decls) {
	var stores map[*Node]bool
	if libMode(decls) {
		// CL88: the simple array stores that are a whole statement
		stores = map[*Node]bool{}
		for _, root := range codeRoots(cd.member) {
			Walk(*root, "", func(_ string, n *Node) bool {
				if n.K == "ExprStmt" && n.X != nil && n.X.K == "Assign" {
					stores[n.X] = true
				}
				return n.K != "Type"
			})
		}
	}
	lowerExprs(cd, ArraysName, func(cd code, n *Node) *Node { return arrayExpr(cd, decls, n, stores) })
}

// arrayStoreHelpers is the runtime module of CL88's javaStore.
const arrayStoreHelpers = "flint.java.internal.arraystore"

func arraysRefuse(n *Node, r *Refusal) *Node { return refused(n, r, ArraysName) }

// keep6 is a refusal of a form B6's passes keep (no rule takes it yet), as keep is B5's.
func keep6(form, format string, args ...any) *Refusal {
	r := Refuse(form, format, args...)
	r.Slice = "B6"
	return r
}

func arrayExpr(cd code, decls Decls, n *Node, stores map[*Node]bool) *Node {
	switch n.K {
	case "ArrayGet":
		x := n.X
		if !(variable(x) || (x.K == "GetField" && contains(x.Rules, "B26")) || libMode(decls) && quietElement(x)) {
			return arraysRefuse(n, keep6("array access", "on a %s", x.K))
		}
		if !isArray(x.T) {
			return arraysRefuse(n, keep6("array access", "on %s", x.T))
		}
		addImport(cd.owner, "checkIndex", arraysHelpers)
		addAdapted(cd, "R26") // a null D array is empty: an index error where Java throws NullPointerException
		out := &Node{K: "CheckedIndex", X: x, I: n.I}
		return lowered(n, out, "B31")
	case "Assign", "CompoundAssign":
		if n.Lhs.K == "CheckedIndex" && hasEffect(n.Rhs) {
			if n.K == "Assign" && stores[n] {
				// CL88: Java evaluates the array, the index and the value, then checks the index and stores
				// (JLS 15.26.1); the runtime's javaStore(array, index, value) does the same, as D evaluates a call's
				// arguments left to right
				addImport(cd.owner, "javaStore", arrayStoreHelpers)
				out := &Node{K: "DCall", Callee: "javaStore", Args: []*Node{n.Lhs.X, n.Lhs.I, n.Rhs}, T: "V",
					Implicit: n.Implicit, By: ArraysName}
				return lowered(n, out, "B31")
			}
			// Java checks the index (and reads the element of a compound assignment) before it evaluates the value
			// of a compound assignment, and after it evaluates the value of a simple one; D's order differs, so the
			// value may have no effect
			return arraysRefuse(n, keep6("array store", "of a value with an effect"))
		}
	case "NewArray":
		return newArray(cd, decls, n)
	}
	return n
}

// newArray is B31's array creation: `new T[n]`, `new T[] {...}` or an array initializer.
func newArray(cd code, decls Decls, n *Node) *Node {
	elem := n.T[1:]
	if len(n.Dims) > 0 {
		if (len(n.Dims) != 1 || isArray(elem)) && !multiArray(decls, n) {
			return arraysRefuse(n, keep6("multidimensional array creation", "%s", n.T))
		}
		zero := elem == "F" || elem == "D" || elem == "C"
		if zero && !libMode(decls) {
			return arraysRefuse(n, keep6("array creation", "of %s (D's default element differs from Java's)",
				jprims[elem]))
		}
		d, imports, r := decls.TypeD(cd.owner, cd.member, elem)
		if r != nil {
			return arraysRefuse(n, r)
		}
		for _, imp := range imports {
			addImportEntry(cd.owner, imp)
		}
		addImport(cd.owner, "checkSize", arraysHelpers)
		n.DType = d
		for i := range n.Dims {
			n.Dims[i] = &Node{K: "DCall", Callee: "checkSize", Args: []*Node{n.Dims[i]}, T: "I", Implicit: true,
				By: ArraysName}
		}
		tag(n, "B31")
		if zero {
			// CL79: D's float, double and wchar start as NaN and U+FFFF, Java's as zero; the whole-library compile's
			// runtime zeroes the new array
			addImport(cd.owner, "zeroed", arraysHelpers)
			return &Node{K: "DCall", Callee: "zeroed", Args: []*Node{n}, T: n.T, P: n.P, Parens: n.Parens,
				Implicit: true, By: ArraysName, Rules: []string{"B31"}}
		}
		return n
	}
	if isArray(elem) {
		return arraysRefuse(n, keep6("nested array initializer", "%s", n.T))
	}
	tag(n, "B31")
	if len(n.Elems) == 0 {
		addAdapted(cd, "R26") // an empty D array is null
		return keepParens(n, &Node{K: "Lit", T: sigNull, P: n.P, Implicit: n.Implicit, By: ArraysName,
			Rules: []string{"B31"}})
	}
	return n
}

// multiArray is CL99 in the whole-library compile: `new T[a][b]...` (and `new T[n][]`) is D's
// `new T[][](checkSize(a), checkSize(b))`, every dimension allocated as Java's and the rest left null. Java evaluates
// every dimension before it checks any (JLS 15.10.2), D checks each as it evaluates it, so a dimension after the first
// is a literal, a local or a static (no effect, nothing thrown). An array of float, double or char allocated to its
// last dimension stays refused: D's element starts as NaN or U+FFFF, and the runtime's zeroed is one-dimensional.
func multiArray(decls Decls, n *Node) bool {
	if !libMode(decls) {
		return false
	}
	rank := len(n.T) - len(strings.TrimLeft(n.T, "["))
	inner := strings.TrimLeft(n.T, "[")
	if len(n.Dims) > rank || len(n.Dims) == rank && (inner == "F" || inner == "D" || inner == "C") {
		return false
	}
	for _, d := range n.Dims[1:] {
		if !quietDim(d) {
			return false
		}
	}
	return true
}

// quietElement is CL99's element of an array of arrays (`tables[k][i]`): an element read whose array is a variable
// and whose index has no effect, so the printed `x[checkIndex(i, x.length)]` may read it twice.
func quietElement(x *Node) bool {
	return x.K == "CheckedIndex" && x.X != nil && x.I != nil && (variable(x.X) || quietElement(x.X)) && !hasEffect(x.I)
}

// quietDim is a dimension D may check before the next is evaluated: literals, locals and statics under operators.
func quietDim(n *Node) bool {
	switch n.K {
	case "Lit", "Local", "GetStatic":
		return true
	case "Conv":
		return n.X != nil && quietDim(n.X)
	case "Binary":
		return n.Op != "/" && n.Op != "%" && quietDim(n.L) && quietDim(n.R)
	case "Unary":
		return quietDim(n.X)
	}
	return false
}

// hasEffect reports whether evaluating an expression has an effect the translator orders by (order's effect, at any
// depth).
func hasEffect(n *Node) bool {
	found := false
	Walk(n, "", func(_ string, c *Node) bool {
		if c.K == "Refused" || c.K == "Type" {
			return false
		}
		found = found || effect(c)
		return !found
	})
	return found
}
