// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"sort"
	"strings"

	"flint/tools/porter/internal/body"
)

// R28: Java's protected includes package access, D's doesn't (a D protected member is visible to subclasses and its
// own module only, and one leaf module per type puts every JDK type in its own module). The member stays D
// `protected`, so subclasses override and call it as in Java, and a same-package class that calls it goes through a
// private abstract subclass in its own module with one static forwarder per member, the hand ports' convention
// (Mac's SpiAccess over MacSpi, the tests' exposers of Spring's protected methods). The body translator spells such
// a call `OwnerAccess.member(receiver, args)`, and Derive appends the forwarders the type's translated bodies use.

// accessNeed is one forwarder: the protected member of owner a body calls.
type accessNeed struct {
	element string // the protected member's element id
	class   string // the private subclass: "<Owner>Access"
	owner   string // the owner's D type as the module spells it
	name    string // the member's D name
	static  bool
	returns string
	params  []string    // D types
	imports [][2]string // (name, symbol) the forwarder needs, recorded only when a body uses it
}

func (a *accessNeed) call() string { return a.class + "." + a.name }

// protectedAccess is the forwarder a call of a manifest member needs from this class, or nil when D admits the call
// as written: a protected member of a type in the class's own Java package that is not one of its supertypes, and
// whose owner can be subclassed.
func (e *typeEnv) protectedAccess(owner string, m Member, c *body.Callee) *accessNeed {
	if str(m.Visibility) != "protected" || c.Unmapped != "" {
		return nil
	}
	entry, self := e.u.Types[owner], e.u.Types[e.ctx.typeID]
	if entry == nil || self == nil || str(entry.T.Package) != str(self.T.Package) || entry.T.Kind != "class" {
		return nil
	}
	if plan := e.u.Plans[owner]; plan != nil && plan.kind() == "final class" {
		return nil // no subclass reaches it (the compile check refuses a body that calls it)
	}
	for _, s := range e.supertypes(e.ctx.typeID, false) {
		if s == owner {
			return nil // a subclass reaches it as D's protected allows
		}
	}
	row := MappedRow(e.u, owner)
	if row == nil || row.DName() == "" {
		return nil
	}
	saved := e.ctx.scope.Used
	e.ctx.scope.Used = saved.clone()
	defer func() { e.ctx.scope.Used = saved }()
	spelled, name, imported := NestedRef(e.u, owner, row)
	need := &accessNeed{element: c.Element, class: strings.ReplaceAll(spelled, ".", "") + "Access", owner: spelled,
		name: lastPart(c.D), static: c.Static, returns: "void"}
	if c.Returns.Kind != body.Void {
		d, err := e.D(c.Returns)
		if err != nil {
			return nil
		}
		need.returns = d
	}
	for _, p := range c.Params {
		d, err := e.D(p)
		if err != nil {
			return nil
		}
		need.params = append(need.params, d)
	}
	e.ctx.scope.Used.Set(name, imported)
	for _, k := range e.ctx.scope.Used.Keys {
		if _, ok := saved.M[k]; !ok {
			need.imports = append(need.imports, [2]string{k, e.ctx.scope.Used.M[k]})
		}
	}
	return need
}

// accessText is the private subclasses that forward the protected members a type's translated bodies call.
func accessText(ctx *context) string {
	byClass := map[string][]*accessNeed{}
	seen := map[string]bool{}
	for _, g := range ctx.generated {
		for _, a := range g.Access {
			key := a.class + "." + a.name + "(" + strings.Join(a.params, ",") + ")"
			if !seen[key] {
				seen[key] = true
				byClass[a.class] = append(byClass[a.class], a)
				for _, imp := range a.imports {
					ctx.scope.Used.Set(imp[0], imp[1])
				}
			}
		}
	}
	classes := make([]string, 0, len(byClass))
	for c := range byClass {
		classes = append(classes, c)
	}
	sort.Strings(classes)
	var out strings.Builder
	for _, class := range classes {
		needs := byClass[class]
		sort.Slice(needs, func(i, j int) bool {
			if needs[i].name != needs[j].name {
				return needs[i].name < needs[j].name
			}
			return strings.Join(needs[i].params, ",") < strings.Join(needs[j].params, ",")
		})
		owner := needs[0].owner
		var b strings.Builder
		b.WriteString("/// R28: Java's same-package access to `" + owner + "`'s protected members, which D's protected " +
			"doesn't give this module.\nprivate abstract class " + class + " : " + owner + "\n{\n    @disable this();\n")
		for _, a := range needs {
			var params, args []string
			if !a.static {
				params = append(params, owner+" target")
			}
			for i, p := range a.params {
				params = append(params, p+" a"+string(rune('0'+i)))
				args = append(args, "a"+string(rune('0'+i)))
			}
			target := "target."
			if a.static {
				target = owner + "."
			}
			ret := "return "
			if a.returns == "void" {
				ret = ""
			}
			b.WriteString("\n    static " + a.returns + " " + a.name + "(" + strings.Join(params, ", ") + ")\n    {\n        " +
				ret + target + a.name + "(" + strings.Join(args, ", ") + ");\n    }\n")
		}
		b.WriteString("}")
		text, err := formatTop(ctx.u.Root, b.String())
		if err != nil {
			text = b.String()
		}
		out.WriteString("\n\n" + text)
	}
	return out.String()
}
