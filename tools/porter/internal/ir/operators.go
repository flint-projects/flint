// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"strconv"
	"strings"
)

// OperatorsName is the operators pass's name.
const OperatorsName = "operators"

// OperatorsPass is L9 (compiler-ir.md 2.1): literals (B2, through the one literal printer), arithmetic (B4), the
// comparison, equality and logical operators (B5, with B32's slice null test and R23's isNull), the conditional
// (B6), assignment (B9), shifts (B13), the bitwise operators (B17), string concatenation (B19) and division by a
// variable (B20). javac's operation type (opType) decides each operator; no promotion is computed again.
var OperatorsPass = &Pass{Name: OperatorsName, Version: 1, Stage: StageJL, Needs: []string{"fir", "convert"},
	Gives: []string{"operators"}, After: []string{ConvertName}, Run: func(s *State) error {
		decls := s.decls()
		eachCode(s.Corpus, func(cd code) { operatorsCode(cd, decls) })
		return nil
	}}

func operatorsCode(cd code, decls Decls) {
	statementLevel := map[*Node]bool{}
	for _, root := range codeRoots(cd.member) {
		Walk(*root, "", func(_ string, n *Node) bool {
			switch n.K {
			case "ExprStmt":
				statementLevel[n.X] = true
			case "For":
				for _, u := range n.Update {
					if u.K != "ExprStmt" {
						statementLevel[u] = true
					}
				}
			}
			return true
		})
	}
	cd.library = libMode(decls) // ADR-038 decision 2: Object is the compiled root class, compared with `is`
	o := &operators{cd: cd, decls: decls, statementLevel: statementLevel}
	if cd.library {
		o.ownTarget = ownTargets(cd) // the whole-library compile; the hand pipeline keeps B9's statement-level form
	}
	lowerExprs(cd, OperatorsName, func(_ code, n *Node) *Node { return o.expr(n) })
}

type operators struct {
	cd             code
	decls          Decls
	statementLevel map[*Node]bool // the assignments and updates a statement holds directly
	// ownTarget are the assignments and ++/-- inside an expression whose target is a local the statement's
	// expression names nowhere else: Java's left-to-right order and D's can't disagree about it (B9)
	ownTarget map[*Node]bool
}

// ownTargets finds B9's in-expression assignments and updates of a local named once in its statement's expression
// (`while ((n = in.read(buf)) > 0)`, `buf[count++] = b` with a local count), and CL89's of a field of this object
// named once in an expression that calls nothing (`buf[count++] = b` with a field count): no other operand reads it,
// and no callee can, so Java's left-to-right order and D's can't disagree about it.
func ownTargets(cd code) map[*Node]bool {
	out := map[*Node]bool{}
	thisField := func(x *Node) bool {
		return x != nil && x.K == "GetField" && x.Sym != "" && x.Recv != nil && x.Recv.K == "This" && x.Recv.Depth == 0
	}
	key := func(x *Node) string {
		switch {
		case x == nil:
		case x.K == "Local" && x.Local != "":
			return "L" + x.Local
		case (x.K == "GetField" || x.K == "GetStatic") && x.Sym != "":
			return "F" + x.Sym
		}
		return ""
	}
	expression := func(root *Node) {
		if root == nil || stmtNodeKinds[root.K] {
			return
		}
		uses := map[string]int{}
		var writes []*Node
		calls := false // a call, a constructor, a lambda or an object's string conversion, which may read a field
		Walk(root, "", func(_ string, n *Node) bool {
			switch n.K {
			case "Lambda", "MethodRef":
				calls = true
				return false
			case "Type", "LocalClass":
				return false
			case "Call", "New", "CtorCall":
				calls = true
			case "Concat":
				for _, x := range n.Args {
					calls = calls || classType(x.T)
				}
			case "Local", "GetField", "GetStatic":
				if k := key(n); k != "" {
					uses[k]++
				}
			case "Assign", "CompoundAssign":
				if n != root && n.Lhs != nil && (n.Lhs.K == "Local" || thisField(n.Lhs)) {
					writes = append(writes, n)
				}
			case "IncDec":
				if n != root && n.X != nil && (n.X.K == "Local" || thisField(n.X)) {
					writes = append(writes, n)
				}
			}
			return true
		})
		for _, w := range writes {
			target := w.Lhs
			if w.K == "IncDec" {
				target = w.X
			}
			// a boolean assignment D would read as a condition (`!(done = test())`) stays refused
			if k := key(target); k != "" && uses[k] == 1 && !(w.K == "Assign" && w.T == "Z") &&
				(target.K == "Local" || !calls) {
				out[w] = true
			}
		}
	}
	for _, root := range codeRoots(cd.member) {
		Walk(*root, "", func(_ string, n *Node) bool {
			if !stmtNodeKinds[n.K] {
				return true
			}
			expression(n.Cond)
			expression(n.X)
			expression(n.Init)
			for _, u := range n.Update {
				expression(u)
			}
			return true
		})
	}
	return out
}

// stmtNodeKinds are FIR's statement kinds.
var stmtNodeKinds = map[string]bool{"Block": true, "Var": true, "ExprStmt": true, "If": true, "While": true,
	"DoWhile": true, "For": true, "ForEach": true, "Labeled": true, "Break": true, "Continue": true, "Return": true,
	"Throw": true, "Yield": true, "Switch": true, "Synchronized": true, "Try": true, "Assert": true, "LocalClass": true,
	"Empty": true}

func (o *operators) refuse(n *Node, r *Refusal) *Node { return refused(n, r, OperatorsName) }

func (o *operators) expr(n *Node) *Node {
	switch n.K {
	case "Lit":
		return o.literal(n)
	case "Unary":
		return o.unary(n)
	case "Binary":
		return o.binary(n)
	case "Concat":
		return o.concat(n)
	case "Cond":
		return o.cond(n)
	case "Assign":
		if !o.statementLevel[n] && !o.ownTarget[n] {
			return o.refuse(n, Defer("B5", "B9", "assignment inside an expression", ""))
		}
		tag(n, "B9")
		return n
	case "CompoundAssign":
		if !o.statementLevel[n] && !o.ownTarget[n] {
			return o.refuse(n, Defer("B5", "B9", "assignment inside an expression", ""))
		}
		return o.compound(n)
	case "IncDec":
		if !o.statementLevel[n] && !o.ownTarget[n] {
			return o.refuse(n, Defer("B5", "B9", "++/-- inside an expression", ""))
		}
		tag(n, "B9")
		if !isNumeric(n.X.T) {
			return o.refuse(n, Refuse(n.Op, "on %s", n.X.T))
		}
		return n
	}
	return n
}

// literal is B2. javac folds a minus sign written before a decimal int or long literal into the literal; the body
// translator reads that as B4's unary minus over a B2 literal, except for int.min and long.min (B2 alone).
func (o *operators) literal(n *Node) *Node {
	tag(n, "B2")
	if n.T == sigString && folded(n) {
		tag(n, "B19") // javac's parser joined `"a" + "b"` into one literal; the translator concatenates them
	}
	if (n.T == "I" || n.T == "J") && strings.HasPrefix(n.C, "-") && n.C != "-2147483648" &&
		n.C != "-9223372036854775808" {
		text := n.C
		if n.T == "J" {
			text += "L"
		}
		if s := span(n); s == len(text) || (n.T == "J" && s == len(text)) {
			tag(n, "B4") // `-1`, `-1L`: a hex literal with the sign bit set (0xFFFFFFFF) is longer
		}
	}
	return n
}

// folded reports whether a string literal's source is longer than the literal itself can be written: javac's parser
// folds a concatenation of string literals into one literal with the concatenation's span. Each UTF-16 unit is
// counted at its shortest Java spelling (an escape for a quote, a backslash or a control character); a literal
// spelled with longer escapes than needed reads as folded too.
func folded(n *Node) bool {
	units, ok := StringUnits(n.C)
	s := span(n)
	if !ok || s < 0 {
		return false
	}
	least := 2
	for _, u := range units {
		switch {
		case u == '"' || u == '\\' || u < 0x20:
			least += 2
		default:
			least++
		}
	}
	return s > least
}

func (o *operators) unary(n *Node) *Node {
	x := n.X
	switch n.Op {
	case "!":
		tag(n, "B5")
		if x.T != "Z" {
			return o.refuse(n, Refuse("!", "on %s", x.T))
		}
		return notNull(n)
	case "-", "+":
		tag(n, "B4")
		if !isNumeric(x.T) {
			return o.refuse(n, Refuse(n.Op, "on %s", x.T))
		}
		if n.Op == "+" {
			tag(x, "B4")
			return keepParens(n, x) // D's unary + is Java's no-op, which the translator drops
		}
		return n
	case "~":
		tag(n, "B17")
		if !isIntegral(x.T) && !(x.K == "Conv" && isIntegral(x.X.T)) {
			return o.refuse(n, Refuse("~", "on %s", x.T))
		}
		return n
	}
	return o.refuse(n, Refuse("unary "+n.Op, ""))
}

// notNull is `!(x !is null)` of a variable, which the translator writes as `x is null`.
func notNull(n *Node) *Node {
	x := n.X
	if x.Parens > 0 {
		var subject *Node
		switch {
		case x.K == "SliceIsNull" && x.Neg:
			subject = x.X
		case x.K == "Is" && x.Neg && x.R.K == "Lit" && x.R.T == sigNull && x.R.Parens == 0:
			subject = x.L
		}
		if subject != nil && simpleText(subject) {
			x.Neg = false
			x.Parens = n.Parens
			x.Rules = append(x.Rules, n.Rules...)
			sortRules(x.Rules)
			return x
		}
	}
	return n
}

// simpleText reports whether an operand prints without a space: a variable the translator writes as one word.
func simpleText(n *Node) bool {
	if n.Parens > 0 {
		return false
	}
	switch n.K {
	case "Local", "GetStatic", "This":
		return true
	case "GetField":
		return n.Recv != nil && n.Recv.K == "This"
	case "Conv":
		return n.DType == "" && simpleText(n.X)
	}
	return false
}

// unconv is an operand under the widening conversions javac wrote for promotion: the type the translator sees.
func unconv(n *Node) *Node {
	for n.K == "Conv" && (n.Kind == "widen" || n.Kind == "unchecked") && n.DType == "" {
		n = n.X
	}
	return n
}

func (o *operators) binary(n *Node) *Node {
	l, r := n.L, n.R
	switch n.Op {
	case "&&", "||":
		tag(n, "B5")
		return n
	case "+", "-", "*", "/", "%":
		return o.arithmetic(n)
	case "<", "<=", ">", ">=":
		tag(n, "B5")
		if !isNumeric(n.OpType) {
			return o.refuse(n, Refuse("comparison", "of %s and %s", l.T, r.T))
		}
		return n
	case "==", "!=":
		tag(n, "B5")
		return o.equality(n)
	case "&", "|", "^":
		tag(n, "B17")
		switch {
		case n.OpType == "Z":
			// Java's boolean &, | and ^ evaluate both sides, as D's do; D types the result int, so it is cast back
			c := &Node{K: "Cast", Kind: "identity", Type: "Z", DType: "bool", X: n, T: "Z", P: n.P,
				Implicit: n.Implicit, Parens: n.Parens}
			n.Parens = 1
			return c
		case isIntegral(n.OpType):
			return n
		}
		return o.refuse(n, Refuse("bitwise operator", "on %s and %s", l.T, r.T))
	case "<<", ">>", ">>>":
		return o.shift(n)
	}
	return o.refuse(n, Refuse("operator "+n.Op, ""))
}

// arithmetic is B4, and B20 for an integer / or % whose divisor isn't a constant other than 0 and -1.
func (o *operators) arithmetic(n *Node) *Node {
	tag(n, "B4")
	if !isNumeric(n.OpType) {
		return o.refuse(n, Refuse("arithmetic", "%s on %s and %s", n.Op, n.L.T, n.R.T))
	}
	if (n.Op == "/" || n.Op == "%") && isIntegral(n.OpType) {
		if v, ok := konst(n.R); !ok || v == 0 || v == -1 {
			return o.division(n, n.Op, n.L, n.R, n.OpType)
		}
	}
	return n
}

// division is B20: Java throws ArithmeticException for a zero divisor and wraps MIN / -1, where D traps on both.
func (o *operators) division(at *Node, op string, l, r *Node, opType string) *Node {
	name := map[string]string{"I/": "idiv", "I%": "irem", "J/": "ldiv", "J%": "lrem"}[opType+op]
	addImport(o.cd.owner, name, helperModule(name))
	call := &Node{K: "DCall", Callee: name, Args: []*Node{l, r}, T: opType, P: at.P, Implicit: at.Implicit}
	call.Rules = append(call.Rules, at.Rules...)
	tag(call, "B20")
	return keepParens(at, call)
}

// shift is B13: Java masks the distance to 5 (int) or 6 (long) bits, D doesn't; a >>> of a narrower operand
// widens it to int first, as Java does.
func (o *operators) shift(n *Node) *Node {
	tag(n, "B13")
	left := unconv(n.L)
	if !isIntegral(left.T) || !isIntegral(unconv(n.R).T) {
		return o.refuse(n, Refuse("shift", "of %s by %s", left.T, n.R.T))
	}
	result := unaryPromote(left.T)
	if n.Op == ">>>" && result == "I" && left.T != "I" {
		n.L = &Node{K: "Cast", Kind: "widen", Type: "I", DType: "int", X: left, T: "I", Implicit: true, Parens: 1}
	}
	n.R = o.distance(n.R, result)
	return n
}

// distance is a shift distance masked as Java masks it.
func (o *operators) distance(r *Node, result string) *Node {
	bits := int64(31)
	if result == "J" {
		bits = 63
	}
	v, ok := konst(r)
	switch {
	case ok && v >= 0 && v <= bits:
		return r
	case ok:
		lit := &Node{K: "Lit", T: "I", C: strconv.FormatInt(v&bits, 10), P: r.P, Implicit: r.Implicit}
		lit.Rules = collectRules(r)
		return lit
	}
	mask := &Node{K: "Lit", T: "I", C: strconv.FormatInt(bits, 10), Implicit: true}
	return &Node{K: "Binary", Op: "&", OpType: unaryPromote(unconv(r).T), L: r, R: mask, T: unaryPromote(unconv(r).T),
		Implicit: true, Parens: 1}
}

// collectRules are the rules of a subtree, which a folded replacement keeps.
func collectRules(n *Node) []string {
	var out []string
	Walk(n, "", func(_ string, c *Node) bool {
		for _, r := range c.Rules {
			if !contains(out, r) {
				out = append(out, r)
			}
		}
		return true
	})
	sortRules(out)
	return out
}

// dkind is the D shape of an operand: prim, string, array, null, any (R23) or ref.
func (o *operators) dkind(n *Node) string {
	n = unconv(n)
	switch {
	case isPrim(n.T):
		return "prim"
	case n.T == sigString:
		return "string"
	case isArray(n.T):
		return "array"
	case n.T == sigNull:
		return "null"
	case isAny(o.cd, o.decls, n):
		return "any"
	}
	return "ref"
}

// equality is B5's == and !=: numbers and booleans as written; B32's `is null` on a String or array slice (R26);
// R23's isNull() on Any; identity (`is`) on class references.
func (o *operators) equality(n *Node) *Node {
	l, r := n.L, n.R
	lk, rk := o.dkind(l), o.dkind(r)
	neg := n.Op == "!="
	switch {
	case isPrim(n.OpType):
		return n
	case (lk == "string" || lk == "array") && rk == "null", (rk == "string" || rk == "array") && lk == "null":
		x := l
		if lk == "null" {
			x = r
		}
		addAdapted(o.cd, "R26")
		out := &Node{K: "SliceIsNull", X: x, Neg: neg, T: "Z", P: n.P, Implicit: n.Implicit, Parens: n.Parens}
		out.Rules = append(append(out.Rules, n.Rules...), collectRules(other(l, r, x))...) // the null's B2
		tag(out, "B32")
		return out
	case lk == "any" && rk == "null", rk == "any" && lk == "null":
		x := l
		if lk == "null" {
			x = r
		}
		out := &Node{K: "AnyIsNull", X: x, Neg: neg, T: "Z", P: n.P, Implicit: n.Implicit, Parens: n.Parens}
		out.Rules = append(append(out.Rules, n.Rules...), collectRules(other(l, r, x))...)
		sortRules(out.Rules)
		return out
	case lk == "any" || rk == "any":
		return o.refuse(n, Refuse("R23 Any comparison", "%s %s %s", l.T, n.Op, r.T))
	case (lk == "ref" || lk == "null") && (rk == "ref" || rk == "null"):
		if lk == "null" && rk == "null" {
			return o.refuse(n, Refuse("null == null", ""))
		}
		for _, side := range []*Node{l, r} {
			if boxes[side.T] != "" {
				return o.refuse(n, Refuse("identity of boxed values", "%s (B35 boxes into a D value)", side.T))
			}
		}
		for i, side := range []*Node{l, r} {
			other := []string{rk, lk}[i]
			if other == "null" && o.decls.ValueType(side.T) {
				return o.refuse(n, Refuse("null test of a D value type", "%s", side.T))
			}
		}
		if o.cd.library && lk == "ref" && rk == "ref" && genericIdentity(l.T, r.T) {
			// ADR-038 (a wildcard's Object instance): Java compares any two castable references, D only references
			// one of which converts to the other, and Collection<?>'s Collection!(Object_) and a view implementing
			// Collection!E don't (ConcurrentHashMap.CollectionView#containsAll's c != this); both sides go to the
			// root class, an interface or type variable by D's dynamic cast, which keeps the identity
			l, r = toObject(o.cd, o.decls, l, OperatorsName), toObject(o.cd, o.decls, r, OperatorsName)
			if l.K == "Refused" || r.K == "Refused" {
				return o.refuse(n, Refuse("equality", "%s %s %s: no conversion to the root class", n.L.T, n.Op, n.R.T))
			}
		}
		out := &Node{K: "Is", L: l, R: r, Neg: neg, T: "Z", P: n.P, Implicit: n.Implicit, Parens: n.Parens}
		out.Rules = append(out.Rules, n.Rules...)
		return out
	}
	return o.refuse(n, Refuse("equality", "%s %s %s", l.T, n.Op, r.T))
}

// other is the operand of l and r that isn't x.
func other(l, r, x *Node) *Node {
	if x == l {
		return r
	}
	return l
}

// addAdapted records a mapping rule whose documented difference the member carries (I11): its row cites it.
func addAdapted(cd code, rule string) {
	if cd.member.K == "Method" && !contains(cd.member.Rules, rule) {
		cd.member.Rules = append(cd.member.Rules, rule)
		sortRules(cd.member.Rules)
	}
}

// concat is B19. javac's chain is one Concat; the translator concatenates left to right, two operands at a time,
// so the chain becomes left-nested Cats. Two adjacent literals are one D literal (JLS 15.29), and a chain javac
// folded from literals alone is its constant. An operand that isn't a String needs a string conversion rule.
func (o *operators) concat(n *Node) *Node {
	var operands []*Node
	for _, a := range n.Args {
		if a.K == "Conv" && a.Kind == "string" {
			x := a.X
			switch {
			case x.T == sigString:
				a = keepParens(a, x)
			case o.cd.library && isPrim(x.T):
				a = o.stringOf(a, x)
			default:
				return o.refuse(a, Refuse("string conversion", "of %s (String.valueOf's rules, a B4 follow-up)", x.T))
			}
		} else if a.T != sigString {
			return o.refuse(a, Refuse("string conversion", "of %s", a.T))
		}
		operands = append(operands, a)
	}
	if n.C != "" {
		allLiterals := true
		for _, a := range operands {
			if a.K != "Lit" {
				allLiterals = false
			}
		}
		if allLiterals {
			lit := &Node{K: "Lit", T: sigString, C: n.C, P: n.P, Implicit: n.Implicit, Parens: n.Parens}
			lit.Rules = collectRules(n)
			tag(lit, "B19")
			return lit
		}
	}
	acc := operands[0]
	for _, next := range operands[1:] {
		if acc.K == "Lit" && next.K == "Lit" && acc.Parens == 0 && next.Parens == 0 && acc.T == sigString &&
			next.T == sigString {
			lit := &Node{K: "Lit", T: sigString, C: joinStrings(acc.C, next.C), P: acc.P, Implicit: true}
			lit.Rules = append(collectRules(acc), next.Rules...)
			tag(lit, "B19")
			acc = lit
			continue
		}
		cat := &Node{K: "Cat", Args: []*Node{acc, next}, T: sigString, Implicit: true}
		tag(cat, "B19")
		acc = cat
	}
	if acc.K == "Cat" {
		acc.P, acc.Implicit = n.P, n.Implicit
	}
	return keepParens(n, acc)
}

// joinStrings concatenates two string constants in FIR's s: text.
func joinStrings(a, b string) string {
	ua, ub := strings.TrimPrefix(a, "s:"), strings.TrimPrefix(b, "s:")
	switch {
	case ua == "":
		return "s:" + ub
	case ub == "":
		return "s:" + ua
	}
	return "s:" + ua + " " + ub
}

// cond is B6. javac converts each branch to the conditional's type (JLS 15.25); a branch it widens or narrows is
// cast, as the translator writes it.
func (o *operators) cond(n *Node) *Node {
	tag(n, "B6")
	if n.Cond.T != "Z" {
		return o.refuse(n, Refuse("condition", "not boolean"))
	}
	for _, b := range []**Node{&n.Then, &n.Else} {
		br := *b
		switch {
		case br.K == "Conv" && br.Kind == "widen" && isPrim(br.T):
			br.DType = primD(br.T)
		case br.K == "Conv" && br.Kind == "narrow":
		case br.T == n.T && br.K == "DNew" && o.cd.library && classType(n.T) && contains(br.Rules, "B50"):
			// a lambda's class (B50) is a D class of its own: both arms of the conditional are typed as Java's
			// interface (ADR-038: their D common base would be the root class)
			id, imps, r := o.decls.TypeD(o.cd.owner, o.cd.member, n.T)
			if r != nil {
				return o.refuse(n, r)
			}
			for _, imp := range imps {
				addImportEntry(o.cd.owner, imp)
			}
			*b = &Node{K: "DynCast", Type: n.T, DType: id, X: br, T: n.T, P: br.P, Implicit: true, By: OperatorsName}
			tag(*b, "B50")
		case br.T == n.T || br.T == sigNull:
		case o.cd.library && classType(br.T) && classType(n.T) && !strings.Contains(br.T, "<") &&
			!strings.Contains(n.T, "<"):
			// CL93: arms of two classes (`fair ? new FairSync() : new NonfairSync()`) are typed as javac's result
			// type, a supertype of both: D's ?: finds no common type for siblings
			id, imps, r := o.decls.TypeD(o.cd.owner, o.cd.member, n.T)
			if r != nil {
				return o.refuse(n, r)
			}
			for _, imp := range imps {
				addImportEntry(o.cd.owner, imp)
			}
			*b = &Node{K: "DynCast", Type: n.T, DType: id, X: br, T: n.T, P: br.P, Implicit: true, By: OperatorsName}
		case isPrim(n.T) || !classType(br.T):
			return o.refuse(n, Refuse("conditional", "of %s and %s", n.Then.T, n.Else.T))
		default:
			return o.refuse(n, Refuse("conditional", "of %s and %s", n.Then.T, n.Else.T))
		}
	}
	return n
}

// compound is B9's compound assignment, with B4, B13, B14, B17, B19 and B20 by its operator. D narrows a compound
// assignment's result as Java does, so javac's narrowing back is implicit; a floating value into an integral
// variable saturates through B14's helper, and an integer / or % by a variable is B20's helper.
func (o *operators) compound(n *Node) *Node {
	tag(n, "B9")
	lhs, r := n.Lhs, n.Rhs
	n.Conv = nil
	switch n.Op {
	case "+":
		if n.OpType == sigString {
			tag(n, "B19")
			rr := r
			if rr.K == "Conv" && rr.Kind == "string" {
				if rr.X.T != sigString {
					return o.refuse(rr, Refuse("string conversion", "of %s", rr.X.T))
				}
				rr = keepParens(rr, rr.X)
				n.Rhs = rr
			} else if rr.T != sigString {
				return o.refuse(rr, Refuse("string conversion", "of %s", rr.T))
			}
			n.Op = "~"
			return n
		}
		fallthrough
	case "-", "*", "/", "%":
		tag(n, "B4")
		if !isNumeric(n.OpType) {
			return o.refuse(n, Refuse("arithmetic", "%s on %s and %s", n.Op, lhs.T, r.T))
		}
		if (n.Op == "/" || n.Op == "%") && isIntegral(n.OpType) {
			if v, ok := konst(r); !ok || v == 0 || v == -1 {
				// x op= y is x = (T) idiv(x, y)
				call := o.division(&Node{K: "Binary", Implicit: true}, n.Op, implicitCopy(lhs), r, n.OpType)
				var value *Node = call
				if lhs.T != n.OpType {
					value = &Node{K: "Cast", Kind: "narrow", Type: lhs.T, DType: primD(lhs.T), X: call, T: lhs.T,
						Implicit: true}
				}
				out := &Node{K: "Assign", Lhs: lhs, Rhs: value, T: lhs.T, P: n.P, Implicit: n.Implicit}
				out.Rules = append(out.Rules, n.Rules...)
				return out
			}
		}
	case "&", "|", "^":
		tag(n, "B17")
		if !(lhs.T == "Z" && unconv(r).T == "Z") && (!isIntegral(lhs.T) || !isIntegral(unconv(r).T)) {
			return o.refuse(n, Refuse("compound "+n.Op+"=", "on %s and %s", lhs.T, r.T))
		}
	case "<<", ">>", ">>>":
		tag(n, "B13")
		if !isIntegral(lhs.T) || !isIntegral(unconv(r).T) {
			return o.refuse(n, Refuse("shift", "of %s by %s", lhs.T, r.T))
		}
		if n.Op == ">>>" && lhs.T != "I" && lhs.T != "J" {
			return o.refuse(n, Refuse("compound >>>", "on %s", lhs.T))
		}
		n.Rhs = o.distance(r, unaryPromote(lhs.T))
		return n
	}
	if !isNumeric(lhs.T) && lhs.T != "Z" {
		return o.refuse(n, Refuse("compound "+n.Op+"=", "on %s", lhs.T))
	}
	if isIntegral(lhs.T) && isFloating(n.OpType) {
		// JLS 15.26.2: x op= f is x = (T) (x op f), the cast saturating (B14)
		tag(n, "B14")
		wide, to := "d2i", "I"
		if lhs.T == "J" {
			wide, to = "d2l", "J"
		}
		addImport(o.cd.owner, wide, helperModule(wide))
		op := &Node{K: "Binary", Op: n.Op, OpType: n.OpType, L: implicitCopy(lhs), R: r, T: n.OpType, Implicit: true}
		var value *Node = &Node{K: "DCall", Callee: wide, Args: []*Node{op}, T: to, Implicit: true}
		if lhs.T != to {
			value = &Node{K: "Cast", Kind: "narrow", Type: lhs.T, DType: primD(lhs.T), X: value, T: lhs.T,
				Implicit: true}
		}
		out := &Node{K: "Assign", Lhs: lhs, Rhs: value, T: lhs.T, P: n.P, Implicit: n.Implicit}
		out.Rules = append(out.Rules, n.Rules...)
		return out
	}
	return n
}

// genericIdentity reports whether two reference operands of == may be D types neither of which converts to the other:
// different Java types, one of them parameterized or a type variable (D's instances of one template are unrelated).
func genericIdentity(l, r string) bool {
	generic := func(sig string) bool { return strings.Contains(sig, "<") || strings.HasPrefix(sig, "T") }
	return l != r && (generic(l) || generic(r))
}

// LibraryStringModule is the whole-library compile's string conversion helper module: compile-library maps it onto
// its own runtime (<prefix>.internal.strings), the hand library has none.
const LibraryStringModule = "flint.java.internal.strings"

// LibraryFloatingString is the runtime's Float/Double.toString, a template naming flint:serde through imported!
// (C13), apart from javaString so a closure check can tell a floating-point conversion from the rest (C13b).
const LibraryFloatingString = "javaFloatingString"

// stringOf is JLS 5.1.11's string conversion of a primitive in the whole-library compile: String.valueOf's rules
// through the compiled tree's javaString (Integer/Long.toString's decimal, "true"/"false", a char's UTF-8 with
// R14's U+FFFD for a lone surrogate, Float/Double.toString's shortest form). A byte or short widens to int first, so
// D's overloads never take it for a char.
func (o *operators) stringOf(at, x *Node) *Node {
	arg := x
	switch x.T {
	case "B", "S":
		arg = &Node{K: "Cast", Kind: "widen", Type: "I", DType: "int", X: x, T: "I", Implicit: true}
	case "C":
		addAdapted(o.cd, "R14")
	}
	fn := "javaString"
	if x.T == "F" || x.T == "D" {
		fn = LibraryFloatingString // C13b: its own name, the one conversion that reads flint:serde (lazily)
	}
	addImport(o.cd.owner, fn, LibraryStringModule)
	call := &Node{K: "DCall", Callee: fn, Args: []*Node{arg}, T: sigString, P: at.P, Implicit: true}
	call.Rules = append(call.Rules, at.Rules...)
	tag(call, "B19")
	return keepParens(at, call)
}
