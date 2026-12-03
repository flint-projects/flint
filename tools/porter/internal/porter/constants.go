// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"sort"
	"strings"

	"flint/tools/porter/internal/body"
)

// Constant initializers (B33): a static final field of a primitive or String type whose initializer is a constant
// expression but not a literal (`1 << 16`, `MAX - 1`, `"a" + B`, `Integer.MAX_VALUE / 2`) is an `enum` with the
// expression translated by the body forms. It may read the class's own constants, translated or literal, and
// constants of other types through their rows; anything else (a call, `new`, floating-point arithmetic) keeps it
// pending. Constants that read each other settle to a fixpoint, so none names a pending one.

// constantElement is one constant field the translator may write.
type constantElement struct {
	element string
	field   *Field
	decl    *Declarator
	jt      body.JType
	literal bool
}

// constantInitializers are the D expressions of the class's translatable non-literal constants, by element, with
// the imports each one needs added to the scope. Nil without the body translator.
func (b *BodyTranslator) constantInitializers(ctx *context, names map[string]string) map[string]string {
	if b == nil {
		return nil
	}
	env := &typeEnv{u: ctx.u, ctx: ctx, names: names, pendingFields: map[string]string{},
		siblings: map[string][]*sibling{}, available: map[string]bool{}, attrs: map[string]body.Attrs{}}
	consts := map[string]*constantElement{}
	var candidates []*constantElement
	for _, f := range ctx.decl.Fields {
		if !(ctx.javaInterface || (has(f.Modifiers, "static") && has(f.Modifiers, "final"))) {
			continue
		}
		for i := range f.Declarators {
			d := &f.Declarators[i]
			if str(d.Value) == "" || d.Name == "serialVersionUID" {
				continue
			}
			jt, err := env.Type(str(f.Type) + str(d.Dimensions))
			if err != nil || (jt.Kind != body.Prim && jt.Kind != body.Str) {
				continue
			}
			c := &constantElement{element: ctx.typeID + "#" + d.Name, field: f, decl: d, jt: jt,
				literal: Literal.MatchString(str(d.Value))}
			consts[d.Name] = c
			if !c.literal {
				candidates = append(candidates, c)
			}
		}
	}
	if len(candidates) == 0 {
		return nil
	}
	path, _, err := ctx.u.Source(ctx.item.Project, ctx.item.Tag, ctx.item.Type)
	if err != nil {
		return nil
	}
	file, err := b.file(path)
	if err != nil {
		return nil
	}
	cenv := &constantFields{typeEnv: env, consts: consts}
	base := ctx.scope.Used
	type translated struct {
		text string
		refs []string
		used *Used
	}
	results := map[string]*translated{}
	for _, c := range candidates {
		ast := file.Find(c.field.Line, "="+c.decl.Name)
		if ast == nil {
			continue
		}
		ctx.scope.Used = base.clone()
		res, err := body.TranslateConstant(cenv, ast, c.jt, ctx.typeID)
		if err != nil {
			continue
		}
		// laid out as the pinned dfmt lays the enum out, so the region is the formatter's fixed point
		formatted, err := formatTop(ctx.u.Root, "enum int x = "+res.Text+";")
		if err != nil || !strings.HasPrefix(formatted, "enum int x = ") || strings.Contains(formatted, "\n") {
			continue
		}
		text := strings.TrimSuffix(strings.TrimPrefix(formatted, "enum int x = "), ";")
		results[c.element] = &translated{text, res.Refs, ctx.scope.Used}
	}
	ctx.scope.Used = base
	for changed := true; changed; {
		changed = false
		for el, r := range results {
			for _, ref := range r.refs {
				name := ref[len(ctx.typeID)+1:]
				if c := consts[name]; c == nil || (!c.literal && results[ref] == nil) {
					delete(results, el)
					changed = true
					break
				}
			}
		}
	}
	out := map[string]string{}
	keys := make([]string, 0, len(results))
	for el := range results {
		keys = append(keys, el)
	}
	sort.Strings(keys)
	for _, el := range keys {
		r := results[el]
		out[el] = r.text
		for _, k := range r.used.Keys {
			if _, ok := base.M[k]; !ok {
				base.Set(k, r.used.M[k])
			}
		}
	}
	return out
}

// constantFields is the class's environment for a constant initializer: its own fields read only as constants of
// the class (static final, primitive or String, with an initializer).
type constantFields struct {
	*typeEnv
	consts map[string]*constantElement
}

func (c *constantFields) Field(name string) (*body.Var, error) {
	k := c.consts[name]
	if k == nil {
		if f, _ := c.typeEnv.field(name); f != nil {
			return nil, body.Refuse("non-constant name", "%s", name)
		}
		return c.typeEnv.Field(name) // an inherited field: the constant check of TranslateConstant applies
	}
	return &body.Var{D: DName(name), Type: k.jt, Final: true, Static: true, Member: k.element}, nil
}
