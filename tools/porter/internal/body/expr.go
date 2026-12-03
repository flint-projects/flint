// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

import (
	"strconv"
	"strings"
)

// expr is a translated expression: its D text and Java type. atom marks text that needs no parentheses as an
// operand; konst holds an integral constant's value.
type expr struct {
	text  string
	t     JType
	atom  bool
	konst *int64
	lit   *string // a string literal's value (B19 folds concatenated literals)
}

func paren(e expr) string {
	if e.atom {
		return e.text
	}
	return "(" + e.text + ")"
}

func konst(v int64) *int64 { return &v }

var dKeywords = func() map[string]bool {
	m := map[string]bool{}
	for _, w := range strings.Fields(`abstract alias align asm assert auto body bool break byte case cast catch cdouble
cent cfloat char class const continue creal dchar debug default delegate delete deprecated do double else enum export
extern false final finally float for foreach foreach_reverse function goto idouble if ifloat immutable import in inout
int interface invariant ireal is lazy long macro mixin module new nothrow null out override package pragma private
protected public pure real ref return scope shared short static struct super switch synchronized template this throw
true try typeid typeof ubyte ucent uint ulong union unittest ushort version void wchar while with`) {
		m[w] = true
	}
	return m
}()

// dName is the porter's DName (R19): `$` becomes `_`, a D keyword takes a trailing underscore.
func dName(name string) string {
	name = strings.ReplaceAll(name, "$", "_")
	if dKeywords[name] {
		return name + "_"
	}
	return name
}

// expr translates an expression, reporting the static type of a name, field access, call or object creation to the
// checker.
func (t *translator) expr(n *Node) expr {
	e := t.exprOf(n)
	if t.member.Check != nil {
		switch n.K {
		case "identifier", "field_access", "method_invocation", "object_creation_expression":
			t.member.Check.Expr(n, e.t)
		}
	}
	return e
}

// checkName reports a name read as a field (v) or a local (v nil).
func (t *translator) checkName(n *Node, v *Var) {
	if t.member.Check != nil && n != nil {
		t.member.Check.Name(n, v)
	}
}

func (t *translator) exprOf(n *Node) expr {
	switch n.K {
	case "parenthesized_expression":
		e := t.expr(n.Kids()[0])
		return expr{text: paren(e), t: e.t, atom: true, konst: e.konst}
	case "decimal_integer_literal", "hex_integer_literal", "octal_integer_literal", "binary_integer_literal":
		t.use(B2)
		v, long, err := integral(n.Text())
		if err != nil {
			refuse("literal", "%v", err)
		}
		if long {
			return expr{text: intD(v, true), t: TLong, atom: v >= 0, konst: konst(v)}
		}
		return expr{text: intD(v, false), t: TInt, atom: v >= 0, konst: konst(v)}
	case "decimal_floating_point_literal", "hex_floating_point_literal":
		t.use(B2)
		v, isFloat, err := floating(n.Text())
		if err != nil {
			refuse("literal", "%v", err)
		}
		if isFloat {
			return expr{text: floatD(v, true), t: TFloat, atom: true}
		}
		return expr{text: floatD(v, false), t: TDouble, atom: true}
	case "true", "false":
		t.use(B2)
		return expr{text: n.K, t: TBoolean, atom: true}
	case "null_literal":
		t.use(B2)
		return expr{text: "null", t: TNull, atom: true}
	case "character_literal":
		t.use(B2)
		u, err := charValue(n.Text())
		if err != nil {
			refuse("literal", "%v", err)
		}
		return expr{text: charD(u), t: TChar, atom: true, konst: konst(int64(u))}
	case "string_literal":
		t.use(B2)
		text := n.Text()
		if strings.HasPrefix(text, `"""`) {
			refuse("text block", "")
		}
		units, err := javaString(text[1 : len(text)-1])
		if err != nil {
			refuse("literal", "%v", err)
		}
		value := utf8Of(units)
		return expr{text: stringD(value), t: TString, atom: true, lit: &value}
	case "identifier":
		return t.name(n)
	case "this":
		t.use(B3)
		if t.member.Static || t.member.This == "" {
			refuse("this in a static member", "")
		}
		t.receiver = true
		return expr{text: "this", t: JType{Kind: Ref, Name: t.member.This}, atom: true}
	case "object_creation_expression":
		t.use(B12)
		return t.newObject(n)
	case "field_access":
		return t.fieldAccess(n)
	case "binary_expression":
		return t.binary(n)
	case "unary_expression":
		return t.unary(n)
	case "ternary_expression":
		return t.ternary(n)
	case "cast_expression":
		return t.cast(n)
	case "method_invocation":
		return t.call(n)
	case "instanceof_expression":
		return t.instanceOf(n)
	case "array_access":
		return t.arrayElement(n)
	case "array_creation_expression":
		return t.newArray(n)
	case "update_expression":
		refuse("++/-- inside an expression", "")
	case "assignment_expression":
		refuse("assignment inside an expression", "")
	}
	refuse("expression "+n.K, "")
	return expr{}
}

// name reads a simple name: a local or parameter, else a field of the class (B3).
func (t *translator) name(n *Node) expr {
	java := n.Text()
	t.use(B3)
	if l := t.lookup(java); l != nil {
		t.checkName(n, nil)
		return expr{text: l.d, t: l.t, atom: true}
	}
	v, err := t.env.Field(java)
	if err != nil {
		if tv := t.typedStaticField(n, err); tv != nil {
			v, err = tv, nil
		}
	}
	must(err)
	t.checkName(n, v)
	return t.fieldRead(v)
}

// typedStaticField is B34 for a simple name the class doesn't declare or inherit as the translator sees it: javac
// resolves it to a static field of another type (a static import, a constant of an interface or an outer type), read
// through that type's mapped D symbol. It is nil unless the translator's refusal was the unresolved name.
func (t *translator) typedStaticField(n *Node, err error) *Var {
	ref, ok := err.(*Refusal)
	if !ok || ref.Form != "inherited or outer field" || t.member.Types == nil {
		return nil
	}
	tn := t.member.Types.Node(n)
	if tn == nil || tn.Kind != "ident" || !tn.SymStatic || (tn.SymKind != "field" && tn.SymKind != "enum_constant") ||
		tn.SymOwner == "" || tn.SymOwner == t.member.This {
		return nil
	}
	v, err := t.env.StaticField(tn.SymOwner, n.Text())
	must(err)
	t.use(B34)
	return v
}

func (t *translator) fieldRead(v *Var) expr {
	if v.Inherited {
		t.use(B30)
	}
	if v.Missing != "" {
		if !t.member.Assume {
			refuse("pending field", "%s", v.Missing)
		}
		t.missing[v.Missing] = true
	}
	if v.Member != "" {
		t.refs[v.Member] = true
	}
	if v.Static && !v.Final {
		t.attrs.Pure = false
	}
	if !v.Static && t.member.Static {
		refuse("instance field from a static member", "%s", v.D)
	}
	if !v.Static {
		t.receiver = true
		if t.shadowed(v.D) {
			// `this.key = key`: a parameter or local of the field's name hides it, so the field keeps `this.`
			return expr{text: "this." + v.D, t: v.Type, atom: true}
		}
	}
	return expr{text: v.D, t: v.Type, atom: true}
}

// shadowed reports whether a local or parameter in scope has the D name d.
func (t *translator) shadowed(d string) bool {
	for i := len(t.scopes) - 1; i >= 0; i-- {
		for _, l := range t.scopes[i] {
			if l.d == d {
				return true
			}
		}
	}
	return false
}

func (t *translator) fieldAccess(n *Node) expr {
	object, field := n.Field("object"), n.Field("field")
	t.use(B3)
	switch object.K {
	case "this":
		if t.member.Static {
			refuse("this in a static member", "")
		}
		v, err := t.env.Field(field.Text())
		must(err)
		if v.Static {
			refuse("this.static", "")
		}
		t.checkName(field, v)
		return t.fieldRead(v)
	case "identifier", "scoped_identifier", "field_access":
		if t.variable(object) {
			e := t.expr(object)
			if e.t.Kind == Array && field.Text() == "length" {
				t.adapted["R26"] = true // a null array's length is 0 in D, NullPointerException in Java
				return expr{text: "cast(int) " + paren(e) + ".length", t: TInt}
			}
			if e.t.Kind == Ref && e.t.Name == t.member.This {
				return t.otherField(e, field)
			}
			refuse("field of a reference", "%s.%s", object.Text(), field.Text())
		}
		if typeID, ok := t.env.TypeName(dotted(object)); ok {
			v, err := t.env.StaticField(typeID, field.Text())
			must(err)
			t.checkName(field, v)
			return t.fieldRead(v)
		}
	}
	refuse("field access", "%s", n.Text())
	return expr{}
}

// variable reports whether a name or field access denotes a variable (a local, parameter or field of the class),
// not a type.
func (t *translator) variable(n *Node) bool {
	switch n.K {
	case "identifier":
		if t.lookup(n.Text()) != nil {
			return true
		}
		_, err := t.env.Field(n.Text())
		return err == nil
	case "field_access":
		return n.Field("object").K == "this" || t.variable(n.Field("object"))
	}
	return false
}

// dotted is a name or field access chain as Java writes it ("java.lang.Integer").
func dotted(n *Node) string {
	switch n.K {
	case "identifier", "type_identifier":
		return n.Text()
	case "field_access", "scoped_identifier", "scoped_type_identifier":
		var parts []string
		for _, c := range n.Kids() {
			parts = append(parts, dotted(c))
		}
		return strings.Join(parts, ".")
	}
	return n.Text()
}

// ---- conversions ----

// convert translates an expression in an assignment, return or argument context to a target type (JLS 5.2):
// identity, primitive widening, an int constant narrowed to byte, short or char, null to a reference.
func (t *translator) convert(n *Node, target JType, context string) string {
	e := t.expr(n)
	return t.coerce(e, target, context)
}

func (t *translator) coerce(e expr, target JType, context string) string {
	switch {
	case e.t.Is(target):
		return e.text
	case target.Numeric() && e.t.Numeric() && Widens(e.t, target):
		return e.text
	case target.Numeric() && e.t.Kind == Prim && e.t.Name == "int" && e.konst != nil && context != "argument":
		if fits(*e.konst, target) {
			return "cast(" + PrimD[target.Name] + ") " + paren(e)
		}
	case target.Kind == Ref && target.Name == Unknown && e.t.Reference() && !e.t.IsAny():
		return e.text // an engine binding's parameter whose Java type the porter doesn't resolve: D's compile check
	case e.t.Kind == Array && context == "argument" && arrayWidens(e.t, target):
		// JLS 5.1.5: the D callee takes the array itself (System.arraycopy is a template over typed arrays); a
		// callee whose D parameter can't is refused by the compile check
		return e.text
	case target.Reference() && e.t.Kind == Null:
		if target.Kind == Str {
			refuse("null String", "R26: a null String %s", context)
		}
		if target.IsAny() {
			t.env.Import(anyModule, "Any") // R23: Java's null Object is Any.init
			return "Any.init"
		}
		return "null"
	}
	refuse("conversion", "%s to %s in %s", e.t, target, context)
	return ""
}

func fits(v int64, t JType) bool {
	switch t.Name {
	case "byte":
		return v >= -128 && v <= 127
	case "short":
		return v >= -32768 && v <= 32767
	case "char":
		return v >= 0 && v <= 0xffff
	case "int", "long", "float", "double":
		return true
	}
	return false
}

// ---- operators ----

func (t *translator) binary(n *Node) expr {
	op := n.Field("operator").K
	if op == "+" {
		l, r := t.expr(n.Field("left")), t.expr(n.Field("right"))
		if l.t.Kind == Str || r.t.Kind == Str {
			return t.concat(l, r)
		}
		return t.arithmetic(op, l, r)
	}
	switch op {
	case "&&", "||":
		t.use(B5)
		l := t.expr(n.Field("left"))
		t.cond++
		r := t.expr(n.Field("right"))
		t.cond--
		if !l.t.Bool() || !r.t.Bool() {
			refuse("logical operator", "on %s and %s", l.t, r.t)
		}
		return expr{text: paren(l) + " " + op + " " + paren(r), t: TBoolean}
	}
	l, r := t.expr(n.Field("left")), t.expr(n.Field("right"))
	switch op {
	case "-", "*", "/", "%":
		return t.arithmetic(op, l, r)
	case "<", "<=", ">", ">=":
		t.use(B5)
		if !l.t.Numeric() || !r.t.Numeric() {
			refuse("comparison", "of %s and %s", l.t, r.t)
		}
		return expr{text: paren(l) + " " + op + " " + paren(r), t: TBoolean}
	case "==", "!=":
		t.use(B5)
		return t.equality(op, l, r)
	case "&", "|", "^":
		t.use(B17)
		switch {
		case l.t.Bool() && r.t.Bool():
			return expr{text: "cast(bool) (" + paren(l) + " " + op + " " + paren(r) + ")", t: TBoolean}
		case l.t.Integral() && r.t.Integral():
			return expr{text: paren(l) + " " + op + " " + paren(r), t: Promote(l.t, r.t)}
		}
		refuse("bitwise operator", "on %s and %s", l.t, r.t)
	case "<<", ">>", ">>>":
		return t.shift(op, l, r)
	}
	refuse("operator "+op, "")
	return expr{}
}

func (t *translator) arithmetic(op string, l, r expr) expr {
	t.use(B4)
	if !l.t.Numeric() || !r.t.Numeric() {
		refuse("arithmetic", "%s on %s and %s", op, l.t, r.t)
	}
	result := Promote(l.t, r.t)
	if t.inConstant && result.Floating() {
		refuse("floating-point constant arithmetic", "%s (D may fold it at a higher precision)", op)
	}
	if (op == "/" || op == "%") && result.Integral() {
		if r.konst == nil || *r.konst == 0 || *r.konst == -1 {
			// B20: Java throws ArithmeticException on zero and wraps MIN / -1; D traps on both
			t.use(B20)
			name := map[string]string{"int/": "idiv", "int%": "irem", "long/": "ldiv", "long%": "lrem"}[result.Name+op]
			t.env.Import(helperDivision, name)
			t.attrs.Nothrow, t.attrs.NoGC = false, false
			t.stmt.effects = true
			return expr{text: name + "(" + l.text + ", " + r.text + ")", t: result, atom: true}
		}
	}
	return expr{text: paren(l) + " " + op + " " + paren(r), t: result}
}

func (t *translator) shift(op string, l, r expr) expr {
	t.use(B13)
	if !l.t.Integral() || !r.t.Integral() {
		refuse("shift", "of %s by %s", l.t, r.t)
	}
	result := Unary(l.t)
	bits := int64(31)
	if result.Name == "long" {
		bits = 63
	}
	left := paren(l)
	if op == ">>>" && result.Name == "int" && l.t.Name != "int" {
		left = "(cast(int) " + paren(l) + ")"
	}
	distance := paren(r)
	if r.konst == nil || *r.konst < 0 || *r.konst > bits {
		if r.konst != nil {
			distance = strconv.FormatInt(*r.konst&bits, 10)
		} else {
			distance = "(" + paren(r) + " & " + strconv.FormatInt(bits, 10) + ")"
		}
	}
	return expr{text: left + " " + op + " " + distance, t: result}
}

func (t *translator) equality(op string, l, r expr) expr {
	switch {
	case l.t.Numeric() && r.t.Numeric(), l.t.Bool() && r.t.Bool():
		return expr{text: paren(l) + " " + op + " " + paren(r), t: TBoolean}
	case (l.t.Kind == Str || l.t.Kind == Array) && r.t.Kind == Null, (r.t.Kind == Str || r.t.Kind == Array) && l.t.Kind == Null:
		// B32: a String or array compared with null is D's `is null` on the slice; an empty D slice can be null
		// where Java's empty array isn't (R26)
		t.use(B32)
		t.adapted["R26"] = true
		x := l
		if l.t.Kind == Null {
			x = r
		}
		dop := "is"
		if op == "!=" {
			dop = "!is"
		}
		return expr{text: paren(x) + " " + dop + " null", t: TBoolean}
	case l.t.IsAny() && r.t.Kind == Null, r.t.IsAny() && l.t.Kind == Null:
		x := l // R23: Any is a struct; Java's null test is isNull()
		if l.t.Kind == Null {
			x = r
		}
		if op == "!=" {
			return expr{text: "!" + paren(x) + ".isNull()", t: TBoolean}
		}
		return expr{text: paren(x) + ".isNull()", t: TBoolean}
	case l.t.IsAny() || r.t.IsAny():
		refuse("R23 Any comparison", "%s %s %s", l.t, op, r.t)
	case (l.t.Kind == Ref || l.t.Kind == Null) && (r.t.Kind == Ref || r.t.Kind == Null):
		if l.t.Kind == Null && r.t.Kind == Null {
			refuse("null == null", "")
		}
		for i, side := range []expr{l, r} {
			other := []expr{r, l}[i]
			if side.t.Kind == Ref && other.t.Kind == Null && t.env.ValueType(side.t.Name) {
				// a D struct or enum (an R15/R20 enum, Locale) is never null: Java's test has no D counterpart
				refuse("null test of a D value type", "%s", side.t.Name)
			}
		}
		dop := "is"
		if op == "!=" {
			dop = "!is"
		}
		return expr{text: paren(l) + " " + dop + " " + paren(r), t: TBoolean}
	}
	refuse("equality", "%s %s %s", l.t, op, r.t)
	return expr{}
}

// concat is B19: string concatenation of String operands. A null D string is empty (R26), so Java's "null" text
// for a null String operand is out of reach and such operands are refused unless they are literals.
func (t *translator) concat(l, r expr) expr {
	t.use(B19)
	for _, e := range []expr{l, r} {
		if e.t.Kind != Str {
			refuse("string conversion", "of %s", e.t)
		}
	}
	if l.lit != nil && r.lit != nil {
		// "a" + "b" is one constant in Java too (JLS 15.29): one literal, which dfmt can wrap where it can't always
		// wrap `"a" ~ "b"`
		value := *l.lit + *r.lit
		return expr{text: stringD(value), t: TString, atom: true, lit: &value}
	}
	t.attrs.NoGC = false
	return expr{text: paren(l) + " ~ " + paren(r), t: TString}
}

func (t *translator) unary(n *Node) expr {
	op := n.Field("operator").K
	operand := n.Field("operand")
	if op == "-" && operand.K == "decimal_integer_literal" {
		text := strings.ReplaceAll(operand.Text(), "_", "")
		if text == "2147483648" {
			t.use(B2)
			return expr{text: "int.min", t: TInt, atom: true, konst: konst(-2147483648)}
		}
		if strings.EqualFold(text, "9223372036854775808l") {
			t.use(B2)
			return expr{text: "long.min", t: TLong, atom: true, konst: konst(-9223372036854775808)}
		}
	}
	e := t.expr(operand)
	switch op {
	case "!":
		t.use(B5)
		if !e.t.Bool() {
			refuse("!", "on %s", e.t)
		}
		inner := strings.TrimSuffix(strings.TrimPrefix(e.text, "("), ")")
		if strings.HasSuffix(inner, " !is null") && !strings.ContainsAny(strings.TrimSuffix(inner, " !is null"), " ") {
			return expr{text: strings.TrimSuffix(inner, " !is null") + " is null", t: TBoolean}
		}
		return expr{text: "!" + paren(e), t: TBoolean}
	case "-", "+":
		t.use(B4)
		if !e.t.Numeric() {
			refuse(op, "on %s", e.t)
		}
		var k *int64
		if e.konst != nil {
			v := *e.konst
			if op == "-" {
				v = -v
			}
			k = konst(v)
		}
		if op == "+" {
			return expr{text: e.text, t: Unary(e.t), atom: e.atom, konst: k}
		}
		return expr{text: "-" + paren(e), t: Unary(e.t), konst: k}
	case "~":
		t.use(B17)
		if !e.t.Integral() {
			refuse("~", "on %s", e.t)
		}
		return expr{text: "~" + paren(e), t: Unary(e.t)}
	}
	refuse("unary "+op, "")
	return expr{}
}

// ternary is B6: the operand types decide the result type (JLS 15.25); a branch of another type is cast to it.
func (t *translator) ternary(n *Node) expr {
	t.use(B6)
	c := t.expr(n.Field("condition"))
	if !c.t.Bool() {
		refuse("condition", "not boolean")
	}
	t.cond++
	a, b := t.expr(n.Field("consequence")), t.expr(n.Field("alternative"))
	t.cond--
	var result JType
	switch {
	case a.t.Is(b.t):
		result = a.t
	case a.t.Numeric() && b.t.Numeric():
		switch {
		case narrowConstant(a.t, b):
			result = a.t
		case narrowConstant(b.t, a):
			result = b.t
		case (a.t.Name == "byte" && b.t.Name == "short") || (a.t.Name == "short" && b.t.Name == "byte"):
			result = TShort
		default:
			result = Promote(a.t, b.t)
		}
	case a.t.Kind == Null && b.t.Kind == Ref:
		result = b.t
	case b.t.Kind == Null && a.t.Kind == Ref:
		result = a.t
	default:
		refuse("conditional", "of %s and %s", a.t, b.t)
	}
	side := func(e expr) string {
		if e.t.Is(result) || e.t.Kind == Null {
			return paren(e)
		}
		return "cast(" + PrimD[result.Name] + ") " + paren(e)
	}
	return expr{text: paren(c) + " ? " + side(a) + " : " + side(b), t: result}
}

// narrowConstant: one operand is byte, short or char and the other an int constant it can hold (JLS 15.25).
func narrowConstant(narrow JType, other expr) bool {
	return (narrow.Name == "byte" || narrow.Name == "short" || narrow.Name == "char") && other.t.Name == "int" &&
		other.konst != nil && fits(*other.konst, narrow)
}

// upcast is B34: a reference cast javac proves always succeeds (an upcast or the identity) changes only the static
// type, which D converts implicitly: the expression is kept, typed as the cast's target.
func (t *translator) upcast(n, typeNode *Node) (expr, bool) {
	tn := t.member.Types.Node(n)
	if tn == nil || (tn.Cast != "upcast" && tn.Cast != "identity") {
		return expr{}, false
	}
	target, err := t.env.Type(typeNode.Text())
	if err != nil || target.Kind != Ref || target.IsAny() || target.String() != tn.Type {
		return expr{}, false
	}
	e := t.expr(n.Field("value"))
	if e.t.Kind != Ref || e.t.IsAny() || e.t.Name == Unknown {
		return expr{}, false
	}
	t.use(B34)
	return expr{text: e.text, t: target, atom: e.atom, konst: e.konst}, true
}

// cast is B14: primitive casts. Floating to integral needs Java's saturation and is refused until Flint's helper
// exists; the rest truncate or widen as D does.
func (t *translator) cast(n *Node) expr {
	types := n.Fields("type")
	target, ok := ParsePrimitive(types[0].Text())
	if !ok && len(types) == 1 && t.member.Types != nil {
		if e, ok := t.upcast(n, types[0]); ok {
			return e
		}
	}
	t.use(B14)
	if len(types) != 1 {
		refuse("intersection cast", "")
	}
	if !ok || target.Kind == Void {
		refuse("reference cast", "(%s)", types[0].Text())
	}
	e := t.expr(n.Field("value"))
	if !e.t.Numeric() || !target.Numeric() {
		if e.t.Bool() && target.Bool() {
			return e
		}
		refuse("cast", "%s to %s", e.t, target)
	}
	if t.inConstant && (e.t.Floating() || target.Floating()) && !e.t.Is(target) {
		refuse("floating-point constant cast", "%s to %s", e.t, target)
	}
	if e.t.Floating() && target.Integral() {
		// JLS 5.1.3: to int or long through Flint's saturating helper, then an ordinary narrowing
		wide := "d2i"
		if target.Name == "long" {
			wide = "d2l"
		}
		t.env.Import(helperPrimitives, wide)
		text := wide + "(" + e.text + ")"
		if target.Name != "int" && target.Name != "long" {
			text = "cast(" + PrimD[target.Name] + ") " + text
		}
		return expr{text: text, t: target, atom: target.Name == "int" || target.Name == "long"}
	}
	var k *int64
	if e.konst != nil && target.Integral() {
		v := *e.konst
		switch target.Name {
		case "byte":
			v = int64(int8(v))
		case "short":
			v = int64(int16(v))
		case "char":
			v = int64(uint16(v))
		case "int":
			v = int64(int32(v))
		}
		k = konst(v)
	}
	return expr{text: "cast(" + PrimD[target.Name] + ") " + paren(e), t: target, konst: k}
}

// ---- assignment ----

var compound = map[string]string{"+=": "+", "-=": "-", "*=": "*", "/=": "/", "%=": "%", "&=": "&", "|=": "|",
	"^=": "^", "<<=": "<<", ">>=": ">>", ">>>=": ">>>"}

// target is an assignable place: a local, parameter or field of the class.
func (t *translator) target(n *Node) expr {
	switch n.K {
	case "identifier":
		if l := t.lookup(n.Text()); l != nil {
			return expr{text: l.d, t: l.t, atom: true}
		}
		v, err := t.env.Field(n.Text())
		must(err)
		return t.fieldWrite(v)
	case "field_access":
		if n.Field("object").K == "this" && !t.member.Static {
			v, err := t.env.Field(n.Field("field").Text())
			must(err)
			if v.Static {
				refuse("this.static", "")
			}
			return t.fieldWrite(v)
		}
	case "array_access":
		e := t.arrayElement(n)
		return expr{text: e.text, t: e.t, atom: true}
	}
	refuse("assignment target", "%s", n.K)
	return expr{}
}

func (t *translator) fieldWrite(v *Var) expr {
	if v.Inherited {
		refuse("inherited field write", "%s", v.D)
	}
	if v.Final && !t.member.Ctor {
		refuse("final field write", "%s", v.D)
	}
	if v.Final && v.Static {
		refuse("static final write", "%s", v.D)
	}
	e := t.fieldRead(v)
	if v.Static {
		t.attrs.Pure = false
	}
	return e
}

func (t *translator) assignment(n *Node) expr {
	t.use(B9)
	defer func() { t.stmt.effects = true }()
	op := n.Field("operator").K
	left := t.target(n.Field("left"))
	if op == "=" {
		before := t.stmt.effects
		t.stmt.effects = false
		value := t.convert(n.Field("right"), left.t, "assignment")
		if n.Field("left").K == "array_access" && t.stmt.effects {
			// Java checks the index after evaluating the value; D's order differs, so the value may have no effect
			refuse("array store", "of a value with an effect")
		}
		t.stmt.effects = t.stmt.effects || before
		return expr{text: left.text + " = " + value, t: left.t}
	}
	if n.Field("left").K == "array_access" {
		refuse("compound array store", "")
	}
	binop := compound[op]
	r := t.expr(n.Field("right"))
	switch binop {
	case "+":
		if left.t.Kind == Str {
			t.concat(left, r)
			return expr{text: left.text + " ~= " + paren(r), t: TString}
		}
		fallthrough
	case "-", "*", "/", "%":
		e := t.arithmetic(binop, left, r)
		if (binop == "/" || binop == "%") && e.atom && strings.HasSuffix(e.text, ")") {
			// B20's helper: x op= y is x = (T) (x op y)
			value := e.text
			if !e.t.Is(left.t) {
				value = "cast(" + PrimD[left.t.Name] + ") " + value
			}
			return expr{text: left.text + " = " + value, t: left.t}
		}
	case "&", "|", "^":
		t.use(B17)
		if left.t.Bool() && r.t.Bool() {
			break
		}
		if !left.t.Integral() || !r.t.Integral() {
			refuse("compound "+op, "on %s and %s", left.t, r.t)
		}
	case "<<", ">>", ">>>":
		s := t.shift(binop, left, r)
		_, distance, _ := strings.Cut(s.text, binop+" ")
		if binop == ">>>" && left.t.Name != "int" && left.t.Name != "long" {
			refuse("compound >>>", "on %s", left.t)
		}
		return expr{text: left.text + " " + op + " " + distance, t: left.t}
	}
	if !left.t.Numeric() && !left.t.Bool() {
		refuse("compound "+op, "on %s", left.t)
	}
	if left.t.Integral() && r.t.Floating() {
		// JLS 15.26.2: x op= f is x = (T) (x op f), the cast saturating (B14)
		t.use(B14)
		wide := "d2i"
		if left.t.Name == "long" {
			wide = "d2l"
		}
		t.env.Import(helperPrimitives, wide)
		value := wide + "(" + paren(left) + " " + binop + " " + paren(r) + ")"
		if left.t.Name != "int" && left.t.Name != "long" {
			value = "cast(" + PrimD[left.t.Name] + ") " + value
		}
		return expr{text: left.text + " = " + value, t: left.t}
	}
	return expr{text: left.text + " " + op + " " + paren(r), t: left.t}
}

func (t *translator) update(n *Node) expr {
	t.use(B9)
	defer func() { t.stmt.effects = true }()
	var op string
	var operand *Node
	prefix := false
	for i, c := range n.C {
		if !c.Named() && (c.K == "++" || c.K == "--") {
			op = c.K
			prefix = i == 0
		} else if c.Named() {
			operand = c
		}
	}
	e := t.target(operand)
	if !e.t.Numeric() {
		refuse(op, "on %s", e.t)
	}
	if prefix {
		return expr{text: op + e.text, t: e.t}
	}
	return expr{text: e.text + op, t: e.t}
}

// ---- calls ----

func (t *translator) args(n *Node) []expr {
	var out []expr
	for _, a := range n.Field("arguments").Kids() {
		out = append(out, t.expr(a))
	}
	return out
}

// call is B12: a call of the class's own method or a mapped method of another type, resolved as Java resolves
// overloads (strict then loose invocation, most specific).
func (t *translator) call(n *Node) expr {
	t.use(B12)
	if n.Field("type_arguments") != nil {
		refuse("explicit type arguments", "")
	}
	name := n.Field("name").Text()
	object := n.Field("object")
	if e, ok := t.boundCall(object, name, n); ok {
		return e
	}
	var callees []*Callee
	var err error
	switch {
	case object == nil:
		callees, err = t.env.Methods("", name, false)
		if err != nil {
			if typed := t.typedStaticMethods(n, name, err); typed != nil {
				callees, err = typed, nil
			}
		}
	case object.K == "this":
		callees, err = t.env.Methods("", name, false)
		var inst []*Callee
		for _, c := range callees {
			if !c.Static {
				inst = append(inst, c)
			}
		}
		callees = inst
	case object.K == "identifier" || object.K == "field_access" || object.K == "scoped_identifier":
		if t.variable(object) {
			if e, ok := t.stringCall(object, name, n); ok {
				return e
			}
			return t.referenceCall(object, name, n)
		}
		typeID, ok := t.env.TypeName(dotted(object))
		if !ok && t.staticFieldReceiver(object) {
			// B34: javac reads Type.FIELD.m() as a call on the static field of another type
			t.use(B34)
			return t.referenceCall(object, name, n)
		}
		if !ok {
			refuse("instance call on a reference", "%s.%s", object.Text(), name)
		}
		if typeID == "java.util.Objects" && (name == "requireNonNull") {
			refuse("Objects.requireNonNull as an expression", "")
		}
		callees, err = t.env.Methods(typeID, name, true)
	case object.K == "method_invocation":
		return t.chainedCall(object, name, n)
	case object.K == "super" && t.member.Types != nil:
		return t.superCall(name, n)
	default:
		refuse("call on "+object.K, "")
	}
	must(err)
	args := t.args(n)
	c := t.choose(n, name, callees, args)
	t.mapped(c, "unmapped callee")
	if c.Inherited {
		t.use(B30)
	}
	if !c.Static && t.member.Static {
		refuse("instance method from a static member", "%s", name)
	}
	if !c.Static {
		t.receiver = true
	}
	if c.Member != "" {
		t.refs[c.Member] = true
	}
	t.attrs = t.attrs.Meet(c.Attrs)
	texts := make([]string, len(args))
	for i, a := range args {
		texts[i] = t.coerce(a, c.Params[i], "argument")
	}
	t.stmt.effects = true
	if c.Access != "" {
		t.accessed[c.Element] = true
		return expr{text: c.Access + "(" + strings.Join(texts, ", ") + ")", t: c.Returns, atom: true}
	}
	return expr{text: c.D + "(" + strings.Join(texts, ", ") + ")", t: c.Returns, atom: true}
}

// typedStaticMethods is B34 for an unqualified call the translator finds no method for: javac resolves it to a static
// method of another type (a static import or an outer type's), whose mapped overloads the call then resolves among.
func (t *translator) typedStaticMethods(n *Node, name string, err error) []*Callee {
	ref, ok := err.(*Refusal)
	if !ok || ref.Form != "inherited or outer method" || t.member.Types == nil {
		return nil
	}
	tc := t.member.Types.Call(n)
	if tc == nil || !tc.Static || tc.Owner == "" || tc.Owner == t.member.This {
		return nil
	}
	callees, err := t.env.Methods(tc.Owner, name, true)
	must(err)
	t.use(B34)
	return callees
}

// staticFieldReceiver reports whether javac reads a qualified name as a static field of another type (B34): the
// receiver of IsoChronology.INSTANCE.isLeapYear(y).
func (t *translator) staticFieldReceiver(object *Node) bool {
	if t.member.Types == nil || object.K != "field_access" {
		return false
	}
	tn := t.member.Types.Node(object)
	return tn != nil && tn.Kind == "select" && tn.SymKind == "field" && tn.SymStatic
}

// superCall is B34: `super.m(args)` calls the superclass method javac resolved, without dynamic dispatch, which is
// D's `super.m(args)`. A default method of an interface (`I.super.m()`) and a static method are refused.
func (t *translator) superCall(name string, n *Node) expr {
	tc := t.member.Types.Call(n)
	if tc == nil || tc.Dispatch != "super" || tc.Interface || tc.Static {
		refuse("call on super", "")
	}
	if t.member.Static || t.member.This == "" {
		refuse("this in a static member", "")
	}
	callees, err := t.env.Methods(tc.Owner, name, false)
	must(err)
	args := t.args(n)
	c := t.choose(n, name, callees, args)
	t.mapped(c, "unmapped callee")
	if c.Static || c.Access != "" || c.Template != "" {
		refuse("call on super", "%s", c.Element)
	}
	t.use(B34)
	t.receiver = true
	t.attrs = t.attrs.Meet(c.Attrs)
	texts := make([]string, len(args))
	for i, a := range args {
		texts[i] = t.coerce(a, c.Params[i], "argument")
	}
	t.stmt.effects = true
	return expr{text: "super." + c.D + "(" + strings.Join(texts, ", ") + ")", t: c.Returns, atom: true}
}

// objectFinal are java.lang.Object's final monitor methods: a binding of java.lang.Object#<name> serves every
// receiver.
var objectFinal = map[string]bool{"wait": true, "notify": true, "notifyAll": true}

// boundCall is B12 through an engine binding: a call of a JDK-internal method that api/port-plan/engine-bindings.json
// binds to a Flint engine function. The binding's argument template takes the translated arguments as $1..$N. The
// Java receiver (a type, or a field such as Unsafe's U) is not evaluated unless the template names it as $0: then
// it is `this` for an unqualified or `this.` call, else the receiver variable or field (Object.wait/notify bound to
// a per-object monitor).
func (t *translator) boundCall(object *Node, name string, n *Node) (expr, bool) {
	receiver, self := "", object == nil
	var variable *local
	if object != nil {
		switch object.K {
		case "this":
			self = true
		case "identifier", "field_access", "scoped_identifier":
			receiver = dotted(object)
			if v := t.lookup(receiver); v != nil {
				if v.t.Kind != Ref || v.t.IsAny() {
					return expr{}, false
				}
				variable = v
				receiver = v.t.Name // a local or parameter: its declared type owns the binding
			}
		default:
			return expr{}, false
		}
	}
	callees, err := t.env.Bound(receiver, name)
	must(err)
	if len(callees) == 0 && objectFinal[name] && (self || variable != nil || receiver != "") {
		// Object's final monitor methods, which every class inherits unchanged
		callees, err = t.env.Bound("java.lang.Object", name)
		must(err)
	}
	if len(callees) == 0 {
		return expr{}, false
	}
	args := t.args(n)
	c := t.choose(n, name, callees, args)
	t.mapped(c, "engine binding")
	texts := make([]string, len(args))
	for i, a := range args {
		texts[i] = t.coerce(a, c.Params[i], "argument")
		if !a.atom && !strings.HasPrefix(texts[i], "(") {
			texts[i] = "(" + texts[i] + ")"
		}
	}
	text := c.Template
	for i := len(texts) - 1; i >= 0; i-- { // $10 before $1
		text = strings.ReplaceAll(text, "$"+strconv.Itoa(i+1), texts[i])
	}
	if strings.Contains(text, "$0") {
		var self string
		switch {
		case variable != nil:
			self = variable.d
		case object == nil || object.K == "this":
			if t.member.Static || t.member.This == "" {
				refuse("engine binding", "%s names the receiver ($0) in a static member", c.Element)
			}
			t.receiver = true
			self = "this"
		default:
			recv := t.expr(object)
			if recv.t.Kind != Ref || recv.t.IsAny() {
				refuse("engine binding", "%s names the receiver ($0) of a %s", c.Element, recv.t)
			}
			self = paren(recv)
		}
		text = strings.ReplaceAll(text, "$0", self)
	}
	t.attrs = t.attrs.Meet(c.Attrs)
	t.stmt.effects = true
	return expr{text: text, t: c.Returns, atom: true}, true
}

// referenceCall is B22: a call through a class reference held in a local, a parameter or a field of the class.
// Java evaluates the receiver and the arguments, then throws NullPointerException for a null receiver (R8). The
// check goes in front of the statement, so it must not move past anything with an effect: the statement must
// evaluate its expressions once, nothing with an effect may come before the call (its arguments included), and the
// call may not sit in a conditionally evaluated operand.
func (t *translator) referenceCall(object *Node, name string, n *Node) expr {
	recv := t.expr(object)
	if recv.t.IsAny() {
		refuse("call on an R23 Any", "%s.%s", object.Text(), name)
	}
	switch recv.t.Kind {
	case Ref:
	case Array:
		if name == "clone" && len(n.Field("arguments").Kids()) == 0 {
			// B31: a copy of the elements; a null D slice copies to null where Java throws (R26)
			t.use(B31)
			t.adapted["R26"] = true
			t.attrs.NoGC = false
			return expr{text: recv.text + ".dup", t: recv.t, atom: true}
		}
		refuse("array method", "%s", name)
	default:
		refuse("instance call on a reference", "%s.%s of %s", object.Text(), name, recv.t)
	}
	callees, err := t.env.Methods(recv.t.Name, name, false)
	must(err)
	before := t.stmt.effects
	args := t.args(n)
	c := t.choose(n, name, callees, args)
	t.mapped(c, "unmapped callee")
	value := t.env.ValueType(recv.t.Name)
	if !value {
		switch {
		case !t.stmt.hoist:
			refuse("null check", "%s.%s in a statement whose check can't go first", object.Text(), name)
		case t.cond > 0:
			refuse("null check", "%s.%s in a conditionally evaluated operand", object.Text(), name)
		case before || t.stmt.effects:
			refuse("null check", "%s.%s after an effect in its statement", object.Text(), name)
		}
		t.stmt.pre = append(t.stmt.pre, "?"+recv.text)
		t.attrs.Nothrow, t.attrs.NoGC = false, false
	}
	t.use(B22)
	t.attrs = t.attrs.Meet(c.Attrs)
	texts := make([]string, len(args))
	for i, a := range args {
		texts[i] = t.coerce(a, c.Params[i], "argument")
	}
	t.stmt.effects = true
	if c.Access != "" {
		t.accessed[c.Element] = true
		return expr{text: c.Access + "(" + strings.Join(append([]string{recv.text}, texts...), ", ") + ")",
			t: c.Returns, atom: true}
	}
	return expr{text: paren(recv) + "." + c.D + "(" + strings.Join(texts, ", ") + ")", t: c.Returns, atom: true}
}

// nullThrow is the call that throws R8's NullPointerException, with its import.
func (t *translator) nullThrow() string {
	module, name := t.env.NullCheck()
	t.env.Import(module, name)
	return name + "()"
}

// invocable reports whether an argument converts to a parameter by method invocation conversion, without boxing.
func invocable(a, p JType) bool {
	switch {
	case a.Is(p):
		return true
	case a.Numeric() && p.Numeric():
		return Widens(a, p)
	case a.Kind == Null:
		return p.Reference() && p.Kind != Str
	case p.Kind == Ref && p.Name == Unknown:
		return a.Reference() // a parameter type that doesn't resolve: the callee is unmapped anyway
	case a.Kind == Array:
		return arrayWidens(a, p)
	}
	return false
}

// arraySupertypes are the reference types every array type widens to (JLS 4.10.3, 5.1.5).
var arraySupertypes = map[string]bool{"java.lang.Object": true, "java.lang.Cloneable": true,
	"java.io.Serializable": true}

// arrayWidens is JLS 5.1.5's widening reference conversion from an array type: to Object, Cloneable and
// Serializable, and from SC[] to TC[] when SC widens to TC as a reference type (a primitive element type only to
// itself). So System.arraycopy(char[], int, char[], int, int) resolves to arraycopy(Object, int, Object, int, int),
// and an array parameter stays more specific than an Object one.
func arrayWidens(a, p JType) bool {
	switch p.Kind {
	case Ref:
		return arraySupertypes[p.Name]
	case Array:
		if a.Elem == nil || p.Elem == nil {
			return false
		}
		if a.Elem.Kind == Prim || p.Elem.Kind == Prim {
			return a.Elem.Is(*p.Elem)
		}
		return a.Elem.Is(*p.Elem) || (a.Elem.Kind == Array && arrayWidens(*a.Elem, *p.Elem)) ||
			(p.Elem.Kind == Ref && p.Elem.Name == "java.lang.Object")
	}
	return false
}

// choose resolves the overload a call node takes; n is reported to the checker (nil for a call the translator
// makes up).
func (t *translator) choose(n *Node, name string, callees []*Callee, args []expr) *Callee {
	c := t.chooseTyped(n, name, callees, args)
	if t.member.Check != nil && n != nil {
		t.member.Check.Call(n, c)
	}
	return c
}

// chooseTyped is Java's overload resolution as the translator models it; where that finds no applicable overload or
// several, it is B34: the overload javac chose, when exactly one mapped callee has its erased parameter types.
func (t *translator) chooseTyped(n *Node, name string, callees []*Callee, args []expr) (chosen *Callee) {
	if t.member.Types == nil || n == nil {
		return t.chooseAmong(name, callees, args)
	}
	defer func() {
		r := recover()
		if r == nil {
			return
		}
		ref, ok := r.(*Refusal)
		if !ok || (ref.Form != "unresolved call" && ref.Form != "ambiguous call") {
			panic(r)
		}
		c := t.typedChoice(n, callees, args)
		if c == nil {
			panic(r)
		}
		t.use(B34)
		chosen = c
	}()
	return t.chooseAmong(name, callees, args)
}

// typedChoice is the one mapped callee whose parameters are the erased parameters of javac's choice, or nil. An
// argument javac passes by reference widening (no conversion, a class reference of a subtype) takes its own type
// as the parameter's in the returned copy, so the argument passes as it is: D converts a derived class reference
// implicitly, and the compile check refuses the body where the D types don't relate.
func (t *translator) typedChoice(n *Node, callees []*Callee, args []expr) *Callee {
	tc := t.member.Types.Call(n)
	if tc == nil || len(tc.Params) != len(args) || len(tc.ArgConv) != len(args) {
		return nil
	}
	var found *Callee
	for _, c := range callees {
		if c.Varargs || len(c.Params) != len(args) {
			continue
		}
		same := true
		for i, p := range c.Params {
			if p.Kind == Ref && (p.Name == Unknown || p.IsAny()) || p.String() != tc.Params[i] {
				same = false
				break
			}
		}
		if same {
			if found != nil {
				return nil
			}
			found = c
		}
	}
	if found == nil {
		return nil
	}
	copied := *found
	copied.Typed = true
	copied.Params = append([]JType(nil), found.Params...)
	for i, a := range args {
		p := copied.Params[i]
		if len(tc.ArgConv[i]) == 0 && a.t.Kind == Ref && p.Kind == Ref && !a.t.IsAny() && !p.IsAny() &&
			a.t.Name != Unknown && !a.t.Is(p) {
			copied.Params[i] = a.t
		}
	}
	return &copied
}

func (t *translator) chooseAmong(name string, callees []*Callee, args []expr) *Callee {
	var applicable []*Callee
	for _, c := range callees {
		if c.Varargs || len(c.Params) != len(args) {
			continue
		}
		ok := true
		for i, a := range args {
			if !invocable(a.t, c.Params[i]) {
				ok = false
				break
			}
		}
		if ok {
			applicable = append(applicable, c)
		}
	}
	if len(applicable) == 0 {
		for _, c := range callees {
			if c.Varargs {
				refuse("varargs call", "%s", name)
			}
		}
		types := make([]string, len(args))
		for i, a := range args {
			types[i] = a.t.String()
		}
		refuse("unresolved call", "%s(%s) among %d overloads", name, strings.Join(types, ","), len(callees))
	}
	var best []*Callee
	for _, c := range applicable {
		most := true
		for _, o := range applicable {
			if o == c {
				continue
			}
			for i := range c.Params {
				if !invocable(c.Params[i], o.Params[i]) {
					most = false
					break
				}
			}
			if !most {
				break
			}
		}
		if most {
			best = append(best, c)
		}
	}
	if len(best) != 1 {
		refuse("ambiguous call", "%s", name)
	}
	return best[0]
}

// newObject is a `new X(args)` of a mapped constructor (B11 throws it).
func (t *translator) newObject(n *Node) expr {
	if n.Field("type_arguments") != nil || firstKind(n, "class_body") != nil {
		refuse("anonymous class", "")
	}
	typeText := n.Field("type").Text()
	typeID, ok := t.env.TypeName(typeText)
	if !ok {
		refuse("new of an unknown type", "%s", typeText)
	}
	callees, err := t.env.Constructors(typeID)
	must(err)
	args := t.args(n)
	c := t.choose(n, "new "+typeText, callees, args)
	t.mapped(c, "unmapped constructor")
	t.attrs = t.attrs.Meet(c.Attrs)
	t.attrs.NoGC = false
	texts := make([]string, len(args))
	for i, a := range args {
		texts[i] = t.coerce(a, c.Params[i], "argument")
	}
	t.stmt.effects = true
	return expr{text: "new " + c.D + "(" + strings.Join(texts, ", ") + ")", t: JType{Kind: Ref, Name: typeID}}
}

// charValue is a Java char literal's UTF-16 unit.
func charValue(text string) (uint16, error) {
	units, err := javaString(text[1 : len(text)-1])
	if err != nil {
		return 0, err
	}
	if len(units) != 1 {
		return 0, strconv.ErrSyntax
	}
	return units[0], nil
}

// stringCall is B21: String's isEmpty() and equals(String) on a String variable. A D string can't be null apart
// from empty, so Java's NullPointerException for a null receiver is R26's difference (the row cites it).
func (t *translator) stringCall(object *Node, name string, n *Node) (expr, bool) {
	recv := t.expr(object)
	if recv.t.Kind != Str {
		return expr{}, false
	}
	args := t.args(n)
	switch {
	case name == "length" && len(args) == 0:
		t.use(B24)
		t.adapted["R26"] = true
		t.env.Import(helperIntegers, "javaLength")
		return expr{text: "cast(int) javaLength(" + recv.text + ")", t: TInt}, true
	case name == "isEmpty" && len(args) == 0:
		t.use(B21)
		t.adapted["R26"] = true
		return expr{text: recv.text + ".length == 0", t: TBoolean}, true
	case name == "equals" && len(args) == 1 && args[0].t.Kind == Str:
		t.use(B21)
		t.adapted["R26"] = true
		return expr{text: paren(recv) + " == " + paren(args[0]), t: TBoolean}, true
	}
	return expr{}, false
}

// The flint:java helper leaves translated bodies call.
const (
	helperPrimitives = "flint.java.internal.primitives"
	helperDivision   = "flint.java.internal.division"
	helperIntegers   = "flint.java.internal.integers"
	helperArrays     = "flint.java.internal.arrays"
)

// instanceOf is B25: `x instanceof T` on a class reference variable is D's dynamic cast, `cast(T) x !is null`. A
// pattern `x instanceof T t` declares t before the statement as `T t = cast(T) x;` (a cast has no effect, so it
// can move there) and tests `t !is null`; t is null wherever Java leaves it unassigned.
func (t *translator) instanceOf(n *Node) expr {
	left, right := n.Field("left"), n.Field("right")
	if n.Field("pattern") != nil || !t.variable(left) {
		refuse("instanceof", "%s", n.Text())
	}
	x := t.expr(left)
	if x.t.Kind != Ref || x.t.IsAny() {
		refuse("instanceof", "of %s", x.t)
	}
	target, err := t.env.Type(right.Text())
	must(err)
	if target.Kind != Ref {
		refuse("instanceof", "a %s", target)
	}
	d, err := t.env.D(target)
	must(err)
	t.use(B25)
	if name := n.Field("name"); name != nil {
		if !t.stmt.hoist {
			refuse("instanceof pattern", "in a statement whose declaration can't go first")
		}
		l := t.declare(name.Text(), target)
		t.stmt.pre = append(t.stmt.pre, d+" "+l.d+" = cast("+d+") "+x.text+";")
		return expr{text: l.d + " !is null", t: TBoolean}
	}
	return expr{text: "(cast(" + d + ") " + x.text + ") !is null", t: TBoolean}
}

// otherField is B26: a field of another object of the class (`other.x` in equals), read through its D storage.
// Java throws NullPointerException for a null object, so the B22 check goes before the statement unless the
// variable is a pattern binding the statement already tested.
func (t *translator) otherField(recv expr, field *Node) expr {
	name := field.Text()
	v, err := t.env.Field(name)
	must(err)
	t.checkName(field, v)
	if v.Static {
		refuse("static field through a reference", "%s", name)
	}
	t.use(B26)
	if !t.nonNull[recv.text] {
		switch {
		case !t.stmt.hoist:
			refuse("null check", "%s.%s in a statement whose check can't go first", recv.text, name)
		case t.cond > 0:
			refuse("null check", "%s.%s in a conditionally evaluated operand", recv.text, name)
		case t.stmt.effects:
			refuse("null check", "%s.%s after an effect in its statement", recv.text, name)
		}
		t.stmt.pre = append(t.stmt.pre, "?"+recv.text)
		t.attrs.Nothrow, t.attrs.NoGC = false, false
	}
	if v.Member != "" {
		t.refs[v.Member] = true
	}
	return expr{text: recv.text + "." + v.D, t: v.Type, atom: true}
}

// chainedCall is B29: `a.b().c(...)`. Java evaluates a.b(), then c's arguments, then throws NullPointerException
// for a null result. The receiver call moves in front of the statement into a local (it is the statement's first
// effect, so nothing is reordered), with B22's check after it; c's arguments must have no effect.
func (t *translator) chainedCall(object *Node, name string, n *Node) expr {
	if !t.stmt.hoist || t.cond > 0 || t.stmt.effects {
		refuse("chained call", "%s() where its receiver can't move first", name)
	}
	inner := t.expr(object)
	if inner.t.Kind != Ref {
		refuse("chained call", "on %s", inner.t)
	}
	callees, err := t.env.Methods(inner.t.Name, name, false)
	must(err)
	t.chained++
	local := "receiver" + strconv.Itoa(t.chained)
	for t.visibleD(local) {
		local += "_"
	}
	t.stmt.pre = append(t.stmt.pre, "auto "+local+" = "+inner.text+";")
	t.stmt.effects = false
	args := t.args(n)
	if t.stmt.effects {
		refuse("chained call", "%s() with arguments that have an effect", name)
	}
	c := t.choose(n, name, callees, args)
	t.mapped(c, "unmapped callee")
	if !t.env.ValueType(inner.t.Name) {
		t.stmt.pre = append(t.stmt.pre, "?"+local)
		t.attrs.Nothrow, t.attrs.NoGC = false, false
	}
	t.use(B29)
	t.attrs = t.attrs.Meet(c.Attrs)
	texts := make([]string, len(args))
	for i, a := range args {
		texts[i] = t.coerce(a, c.Params[i], "argument")
	}
	t.stmt.effects = true
	if c.Access != "" {
		t.accessed[c.Element] = true
		return expr{text: c.Access + "(" + strings.Join(append([]string{local}, texts...), ", ") + ")",
			t: c.Returns, atom: true}
	}
	return expr{text: local + "." + c.D + "(" + strings.Join(texts, ", ") + ")", t: c.Returns, atom: true}
}

// Unknown names a reference type that doesn't resolve (an unmapped callee's parameter or result).
const Unknown = "?"

// arrayElement is B31: `a[i]` on an array variable is `a[checkIndex(i, a.length)]`, so an index outside the array
// throws ArrayIndexOutOfBoundsException as Java does (D's own bounds check stays on behind it). A null D array is
// empty, so Java's NullPointerException becomes that exception (R26).
func (t *translator) arrayElement(n *Node) expr {
	array, index := n.Field("array"), n.Field("index")
	if !t.variable(array) {
		refuse("array access", "on %s", array.K)
	}
	a := t.expr(array)
	if a.t.Kind != Array {
		refuse("array access", "on %s", a.t)
	}
	i := t.expr(index)
	if !i.t.Integral() || i.t.Name == "long" {
		refuse("array index", "of %s", i.t)
	}
	t.use(B31)
	t.adapted["R26"] = true
	t.env.Import(helperArrays, "checkIndex")
	t.attrs.Nothrow, t.attrs.NoGC = false, false
	t.stmt.effects = true
	return expr{text: a.text + "[checkIndex(" + i.text + ", " + a.text + ".length)]", t: *a.t.Elem, atom: true}
}

// zeroInit reports whether D's default value of an element type is Java's (float, double and char differ).
func zeroInit(t JType) bool {
	return t.Kind != Prim || (t.Name != "float" && t.Name != "double" && t.Name != "char")
}

// newArray is B31: `new T[n]` is `new T[](checkSize(n))` (NegativeArraySizeException for a negative size) for an
// element type whose D default is Java's; `new T[] {...}` is a D array literal of converted elements.
func (t *translator) newArray(n *Node) expr {
	if len(firstKindAll(n, "annotation")) > 0 {
		refuse("annotated array type", "")
	}
	elem, err := t.env.Type(n.Field("type").Text())
	must(err)
	dims := n.Fields("dimensions")
	if value := n.Field("value"); value != nil {
		if len(dims) != 1 || dims[0].K != "dimensions" || strings.Count(dims[0].Text(), "[") != 1 {
			refuse("array creation", "%s", n.Text())
		}
		return t.arrayLiteral(value, elem)
	}
	if len(dims) != 1 || dims[0].K != "dimensions_expr" {
		refuse("multidimensional array creation", "%s", n.Text())
	}
	if !zeroInit(elem) {
		refuse("array creation", "of %s (D's default element differs from Java's)", elem)
	}
	size := t.expr(dims[0].Kids()[0])
	if !size.t.Integral() || size.t.Name == "long" {
		refuse("array size", "of %s", size.t)
	}
	d, err := t.env.D(elem)
	must(err)
	t.use(B31)
	t.env.Import(helperArrays, "checkSize")
	t.attrs.Nothrow, t.attrs.NoGC = false, false
	t.stmt.effects = true
	return expr{text: "new " + d + "[](checkSize(" + size.text + "))", t: JType{Kind: Array, Elem: &elem}, atom: true}
}

// arrayLiteral is an array initializer's elements as a D array literal (an empty one is null: R26).
func (t *translator) arrayLiteral(value *Node, elem JType) expr {
	if elem.Kind == Array {
		refuse("nested array initializer", "")
	}
	t.use(B31)
	var parts []string
	for _, e := range value.Kids() {
		parts = append(parts, t.convert(e, elem, "assignment"))
	}
	t.attrs.NoGC = false
	if len(parts) == 0 {
		t.adapted["R26"] = true
		return expr{text: "null", t: JType{Kind: Array, Elem: &elem}, atom: true}
	}
	return expr{text: "[" + strings.Join(parts, ", ") + "]", t: JType{Kind: Array, Elem: &elem}, atom: true}
}

func firstKindAll(n *Node, kind string) []*Node {
	var out []*Node
	for _, c := range n.C {
		if c.K == kind {
			out = append(out, c)
		}
	}
	return out
}
