// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

import (
	"sort"
	"strings"
)

// Param is one formal parameter of the translated member.
type Param struct {
	Name string // Java's name
	D    string // D's name (R19)
	Type JType
}

// Member is what the porter tells the translator about the member whose body it translates.
type Member struct {
	Params  []Param
	Returns JType // TVoid for void and constructors
	Static  bool
	Ctor    bool
	This    string // the class's type id
}

// Result is a translated body.
type Result struct {
	Lines []string // the D statements, indented one level below the function's braces
	Rules []string // the rule IDs the body used, sorted
	Attrs Attrs    // what the body's own forms and its callees allow
	Refs  []string // the class's own members it uses (element ids), sorted
	// Adapted are the mapping rules (R26) whose documented difference the body carries: its row cites them.
	Adapted []string
	// Receiver reports whether the body reads its object's state (this, an instance field or instance method).
	Receiver bool
}

// AttrText is the attribute suffix for a declaration: "pure nothrow @nogc" or a subset, possibly "".
func (a Attrs) AttrText() string {
	var parts []string
	if a.Pure {
		parts = append(parts, "pure")
	}
	if a.Nothrow {
		parts = append(parts, "nothrow")
	}
	if a.NoGC {
		parts = append(parts, "@nogc")
	}
	return strings.Join(parts, " ")
}

// Meet is the attributes both allow.
func (a Attrs) Meet(b Attrs) Attrs {
	return Attrs{a.Pure && b.Pure, a.Nothrow && b.Nothrow, a.NoGC && b.NoGC}
}

type local struct {
	d    string
	t    JType
	java string
}

type translator struct {
	env      Env
	member   Member
	lines    []string
	depth    int
	scopes   []map[string]*local
	used     map[string]bool // D local names in use in the whole body (D forbids shadowing)
	rules    map[string]bool
	attrs    Attrs
	refs     map[string]bool
	adapted  map[string]bool
	loops    int
	receiver bool
	breaks   int // switch nesting, where a bare break leaves the switch
}

// Translate translates one body. A *Refusal names the first form without a rule.
func Translate(env Env, ast *Node, m Member) (res *Result, err error) {
	defer func() {
		if r := recover(); r != nil {
			if ref, ok := r.(*Refusal); ok {
				res, err = nil, ref
				return
			}
			panic(r)
		}
	}()
	t := &translator{env: env, member: m, depth: 0, rules: map[string]bool{}, attrs: All, refs: map[string]bool{},
		used: map[string]bool{}, adapted: map[string]bool{}}
	t.push()
	for _, p := range m.Params {
		t.scopes[0][p.Name] = &local{d: p.D, t: p.Type, java: p.Name}
		t.used[p.D] = true
	}
	if ast == nil || (ast.K != "block" && ast.K != "constructor_body") {
		refuse("body", "no block")
	}
	t.block(ast, false)
	res = &Result{Lines: t.lines, Attrs: t.attrs, Receiver: t.receiver}
	for r := range t.rules {
		res.Rules = append(res.Rules, r)
	}
	sort.Slice(res.Rules, func(i, j int) bool { return ruleLess(res.Rules[i], res.Rules[j]) })
	for r := range t.refs {
		res.Refs = append(res.Refs, r)
	}
	sort.Strings(res.Refs)
	for r := range t.adapted {
		res.Adapted = append(res.Adapted, r)
	}
	sort.Strings(res.Adapted)
	return res, nil
}

func ruleLess(a, b string) bool {
	if len(a) != len(b) {
		return len(a) < len(b)
	}
	return a < b
}

func (t *translator) use(rules ...string) {
	for _, r := range rules {
		t.rules[r] = true
	}
}

func (t *translator) emit(line string) {
	t.lines = append(t.lines, strings.Repeat("    ", t.depth)+line)
}

func (t *translator) push() { t.scopes = append(t.scopes, map[string]*local{}) }
func (t *translator) pop()  { t.scopes = t.scopes[:len(t.scopes)-1] }

func (t *translator) lookup(name string) *local {
	for i := len(t.scopes) - 1; i >= 0; i-- {
		if l, ok := t.scopes[i][name]; ok {
			return l
		}
	}
	return nil
}

// ---- statements ----

// block translates a block's statements; braces says whether to write them (a nested block statement).
func (t *translator) block(n *Node, braces bool) {
	if braces {
		t.emit("{")
		t.depth++
	}
	t.push()
	for _, s := range n.Kids() {
		t.statement(s)
	}
	t.pop()
	if braces {
		t.depth--
		t.emit("}")
	}
}

// nested writes the body of an if, loop or else: a block keeps its braces, a single statement is indented.
func (t *translator) nested(n *Node) {
	if n.K == "block" {
		t.block(n, true)
		return
	}
	t.depth++
	t.push()
	t.statement(n)
	t.pop()
	t.depth--
}

func (t *translator) statement(n *Node) {
	switch n.K {
	case "block":
		t.block(n, true)
	case ";":
	case "return_statement":
		t.use(B1)
		kids := n.Kids()
		if len(kids) == 0 {
			if t.member.Returns.Kind != Void {
				refuse("return", "bare return in a value method")
			}
			t.emit("return;")
			return
		}
		if t.member.Returns.Kind == Void {
			refuse("return", "a value returned from a void member")
		}
		t.emit("return " + t.convert(kids[0], t.member.Returns, "return") + ";")
	case "local_variable_declaration":
		t.local(n)
	case "expression_statement":
		t.expressionStatement(n.Kids()[0])
	case "if_statement":
		if t.nullGuard(n) {
			return
		}
		t.use(B7)
		t.emit("if (" + t.condition(n.Field("condition")) + ")")
		t.nested(n.Field("consequence"))
		if alt := n.Field("alternative"); alt != nil {
			if alt.K == "if_statement" {
				// else if: D lays it out on one line as Java does
				before := len(t.lines)
				t.statement(alt)
				if len(t.lines) > before { // a dropped R26 guard leaves no else branch
					first := strings.TrimLeft(t.lines[before], " ")
					t.lines[before] = strings.Repeat("    ", t.depth) + "else " + first
				}
				return
			}
			t.emit("else")
			t.nested(alt)
		}
	case "while_statement":
		t.use(B10)
		t.emit("while (" + t.condition(n.Field("condition")) + ")")
		t.loop(n.Field("body"))
	case "do_statement":
		t.use(B10)
		t.emit("do")
		body := n.Field("body")
		if body.K != "block" {
			refuse("do", "a do body that is not a block")
		}
		t.loops++
		t.block(body, true)
		t.loops--
		t.emit("while (" + t.condition(n.Field("condition")) + ");")
	case "for_statement":
		t.forStatement(n)
	case "break_statement":
		if len(n.Kids()) > 0 {
			refuse("labeled break", "")
		}
		if t.loops == 0 && t.breaks == 0 {
			refuse("break", "outside a loop or switch")
		}
		t.use(B10)
		t.emit("break;")
	case "continue_statement":
		if len(n.Kids()) > 0 {
			refuse("labeled continue", "")
		}
		if t.loops == 0 {
			refuse("continue", "outside a loop")
		}
		t.use(B10)
		t.emit("continue;")
	case "throw_statement":
		t.throw(n.Kids()[0])
	case "assert_statement":
		t.use(B16) // Java's assertions are off unless the JVM runs with -ea
	case "switch_expression":
		t.switchStatement(n)
	default:
		refuse("statement "+n.K, "")
	}
}

func (t *translator) loop(body *Node) {
	t.loops++
	saved := t.breaks
	t.breaks = 0
	t.nested(body)
	t.breaks = saved
	t.loops--
}

func (t *translator) condition(n *Node) string {
	if n.K == "parenthesized_expression" {
		n = n.Kids()[0]
	}
	e := t.expr(n)
	if !e.t.Bool() {
		refuse("condition", "not boolean: %s", e.t)
	}
	return e.text
}

// declare names a new local, refusing a D shadowing conflict.
func (t *translator) declare(java string, jt JType) *local {
	d := dName(java)
	for _, scope := range t.scopes {
		for _, l := range scope {
			if l.d == d {
				refuse("local shadowing", "%s shadows a visible local (D forbids it)", java)
			}
		}
	}
	t.used[d] = true
	l := &local{d: d, t: jt, java: java}
	t.scopes[len(t.scopes)-1][java] = l
	return l
}

func (t *translator) local(n *Node) {
	t.use(B8)
	if mods := firstKind(n, "modifiers"); mods != nil {
		for _, c := range mods.C {
			if c.Named() && !noEffect(c) {
				refuse("local annotation", "%s", c.Text())
			}
		}
	}
	typeNode := n.Field("type")
	var jt JType
	inferred := typeNode.Text() == "var"
	if !inferred {
		var err error
		jt, err = t.env.Type(typeNode.Text())
		must(err)
	}
	for _, d := range n.Fields("declarator") {
		if d.Field("dimensions") != nil {
			refuse("C-style array declarator", "")
		}
		name := d.Field("name").Text()
		value := d.Field("value")
		vt := jt
		var init string
		if value != nil {
			if value.K == "array_initializer" {
				refuse("array initializer", "")
			}
			if inferred {
				e := t.expr(value)
				if e.t.Kind == Null || e.t.Kind == Void {
					refuse("var", "of %s", e.t)
				}
				vt, init = e.t, e.text
			} else {
				init = t.convert(value, jt, "assignment")
			}
		} else if inferred {
			refuse("var", "without an initializer")
		}
		dt, err := t.env.D(vt)
		must(err)
		l := t.declare(name, vt)
		if value != nil {
			t.emit(dt + " " + l.d + " = " + init + ";")
		} else {
			t.emit(dt + " " + l.d + ";")
		}
	}
}

func (t *translator) forStatement(n *Node) {
	t.use(B10)
	t.push()
	var init []string
	for _, i := range n.Fields("init") {
		if i.K == "local_variable_declaration" {
			before := len(t.lines)
			t.local(i)
			for _, l := range t.lines[before:] {
				init = append(init, strings.TrimSuffix(strings.TrimSpace(l), ";"))
			}
			t.lines = t.lines[:before]
		} else {
			init = append(init, t.sideEffect(i))
		}
	}
	if len(init) > 1 {
		// D's for takes one declaration or expression; several declarations of one type join by commas
		refuse("for with several initializers", "")
	}
	cond := ""
	if c := n.Field("condition"); c != nil {
		e := t.expr(c)
		if !e.t.Bool() {
			refuse("condition", "not boolean")
		}
		cond = e.text
	}
	var updates []string
	for _, u := range n.Fields("update") {
		updates = append(updates, t.sideEffect(u))
	}
	head := "for ("
	if len(init) == 1 {
		head += init[0]
	}
	head += "; " + cond + "; " + strings.Join(updates, ", ") + ")"
	t.emit(strings.Replace(head, "; ; ", ";; ", 1))
	t.loop(n.Field("body"))
	t.pop()
}

func (t *translator) expressionStatement(e *Node) {
	if v, ok := t.requireNonNull(e); ok {
		_ = v
		return
	}
	if e.K == "assignment_expression" && e.Field("operator").K == "=" {
		if v, ok := t.requireNonNull(e.Field("right")); ok {
			t.use(B9)
			left := t.target(e.Field("left"))
			t.emit(left.text + " = " + t.coerce(v, left.t, "assignment") + ";")
			return
		}
	}
	t.emit(t.sideEffect(e) + ";")
}

// requireNonNull is B18's statement form: `Objects.requireNonNull(x)` or `(x, message)` of a local or parameter.
// A class reference is checked and NullPointerException thrown as Java does (R8); a D string or array cannot be null
// distinctly from empty, so the check goes and the row cites R26. It returns x.
func (t *translator) requireNonNull(n *Node) (expr, bool) {
	if n.K != "method_invocation" || n.Field("name").Text() != "requireNonNull" {
		return expr{}, false
	}
	object := n.Field("object")
	if object == nil || t.lookup(dotted(object)) != nil {
		return expr{}, false
	}
	if typeID, ok := t.env.TypeName(dotted(object)); !ok || typeID != "java.util.Objects" {
		return expr{}, false
	}
	args := n.Field("arguments").Kids()
	if len(args) < 1 || len(args) > 2 || args[0].K != "identifier" || t.lookup(args[0].Text()) == nil {
		return expr{}, false
	}
	t.use(B18)
	x := t.expr(args[0])
	var message []*Node
	if len(args) == 2 {
		m := t.expr(args[1])
		if m.t.Kind != Str || args[1].K != "string_literal" {
			refuse("requireNonNull message", "not a string literal")
		}
		message = args[1:]
	}
	t.nullCheck(x, message)
	return x, true
}

// nullCheck throws NullPointerException(message...) when a class reference is null (R8); strings and arrays are
// R26's (no check).
func (t *translator) nullCheck(x expr, message []*Node) {
	switch x.t.Kind {
	case Str, Array:
		t.adapted["R26"] = true
		return
	case Ref:
	default:
		refuse("null check", "of %s", x.t)
	}
	callees, err := t.env.Constructors("java.lang.NullPointerException")
	must(err)
	var args []expr
	for _, m := range message {
		args = append(args, t.expr(m))
	}
	c := t.choose("new NullPointerException", callees, args)
	if c.Unmapped != "" {
		refuse("unmapped constructor", "%s", c.Unmapped)
	}
	texts := make([]string, len(args))
	for i, a := range args {
		texts[i] = t.coerce(a, c.Params[i], "argument")
	}
	t.attrs.Nothrow, t.attrs.NoGC = false, false
	t.attrs = t.attrs.Meet(c.Attrs.orThrowing())
	t.emit("if (" + x.text + " is null)")
	t.depth++
	t.emit("throw new " + c.D + "(" + strings.Join(texts, ", ") + ");")
	t.depth--
}

// nullGuard is B18's if form: `if (x == null) throw new NullPointerException(...);` of a string or array local or
// parameter, which R26 drops (a null D slice is empty); a class reference keeps the statement as written.
func (t *translator) nullGuard(n *Node) bool {
	if n.Field("alternative") != nil {
		return false
	}
	cond := n.Field("condition")
	if cond.K == "parenthesized_expression" {
		cond = cond.Kids()[0]
	}
	if cond.K != "binary_expression" || cond.Field("operator").K != "==" {
		return false
	}
	l, r := cond.Field("left"), cond.Field("right")
	if r.K != "null_literal" || l.K != "identifier" || t.lookup(l.Text()) == nil {
		return false
	}
	x := t.lookup(l.Text())
	if x.t.Kind != Str && x.t.Kind != Array {
		return false
	}
	body := n.Field("consequence")
	if body.K == "block" && len(body.Kids()) == 1 {
		body = body.Kids()[0]
	}
	if body.K != "throw_statement" {
		return false
	}
	thrown := body.Kids()[0]
	if thrown.K != "object_creation_expression" || thrown.Field("type").Text() != "NullPointerException" {
		return false
	}
	for _, a := range thrown.Field("arguments").Kids() {
		if a.K != "string_literal" {
			return false
		}
	}
	t.use(B18)
	t.adapted["R26"] = true
	return true
}

// sideEffect translates an expression used for its effect: an assignment, an update or a call.
func (t *translator) sideEffect(e *Node) string {
	switch e.K {
	case "assignment_expression":
		return t.assignment(e).text
	case "update_expression":
		return t.update(e).text
	case "method_invocation":
		return t.call(e).text
	case "object_creation_expression":
		refuse("new as a statement", "")
	}
	refuse("expression statement "+e.K, "")
	return ""
}

func (t *translator) throw(e *Node) {
	t.use(B11)
	t.attrs.Nothrow = false
	t.attrs.NoGC = false
	if e.K != "object_creation_expression" {
		refuse("throw", "of a %s, not a new Throwable", e.K)
	}
	x := t.newObject(e)
	t.emit("throw " + x.text + ";")
}

// switchStatement is B15: a switch on an integral value. Java falls through from a group that does not end in a
// jump; D requires `goto case;` for that. D also requires a default, which does nothing when Java has none.
func (t *translator) switchStatement(n *Node) {
	t.use(B15)
	cond := n.Field("condition")
	if cond.K == "parenthesized_expression" {
		cond = cond.Kids()[0]
	}
	e := t.expr(cond)
	if !e.t.Integral() || e.t.Name == "long" {
		refuse("switch", "on %s", e.t)
	}
	selector := e.text
	if e.t.Name != "int" {
		selector = "cast(int) " + paren(e)
	}
	t.emit("switch (" + selector + ")")
	t.emit("{")
	groups := n.Field("body").Kids()
	hasDefault := false
	t.breaks++
	for gi, g := range groups {
		if g.K != "switch_block_statement_group" {
			refuse("switch rule", "arrow form")
		}
		var stmts []*Node
		for _, c := range g.Kids() {
			if c.K == "switch_label" {
				labels := c.Kids()
				if len(labels) == 0 {
					hasDefault = true
					t.emit("default:")
					continue
				}
				for _, l := range labels {
					if l.K == "pattern" || l.K == "guard" {
						refuse("switch pattern", "")
					}
					v, ok := t.constant(l)
					if !ok {
						refuse("switch label", "not an integral constant: %s", l.Text())
					}
					t.emit("case " + v + ":")
				}
				continue
			}
			if c.K == "local_variable_declaration" {
				refuse("switch-group local", "a local declared in a switch group")
			}
			stmts = append(stmts, c)
		}
		t.depth++
		t.push()
		for _, s := range stmts {
			t.statement(s)
		}
		t.pop()
		last := gi == len(groups)-1
		if len(stmts) == 0 && !last {
			// labels sharing the next group's statements: D's case list falls through an empty case
		} else if len(stmts) == 0 || !jumps(stmts[len(stmts)-1]) {
			if last {
				t.emit("break;")
			} else if defaultFirst(groups[gi+1]) {
				t.emit("goto default;")
			} else {
				t.emit("goto case;")
			}
		}
		t.depth--
	}
	t.breaks--
	if !hasDefault {
		t.emit("default:")
		t.depth++
		t.emit("break;")
		t.depth--
	}
	t.emit("}")
}

// defaultFirst reports whether a group's first label is default.
func defaultFirst(g *Node) bool {
	for _, c := range g.Kids() {
		if c.K == "switch_label" {
			return len(c.Kids()) == 0
		}
	}
	return false
}

// jumps reports whether a statement always leaves its switch group (so D needs no explicit fall-through).
func jumps(s *Node) bool {
	switch s.K {
	case "break_statement", "return_statement", "throw_statement", "continue_statement":
		return true
	case "block":
		k := s.Kids()
		return len(k) > 0 && jumps(k[len(k)-1])
	case "if_statement":
		alt := s.Field("alternative")
		return alt != nil && jumps(s.Field("consequence")) && jumps(alt)
	}
	return false
}

// constant evaluates a switch label: an integral or char literal, possibly negated, or a final static field
// holding one is refused for now.
func (t *translator) constant(n *Node) (string, bool) {
	switch n.K {
	case "decimal_integer_literal", "hex_integer_literal", "octal_integer_literal", "binary_integer_literal":
		v, long, err := integral(n.Text())
		if err != nil || long {
			return "", false
		}
		return intD(v, false), true
	case "character_literal":
		u, err := charValue(n.Text())
		if err != nil {
			return "", false
		}
		return intD(int64(u), false), true
	case "unary_expression":
		if n.Field("operator").K == "-" {
			op := n.Field("operand")
			if op.K == "decimal_integer_literal" && strings.ReplaceAll(op.Text(), "_", "") == "2147483648" {
				return "int.min", true
			}
			if v, ok := t.constant(op); ok && !strings.HasPrefix(v, "-") && v != "int.min" {
				return "-" + v, true
			}
		}
	}
	return "", false
}

func firstKind(n *Node, kind string) *Node {
	for _, c := range n.C {
		if c.K == kind {
			return c
		}
	}
	return nil
}

// noEffect reports whether a local's annotation changes nothing at run time (javac's warning controls).
func noEffect(a *Node) bool {
	name := a.Field("name")
	return (a.K == "annotation" || a.K == "marker_annotation") && name != nil &&
		(name.Text() == "SuppressWarnings" || name.Text() == "java.lang.SuppressWarnings")
}
