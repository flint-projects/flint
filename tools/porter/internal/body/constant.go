// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

import "strings"

// Constant initializers (rulebook, "Body forms", B33): a static final field of a primitive or String type whose
// initializer is a constant expression (JLS 15.29) is a D `enum` with the expression translated by the body forms.
// A constant expression has no effect, so it may be evaluated at compile time in either language: literals,
// casts to a primitive type, the unary and binary operators, ?:, and simple or qualified names of other constants.
// Floating-point arithmetic is refused, because D may fold it at a higher precision than Java's strict IEEE
// double, and so are floating-to-integral casts.

// constantKinds are the syntax a constant expression may use.
var constantKinds = map[string]bool{"decimal_integer_literal": true, "hex_integer_literal": true,
	"octal_integer_literal": true, "binary_integer_literal": true, "decimal_floating_point_literal": true,
	"hex_floating_point_literal": true, "true": true, "false": true, "character_literal": true,
	"string_literal": true, "parenthesized_expression": true, "unary_expression": true, "binary_expression": true,
	"ternary_expression": true, "cast_expression": true, "identifier": true, "field_access": true,
	"scoped_identifier": true, "type_identifier": true, "integral_type": true, "floating_point_type": true,
	"boolean_type": true}

// ConstantResult is a translated constant initializer.
type ConstantResult struct {
	Text  string   // the D expression
	Rules []string // the body forms it uses, B33 included
	Refs  []string // the class's own constants it reads (element ids)
}

// TranslateConstant translates a constant field's initializer to a D expression of the target type (primitive or
// String). Every field it reads must be a static final constant of a primitive or String type (env reports
// others as not final or not static, and such a read is refused).
func TranslateConstant(env Env, ast *Node, target JType, this string) (res *ConstantResult, err error) {
	defer func() {
		if r := recover(); r != nil {
			if ref, ok := r.(*Refusal); ok {
				res, err = nil, ref
				return
			}
			panic(r)
		}
	}()
	if target.Kind != Prim && target.Kind != Str {
		refuse("constant", "of type %s (only primitives and String are constants)", target)
	}
	ast.Walk(func(n *Node) bool {
		if n.Named() && !constantKinds[n.K] {
			refuse("constant expression", "%s", n.K)
		}
		if n.K == "string_literal" && strings.HasPrefix(n.Text(), `"""`) {
			refuse("text block", "")
		}
		return true
	})
	t := &translator{env: constantEnv{env}, member: Member{Static: true, This: this}, rules: map[string]bool{},
		attrs: All, refs: map[string]bool{}, used: map[string]bool{}, adapted: map[string]bool{},
		nonNull: map[string]bool{}, missing: map[string]bool{}}
	t.push()
	t.inConstant = true
	t.use(B33)
	e := t.expr(ast)
	if len(t.adapted) > 0 {
		refuse("constant", "with R26's difference")
	}
	text := t.coerce(e, target, "assignment")
	res = &ConstantResult{Text: text}
	for r := range t.rules {
		res.Rules = append(res.Rules, r)
	}
	sortRules(res.Rules)
	for r := range t.refs {
		res.Refs = append(res.Refs, r)
	}
	sortStrings(res.Refs)
	return res, nil
}

// constantEnv narrows an Env to what a constant expression may read: static final fields of a primitive or String
// type, and no calls.
type constantEnv struct{ Env }

func constantVar(v *Var, err error) (*Var, error) {
	if err != nil {
		return nil, err
	}
	if !v.Static || !v.Final || v.Missing != "" || (v.Type.Kind != Prim && v.Type.Kind != Str) {
		return nil, Refuse("non-constant name", "%s", v.D)
	}
	return v, nil
}

func (c constantEnv) Field(name string) (*Var, error) { return constantVar(c.Env.Field(name)) }

func (c constantEnv) StaticField(typeID, name string) (*Var, error) {
	return constantVar(c.Env.StaticField(typeID, name))
}

func (c constantEnv) Methods(typeID, name string, static bool) ([]*Callee, error) {
	return nil, Refuse("call in a constant", "%s", name)
}

func (c constantEnv) Constructors(typeID string) ([]*Callee, error) {
	return nil, Refuse("new in a constant", "%s", typeID)
}
