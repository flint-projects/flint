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
	"flint/tools/porter/internal/tables"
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

// soleThrow reports whether a body's sole action is throwing an exception it makes with no argument or a literal
// message (`throw new UnsupportedOperationException();`): its exception's class and message are its whole behaviour
// (oracle.json "library" soleThrows).
func soleThrow(m *ir.Node) bool {
	if m == nil || m.Body == nil {
		return false
	}
	// a constructor's own super() with no arguments comes first: it builds the object the throw abandons
	var stmts []*ir.Node
	for _, s := range m.Body.Stmts {
		if s.K == "CtorCall" && len(s.Args) == 0 && s.Kind == "super" {
			continue
		}
		stmts = append(stmts, s)
	}
	if len(stmts) != 1 {
		return false
	}
	s := stmts[0]
	if s.K != "Throw" || s.X == nil || (s.X.K != "New" && s.X.K != "DNew") {
		return false
	}
	for _, a := range s.X.Args {
		if a.K != "Lit" {
			return false
		}
	}
	return true
}

// ---- object samples built from their parts (oracle.json "library" objectDepth, valueSamples) ----

// exprSample is an object sample of a reference type built from its parts (body.ExprValue), to depth: a declared value
// sample, an enum's first constant, or an object a public constructor or public static factory makes from valid
// arguments, whose references are built the same way one level down; an abstract class or an interface is a
// concrete subtype's; an inner class is made through an outer instance. Temurin builds it by reflection, so a
// member the driver can't reach fails the case, never the driver. ok is false when the type has none.
func (ix *oracleIndex) exprSample(t body.JType, depth int) (body.Value, bool) {
	key := t.Name + "@" + strconv.Itoa(depth)
	if v, ok := ix.exprs[key]; ok {
		return v, v != ""
	}
	ix.exprs[key] = ""
	v := ix.buildExpr(t, depth)
	ix.exprs[key] = v
	return v, v != ""
}

func (ix *oracleIndex) buildExpr(t body.JType, depth int) body.Value {
	l := ix.l
	if depth <= 0 || t.Kind != body.Ref || t.Name == "java.lang.Object" {
		return ""
	}
	for _, row := range libReceivers().ValueSamples {
		if row.Type == t.Name {
			return ix.declaredSample(row)
		}
	}
	lt := l.types[t.Name]
	if lt == nil || lt.refused != "" || lt.lang != "" {
		return ""
	}
	n := l.calls.nodes[lt.id]
	if n == nil || len(n.TypeParams) > 0 || l.genericOuter(lt) {
		return ""
	}
	spelled, _ := l.calls.spelled(lt)
	if n.JavaKind == "enum" || n.Facts["compile-library"] == "enum" {
		// an enum's constants are pending in the compiled tree (CL17, B45: their constructor isn't pure nothrow), so
		// a replay couldn't name one; an enum has no sample until they compile
		return ""
	}
	if n.DKind == "interface" || hasWord(n.DMods, "abstract") {
		subs := append([]string{}, ix.subtypes[lt.id]...)
		sort.SliceStable(subs, func(i, j int) bool { return ix.instantiated[subs[i]] && !ix.instantiated[subs[j]] })
		for _, sub := range subs {
			if v, ok := ix.exprSample(body.JType{Kind: body.Ref, Name: sub}, depth); ok {
				return v
			}
		}
		return ""
	}
	if n.DKind != "class" || !hasWord(n.Mods, "public") {
		return ""
	}
	inner := lt.outer != nil && !lt.hoisted && !hasWord(n.DMods, "static") && n.Nesting == "inner"
	var outer body.Value
	if inner {
		var ok bool
		if outer, ok = ix.exprSample(body.JType{Kind: body.Ref, Name: lt.outer.id}, depth-1); !ok {
			return ""
		}
	}
	type made struct {
		v     body.Value
		count int
	}
	var best *made
	for _, m := range n.Members {
		if m.K != "Method" || !hasWord(m.Mods, "public") || len(m.TypeParams) > 0 {
			continue
		}
		ctor := m.Role == "ctor"
		factory := !ctor && hasWord(m.Mods, "static") && !inner &&
			erasedSig(m.Returns, nil) == "L"+strings.ReplaceAll(lt.id, ".", "/")+";"
		if !ctor && !factory || m.Body == nil && m.Origin != "mandated" || l.stubs[m] != "" {
			continue // a stubbed maker would make the sample throw the stub in D
		}
		var params []body.JType
		for _, p := range javaParams(m) {
			params = append(params, jtypeOf(p.Type))
		}
		args := [][]body.Value{{}}
		if len(params) > 0 {
			args = validInputs(m, javaParams(m), params, 1, func(pt body.JType) (body.Value, bool) {
				if v, ok := ix.objectSample(pt); ok {
					return v, true
				}
				return ix.exprSample(pt, depth-1)
			})
		}
		if len(args) == 0 || hasNull(args[0], params) {
			continue
		}
		var java, d, classes []string
		types := []string{lt.id}
		ok := true
		for i, a := range args[0] {
			classes = append(classes, body.JavaClassLiteral(params[i]))
			java = append(java, body.JavaArg(a, params[i]))
			text, err := body.DArg(a, params[i])
			if err != nil {
				ok = false
				break
			}
			d = append(d, text)
			types = append(types, ix.exprTypes[a]...)
			if id := sampleType(a); id != "" && params[i].Kind == body.Ref {
				types = append(types, id)
			}
		}
		if !ok {
			continue
		}
		cls := "new Class<?>[] {" + strings.Join(classes, ", ") + "}"
		var javaText, dText string
		switch {
		case inner:
			_, oj, od, _ := body.ParseExpr(outer)
			if oj == "" {
				oj, od = body.JavaArg(outer, body.JType{Kind: body.Ref, Name: lt.outer.id}), ""
			}
			if od == "" {
				var err error
				if od, err = body.DArg(outer, body.JType{Kind: body.Ref, Name: lt.outer.id}); err != nil {
					continue
				}
			}
			javaText = "newInner(" + oj + ", " + strconv.Quote(lt.id) + ", " + cls + prefixedList(java) + ")"
			dText = "(" + od + ").new " + lt.dname + "(" + strings.Join(d, ", ") + ")"
			types = append(types, ix.exprTypes[outer]...)
		case ctor:
			javaText = "newObj(" + strconv.Quote(lt.id) + ", " + cls + prefixedList(java) + ")"
			dText = "new " + spelled + "(" + strings.Join(d, ", ") + ")"
		default:
			javaText = "callStatic(" + strconv.Quote(lt.id) + ", " + strconv.Quote(m.Name) + ", " + cls +
				prefixedList(java) + ")"
			dText = spelled + "." + dNameOf(m) + "(" + strings.Join(d, ", ") + ")"
		}
		v := ix.withTypes(body.ExprValue(lt.id, javaText, dText), types...)
		if v != "" && (best == nil || len(params) < best.count) {
			best = &made{v, len(params)}
		}
	}
	if best == nil {
		return ""
	}
	return best.v
}

// hasNull reports whether an argument list passes a null reference (an object sample that couldn't be built).
func hasNull(args []body.Value, params []body.JType) bool {
	for i, a := range args {
		if a == "null" && params[i].Kind == body.Ref {
			return true
		}
	}
	return false
}

func prefixedList(items []string) string {
	if len(items) == 0 {
		return ""
	}
	return ", " + strings.Join(items, ", ")
}

// withTypes records the types an object sample's D expression names (for the replay's imports).
func (ix *oracleIndex) withTypes(v body.Value, types ...string) body.Value {
	if v != "" {
		seen := map[string]bool{}
		for _, t := range types {
			if !seen[t] {
				seen[t] = true
				ix.exprTypes[v] = append(ix.exprTypes[v], t)
			}
		}
	}
	return v
}

// declaredSample is a declared value sample (oracle.json "library" valueSamples) as an object sample.
func (ix *oracleIndex) declaredSample(row tables.ValueSample) body.Value {
	from := row.From
	if from == "" {
		from = row.Type
	}
	lt := ix.l.types[from]
	if lt == nil || lt.lang != "" || lt.refused != "" {
		return ""
	}
	// the member must be compiled: a declared field, or a method with a body of its own (not a stub)
	n := ix.l.calls.nodes[lt.id]
	found := false
	for _, m := range membersOf(n) {
		switch {
		case row.Static != "" && m.K == "Field" && m.Name == row.Static && m.C != "":
			// a static field the compiled tree declares: a compile-time constant (an object constant such as
			// Locale.ROOT is a pending field, B45, which the replay couldn't name)
			found = true
		case row.Call != "" && m.K == "Method" && m.Name == row.Call && len(javaParams(m)) == len(row.Args) &&
			m.Body != nil && m.Body.K == "Block" && m.Body.Kind == "" && ix.l.stubs[m] == "":
			found = true
		}
	}
	if !found {
		return ""
	}
	spelled, _ := ix.l.calls.spelled(lt)
	if row.Static != "" {
		return ix.withTypes(body.ExprValue(row.Type, "getStatic("+strconv.Quote(from)+", "+strconv.Quote(row.Static)+")",
			spelled+"."+body.DName(row.Static)), from)
	}
	var classes, java, d []string
	for _, a := range row.Args {
		if _, err := strconv.Atoi(a); err == nil {
			classes, java, d = append(classes, "int.class"), append(java, a), append(d, a)
			continue
		}
		classes, java, d = append(classes, "String.class"), append(java, strconv.Quote(a)), append(d, strconv.Quote(a))
	}
	return ix.withTypes(body.ExprValue(row.Type, "callStatic("+strconv.Quote(from)+", "+strconv.Quote(row.Call)+
		", new Class<?>[] {"+strings.Join(classes, ", ")+"}"+prefixedList(java)+")",
		spelled+"."+body.DName(row.Call)+"("+strings.Join(d, ", ")+")"), from)
}

func membersOf(n *ir.Node) []*ir.Node {
	if n == nil {
		return nil
	}
	return n.Members
}
