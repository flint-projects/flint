// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

// Valid inputs for the whole-library oracle (oracle.json "library" validInputs): besides the sampled boundary
// inputs, each body is recorded with a few argument lists built to pass its preconditions, so its cases return and
// their results and effects can be compared instead of only the exceptions every boundary input throws.
//
// The preconditions are the body's own guards, read from its IR: a top-level `if (cond) throw ...;` (cond must be
// false) and a call to a range check (Objects/Preconditions checkIndex, checkFromToIndex, checkFromIndexSize,
// Arrays.rangeCheck). Each is evaluated over candidate arguments (small distinct counts and indexes, non-empty
// arrays and Strings); an argument list every known guard passes is kept. A guard the evaluator can't read (a field,
// a call it doesn't know) constrains nothing. With no guard, the parameters' names say which int is an index, which
// a length, so an offset/length pair stays inside the sampled array.

import (
	"sort"
	"strconv"
	"strings"

	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/ir"
)

// argValue is one candidate argument as the guard evaluator sees it: an integral value, or an array's or String's
// length (null when it is a null reference).
type argValue struct {
	n      int64
	length int64
	null   bool
}

// evaluated is an expression's value, ok false when the evaluator can't tell.
type evaluated struct {
	n  int64
	ok bool
}

// guardSet is a body's preconditions: the conditions that must be false (an if that throws) and the range checks
// that must pass.
type guardSet struct {
	throwIf []*ir.Node
	checks  []*ir.Node
}

// bodyGuards are the guards among a body's top-level statements.
func bodyGuards(m *ir.Node) guardSet {
	var g guardSet
	if m == nil || m.Body == nil {
		return g
	}
	for _, s := range m.Body.Stmts {
		switch {
		case s.K == "If" && s.Else == nil && throws(s.Then):
			g.throwIf = append(g.throwIf, s.Cond)
		case s.K == "ExprStmt" && s.X != nil && isRangeCheck(s.X):
			g.checks = append(g.checks, s.X)
		}
	}
	return g
}

// throws reports whether a statement always throws: a throw, or a block whose last statement throws.
func throws(s *ir.Node) bool {
	switch {
	case s == nil:
		return false
	case s.K == "Throw":
		return true
	case s.K == "Block" && len(s.Stmts) > 0:
		return throws(s.Stmts[len(s.Stmts)-1])
	}
	return false
}

func isRangeCheck(n *ir.Node) bool {
	if n.K != "Call" && n.K != "DCall" {
		return false
	}
	_, name := symOwnerName(n.Sym)
	for _, c := range libReceivers().RangeChecks { // oracle.json "library" rangeChecks
		if c == name {
			return true
		}
	}
	return false
}

// eval is an expression's value over the arguments (by local symbol).
func eval(n *ir.Node, env map[string]argValue) evaluated {
	if n == nil {
		return evaluated{}
	}
	switch n.K {
	case "Lit":
		switch n.C {
		case "true":
			return evaluated{1, true}
		case "false":
			return evaluated{0, true}
		}
		v, err := strconv.ParseInt(strings.TrimSuffix(strings.TrimSuffix(n.C, "L"), "l"), 0, 64)
		return evaluated{v, err == nil}
	case "Local":
		a, ok := env[n.Local]
		return evaluated{a.n, ok && !a.null}
	case "ArrayLen":
		if n.X != nil && n.X.K == "Local" {
			if a, ok := env[n.X.Local]; ok && !a.null {
				return evaluated{a.length, true}
			}
		}
	case "DMember":
		if n.DName == "length" && n.X != nil && n.X.K == "Local" {
			if a, ok := env[n.X.Local]; ok && !a.null {
				return evaluated{a.length, true}
			}
		}
	case "Call", "DCall":
		_, name := symOwnerName(n.Sym)
		if name == "length" && n.Recv != nil && n.Recv.K == "Local" {
			if a, ok := env[n.Recv.Local]; ok && !a.null {
				return evaluated{a.length, true}
			}
		}
	case "Cast", "Conv":
		return eval(n.X, env)
	case "Unary":
		x := eval(n.X, env)
		switch n.Op {
		case "!":
			return evaluated{b2i(x.n == 0), x.ok}
		case "-":
			return evaluated{-x.n, x.ok}
		case "+":
			return x
		}
	case "Binary":
		l := eval(n.L, env)
		switch n.Op { // short-circuits decide with one known side
		case "&&":
			if l.ok && l.n == 0 {
				return evaluated{0, true}
			}
			r := eval(n.R, env)
			if r.ok && r.n == 0 {
				return evaluated{0, true}
			}
			return evaluated{1, l.ok && r.ok}
		case "||":
			if l.ok && l.n != 0 {
				return evaluated{1, true}
			}
			r := eval(n.R, env)
			if r.ok && r.n != 0 {
				return evaluated{1, true}
			}
			return evaluated{0, l.ok && r.ok}
		}
		r := eval(n.R, env)
		if !l.ok || !r.ok {
			return evaluated{}
		}
		switch n.Op {
		case "+":
			return evaluated{l.n + r.n, true}
		case "-":
			return evaluated{l.n - r.n, true}
		case "*":
			return evaluated{l.n * r.n, true}
		case "/":
			if r.n != 0 {
				return evaluated{l.n / r.n, true}
			}
		case "%":
			if r.n != 0 {
				return evaluated{l.n % r.n, true}
			}
		case "<":
			return evaluated{b2i(l.n < r.n), true}
		case "<=":
			return evaluated{b2i(l.n <= r.n), true}
		case ">":
			return evaluated{b2i(l.n > r.n), true}
		case ">=":
			return evaluated{b2i(l.n >= r.n), true}
		case "==":
			return evaluated{b2i(l.n == r.n), true}
		case "!=":
			return evaluated{b2i(l.n != r.n), true}
		case "&":
			return evaluated{l.n & r.n, true}
		case "|":
			return evaluated{l.n | r.n, true}
		case "<<":
			return evaluated{l.n << uint(r.n&63), true}
		case ">>":
			return evaluated{l.n >> uint(r.n&63), true}
		}
	}
	return evaluated{}
}

func b2i(b bool) int64 {
	if b {
		return 1
	}
	return 0
}

// passes reports whether the arguments pass every guard the evaluator can read.
func (g guardSet) passes(env map[string]argValue) bool {
	for _, c := range g.throwIf {
		if v := eval(c, env); v.ok && v.n != 0 {
			return false
		}
	}
	for _, c := range g.checks {
		args := make([]evaluated, len(c.Args))
		for i, a := range c.Args {
			args[i] = eval(a, env)
		}
		known := func(xs ...evaluated) bool {
			for _, x := range xs {
				if !x.ok {
					return false
				}
			}
			return true
		}
		_, name := symOwnerName(c.Sym)
		switch {
		case name == "checkIndex" && len(args) >= 2 && known(args[0], args[1]):
			if args[0].n < 0 || args[0].n >= args[1].n {
				return false
			}
		case name == "checkFromToIndex" && len(args) >= 3 && known(args[0], args[1], args[2]):
			if args[0].n < 0 || args[0].n > args[1].n || args[1].n > args[2].n {
				return false
			}
		case name == "checkFromIndexSize" && len(args) >= 3 && known(args[0], args[1], args[2]):
			if args[0].n < 0 || args[1].n < 0 || args[0].n+args[1].n > args[2].n {
				return false
			}
		case name == "rangeCheck" && len(args) >= 3 && known(args[0], args[1], args[2]):
			// Arrays.rangeCheck(arrayLength, fromIndex, toIndex)
			if args[1].n > args[2].n || args[1].n < 0 || args[2].n > args[0].n {
				return false
			}
		}
	}
	return true
}

// validArrayLength is the length of the arrays and Strings valid inputs pass: long enough for a range inside them.
const validArrayLength = 8

// objectSampler builds a reference parameter's object sample (ok false when the type has none).
type objectSampler func(t body.JType) (body.Value, bool)

// candidates are a parameter's candidate values for valid inputs (the canonical value and what the guard evaluator
// sees): a reference is its object sample first, when objects builds one, then null.
func candidates(t body.JType, objects objectSampler) ([]body.Value, []argValue) {
	if t.Kind == body.Ref && objects != nil {
		if v, ok := objects(t); ok {
			return []body.Value{v, "null"}, []argValue{{}, {null: true}}
		}
	}
	switch {
	case t.Kind == body.Str:
		return []body.Value{body.StringValue(utf16Of("abcdefgh")), body.StringValue(utf16Of("a"))},
			[]argValue{{length: 8}, {length: 1}}
	case t.Kind == body.Array && t.Elem != nil && (t.Elem.Kind == body.Prim || t.Elem.Kind == body.Str):
		elems := body.Samples(*t.Elem)
		var vals []body.Value
		var args []argValue
		for _, n := range []int{validArrayLength, 3} {
			var e []body.Value
			for i := 0; i < n && len(elems) > 0; i++ {
				// the element samples from the second on: distinct, non-zero values first
				e = append(e, elems[(i+1)%len(elems)])
			}
			vals, args = append(vals, body.ArrayValue(e)), append(args, argValue{length: int64(n)})
		}
		return vals, args
	case t.Kind == body.Prim:
		switch t.Name {
		case "boolean":
			return []body.Value{"true", "false"}, []argValue{{n: 1}, {n: 0}}
		case "char":
			return []body.Value{"97", "98"}, []argValue{{n: 97}, {n: 98}}
		case "float", "double":
			s := body.Samples(t)
			return []body.Value{s[5], s[2]}, []argValue{{n: 1}, {n: 1}} // 1.5, 1
		default:
			ns := []int64{1, 2, 3, 0, 4, 7}
			var vals []body.Value
			var args []argValue
			for _, n := range ns {
				vals, args = append(vals, strconv.FormatInt(n, 10)), append(args, argValue{n: n})
			}
			return vals, args
		}
	case t.Kind == body.Ref:
		return []body.Value{"null"}, []argValue{{null: true}}
	}
	return nil, nil
}

func utf16Of(s string) []uint16 {
	out := make([]uint16, 0, len(s))
	for _, r := range s {
		out = append(out, uint16(r))
	}
	return out
}

// maxValidTries bounds the argument lists the guard search evaluates per body.
const maxValidTries = 20000

// validInputs are up to want argument lists for a body's parameters that pass its guards, the ones with the most
// distinct non-zero integral arguments first. params are the oracle's parameter types and decls the body's IR
// parameters in the same order (implicit R8 ones left out).
func validInputs(m *ir.Node, decls []*ir.Node, params []body.JType, want int, objects objectSampler) [][]body.Value {
	if len(params) == 0 || len(decls) != len(params) {
		return nil
	}
	vals := make([][]body.Value, len(params))
	args := make([][]argValue, len(params))
	for i, p := range params {
		vals[i], args[i] = candidates(p, objects)
		if len(vals[i]) == 0 {
			return nil
		}
	}
	g := bodyGuards(m)
	type found struct {
		in    []body.Value
		score int
	}
	var out []found
	idx := make([]int, len(params))
	for tries := 0; tries < maxValidTries; tries++ {
		env := map[string]argValue{}
		in := make([]body.Value, len(params))
		seen := map[int64]bool{}
		score := 0
		for i := range params {
			env[decls[i].Local] = args[i][idx[i]]
			in[i] = vals[i][idx[i]]
			if params[i].Kind == body.Prim && !params[i].Floating() && params[i].Name != "boolean" {
				if n := args[i][idx[i]].n; n != 0 && !seen[n] {
					score++
					seen[n] = true
				}
			}
			if params[i].Kind == body.Array || params[i].Kind == body.Str {
				if args[i][idx[i]].length == validArrayLength {
					score++
				}
			}
			if params[i].Kind == body.Ref && !args[i][idx[i]].null {
				score += 2 // an object, not null
			}
		}
		if g.passes(env) && namesFit(decls, params, env) {
			out = append(out, found{in, score})
		}
		k := len(idx) - 1
		for k >= 0 {
			idx[k]++
			if idx[k] < len(vals[k]) {
				break
			}
			idx[k] = 0
			k--
		}
		if k < 0 {
			break
		}
	}
	sort.SliceStable(out, func(i, j int) bool { return out[i].score > out[j].score })
	var res [][]body.Value
	for _, f := range out {
		if len(res) >= want {
			break
		}
		res = append(res, f.in)
	}
	return res
}

// namesFit is the parameters' names' precondition when the body's guards don't give one: an offset or index plus a
// length or count stays inside each array or String the body is passed, and an end index isn't before its start.
func namesFit(decls []*ir.Node, params []body.JType, env map[string]argValue) bool {
	var start, length, end int64 = -1, -1, -1
	limit := int64(-1)
	for i, d := range decls {
		a := env[d.Local]
		if params[i].Kind == body.Array || params[i].Kind == body.Str {
			if limit < 0 || a.length < limit {
				limit = a.length
			}
			continue
		}
		name := strings.ToLower(d.Name)
		switch {
		case strings.Contains(name, "off") || strings.HasPrefix(name, "from") || name == "start" || name == "begin" ||
			strings.HasSuffix(name, "pos") || name == "index" || name == "i":
			start = a.n
		case strings.HasPrefix(name, "len") || name == "count" || name == "n" || name == "size" || name == "num":
			length = a.n
		case strings.HasPrefix(name, "to") || name == "end" || name == "limit":
			end = a.n
		}
	}
	if limit < 0 {
		return true
	}
	switch {
	case start >= 0 && length >= 0 && start+length > limit:
		return false
	case start >= 0 && end >= 0 && (end < start || end > limit):
		return false
	case start >= limit && start >= 0:
		return false
	}
	return true
}
