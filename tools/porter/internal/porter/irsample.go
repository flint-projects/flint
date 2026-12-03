// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"math"
	"sort"
	"strconv"
	"strings"

	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/ir"
)

// Oracle sampling from FIR types (ADR-037 Phase B, B9; compiler-ir.md 5.1). The pre-IR oracle reads a body's
// parameter and result types by resolving the Java source's type text (typeEnv) and its constants from the source's
// literal tokens (body.Literals). On the IR both come from javac: a parameter's type is its JVM signature, and the
// body's constants are its Lit nodes' values. IRBodies gives the oracle what it samples and compares of every body a
// FIR corpus declares, in either stage: J (as loaded from jtree) or L and O (as printed).

// IRBody is one FIR body as the oracle sees it.
type IRBody struct {
	Element string // the element id: the declaration's own (stage L), else spelled from its symbol
	TypeID  string // the Java type the element names, which Temurin loads
	Name    string // Java's method name, "<init>" for a constructor
	Static  bool
	Ctor    bool
	// Receiver reports whether the body reads its object (a This node, or an implicit field read or call).
	Receiver bool
	Params   []body.JType
	Returns  body.JType
	// Literals are the body's constants as samples, keyed as body.Literals keys them.
	Literals map[string][]body.Value
	Unit     *ir.Unit
	Owner    *ir.Node // the declaring Type
	Method   *ir.Node
}

// IRBodies are the corpus's methods and constructors with a body, in unit order then member order, nested types
// after their outer type's members.
func IRBodies(c *ir.Corpus) []*IRBody {
	var out []*IRBody
	var visit func(u *ir.Unit, t *ir.Node)
	visit = func(u *ir.Unit, t *ir.Node) {
		var nested []*ir.Node
		for _, m := range t.Members {
			switch {
			case m.K == "Type":
				nested = append(nested, m)
			case m.K == "Method" && m.Body != nil:
				out = append(out, irBody(u, t, m))
			}
		}
		for _, n := range nested {
			visit(u, n)
		}
	}
	for _, u := range c.Units {
		for _, d := range u.Decls {
			if d.K == "Type" {
				visit(u, d)
			}
		}
	}
	return out
}

func irBody(u *ir.Unit, t, m *ir.Node) *IRBody {
	owner, name, _ := methodSymbol(m.Sym)
	b := &IRBody{Element: m.Element, Name: name, Ctor: m.Role == "ctor", Unit: u, Owner: t, Method: m,
		Static:  m.Static || hasMod(m.Mods, "static") || hasMod(m.DMods, "static"),
		Returns: body.TVoid, Literals: IRLiterals(m.Body)}
	if m.Returns != "" && !b.Ctor {
		b.Returns = body.TypeOfSignature(m.Returns)
	}
	var simple []string
	for _, p := range m.Params {
		b.Params = append(b.Params, body.TypeOfSignature(p.Type))
		s := body.SignatureSimpleName(p.Type)
		if p.Varargs {
			s = strings.TrimSuffix(s, "[]") + "..."
		}
		simple = append(simple, s)
	}
	if b.Element == "" {
		b.Element = strings.ReplaceAll(owner, "$", ".") + "#" + name + "(" + strings.Join(simple, ",") + ")"
	}
	b.TypeID, _, _ = strings.Cut(b.Element, "#")
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		switch {
		case n.K == "This":
			b.Receiver = true
		case n.K == "LocalClass", n.K == "Lambda":
			return false
		}
		return !b.Receiver
	})
	return b
}

// methodSymbol splits M:<owner>.<name>(<descriptor>)<result> into owner and name.
func methodSymbol(sym string) (owner, name string, ok bool) {
	rest, ok := strings.CutPrefix(sym, "M:")
	open := strings.IndexByte(rest, '(')
	if !ok || open < 0 {
		return "", "", false
	}
	dot := strings.LastIndexByte(rest[:open], '.')
	if dot < 0 {
		return "", "", false
	}
	return rest[:dot], rest[dot+1 : open], true
}

// IRLiterals are a FIR body's constants as oracle samples, the IR's body.Literals: each integral constant with its
// neighbours (as int, short and byte where it fits, and as long), each char, and each String of at most 40 UTF-16
// units. A constant is a Lit's value: javac's, so a folded constant expression counts as one constant.
func IRLiterals(n *ir.Node) map[string][]body.Value {
	out := map[string][]body.Value{}
	add := func(kind string, v body.Value) {
		for _, x := range out[kind] {
			if x == v {
				return
			}
		}
		out[kind] = append(out[kind], v)
	}
	// in source order, as body.Literals reads the tokens, when every constant has a position: the order decides
	// which inputs a body with more than MaxCases combinations samples
	var lits []*ir.Node
	positioned := true
	ir.Walk(n, "", func(_ string, n *ir.Node) bool {
		if n.K == "Lit" && n.C != "" {
			lits = append(lits, n)
			positioned = positioned && len(n.P) > 0
		}
		return true
	})
	if positioned {
		sort.SliceStable(lits, func(i, j int) bool { return lits[i].P[0] < lits[j].P[0] })
	}
	for _, n := range lits {
		switch n.T {
		case "I", "S", "B", "J":
			v, err := strconv.ParseInt(n.C, 10, 64)
			if err != nil {
				continue
			}
			for _, x := range []int64{v - 1, v, v + 1} {
				if n.T != "J" && x >= math.MinInt32 && x <= math.MaxInt32 {
					add("int", strconv.FormatInt(x, 10))
					if x >= -32768 && x <= 32767 {
						add("short", strconv.FormatInt(x, 10))
					}
					if x >= -128 && x <= 127 {
						add("byte", strconv.FormatInt(x, 10))
					}
				}
				add("long", strconv.FormatInt(x, 10))
			}
		case "C":
			add("char", n.C)
		case "Ljava/lang/String;":
			if units, ok := ir.StringUnits(n.C); ok && len(units) <= 40 {
				add("String", body.StringValue(units))
			}
		}
	}
	return out
}

// IRInputs are a FIR body's sampled inputs, as the oracle samples a body: its parameters' samples and its own
// constants (InputsOf, MaxCases), with a receiver constructor's parameters first when one makes the object.
func IRInputs(b *IRBody, maker []body.JType, values map[string]bool) [][]body.Value {
	types := append(append([]body.JType{}, maker...), b.Params...)
	return body.InputsOf(b.Element, types, values, b.Literals)
}
