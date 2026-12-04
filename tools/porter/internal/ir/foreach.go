// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import "strings"

// B53, for-each over an Iterable (J2 of the Java forms; JLS 14.14.2, J2ObjC's EnhancedForRewriter in its
// Java-iterator form, re-implemented from coordination notes/engine-reports/j2objc-passes.md §2.11). desugar writes
//
//	for (T v : x) body
//
// as
//
//	{
//	    auto iterator = x.iterator();
//	    if (iterator is null) throwNullPointerException();
//	    while (iterator.hasNext())
//	    {
//	        T v = iterator.next();   // with javac's element conversions (unboxing) on next()'s result
//	        body
//	    }
//	}
//
// The calls are Java's own (Iterable.iterator(), Iterator.hasNext(), Iterator.next()): the later passes resolve them
// through the facts like any call, so a null x throws NullPointerException at iterator() (B22), and an iterator()
// that returns null throws it once, before the loop, where Java throws it at the first hasNext(). A label on the
// for-each labels the while, which `continue label` continues at its condition, as Java's does. J2ObjC's default
// ObjC fast enumeration is not used: it differs on concurrent modification.

const (
	iterableIterator = "M:java.lang.Iterable.iterator()Ljava/util/Iterator;"
	iteratorHasNext  = "M:java.util.Iterator.hasNext()Z"
	iteratorNext     = "M:java.util.Iterator.next()Ljava/lang/Object;"
	sigIterator      = "Ljava/util/Iterator;"
)

// boxOf is the boxed class of a primitive signature, or "".
func boxOf(prim string) string {
	for box, p := range boxes {
		if p == prim {
			return box
		}
	}
	return ""
}

// iterable is B53 for one for-each over an Iterable (its label, when it has one, goes on the while): the block that
// replaces it, or nil when the form stays the control pass's to refuse.
func (d *desugar) iterable(n *Node, label *Node) *Node {
	if n.Over != "iterable" || n.X == nil || n.X.K == "Refused" {
		return nil
	}
	// the element's type before javac's conversions to the variable: a primitive variable unboxes the Iterable's
	// type argument (JLS 14.14.2), then widens; jtree records no conversion for an Iterable's element
	elem := n.Var.Type
	if isPrim(elem) {
		box := soleTypeArg(n.X.T)
		prim := boxes[box]
		if prim == "" {
			return nil
		}
		n.Conv = []string{"unbox:" + prim}
		if prim != elem {
			if !widens(prim, elem) {
				return nil
			}
			n.Conv = append(n.Conv, "widen:"+elem)
		}
		elem = box
	}
	at := func(m *Node) *Node {
		m.Implicit, m.By = true, DesugarName
		return m
	}
	it := d.local()
	ref := func() *Node { return at(&Node{K: "Local", Local: it, T: sigIterator}) }
	hoist := at(&Node{K: "Hoist", Local: it, DName: "iterator", Line: n.Line,
		Init: at(&Node{K: "Call", Sym: iterableIterator, Dispatch: "interface", Recv: n.X, T: sigIterator, P: n.X.P})})
	tag(hoist, "B53")
	check := at(&Node{K: "NullCheck", X: ref(), Callee: nullHelper})
	tag(check, "B53")
	var next *Node = at(&Node{K: "Call", Sym: iteratorNext, Dispatch: "interface", Recv: ref(), T: elem})
	var stmts []*Node
	if len(n.Conv) > 0 {
		// the boxed element is a variable first: B35 unboxes a variable, whose null throws NullPointerException
		boxed := at(&Node{K: "Var", Local: d.local(), Name: "element", Type: elem, Init: next})
		tag(boxed, "B53")
		stmts = append(stmts, boxed)
		next = at(&Node{K: "Local", Local: boxed.Local, T: elem})
	}
	for _, c := range n.Conv {
		kind, to, _ := strings.Cut(c, ":")
		next = at(&Node{K: "Conv", Kind: kind, T: to, X: next})
	}
	v := n.Var
	v.Init = next
	stmts = append(stmts, v)
	if n.Body.K == "Block" {
		stmts = append(stmts, n.Body.Stmts...)
	} else {
		stmts = append(stmts, n.Body)
	}
	loop := &Node{K: "While", Cond: at(&Node{K: "Call", Sym: iteratorHasNext, Dispatch: "interface", Recv: ref(), T: "Z"}),
		Body: &Node{K: "Block", Stmts: stmts, P: n.Body.P, Implicit: n.Body.Implicit}, P: n.P, Line: n.Line,
		Implicit: n.Implicit, By: DesugarName}
	tag(loop, "B53")
	var last *Node = loop
	if label != nil {
		label.Body = loop
		last = label
	}
	out := &Node{K: "Block", Stmts: []*Node{hoist, check, last}, P: n.P, Line: n.Line, Implicit: true, By: DesugarName}
	tag(out, "B53")
	return out
}

// soleTypeArg is the one type argument of a parameterized class type (`Ljava/util/List<Ljava/lang/Integer;>;`), or "".
func soleTypeArg(sig string) string {
	open := strings.IndexByte(sig, '<')
	if open < 0 || !strings.HasSuffix(sig, ">;") {
		return ""
	}
	inner := sig[open+1 : len(sig)-2]
	depth := 0
	for i := 0; i < len(inner); i++ {
		switch inner[i] {
		case '<':
			depth++
		case '>':
			depth--
		case ';':
			if depth == 0 && i != len(inner)-1 {
				return "" // more than one argument
			}
		}
	}
	return inner
}
