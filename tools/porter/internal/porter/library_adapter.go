// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"strconv"
	"strings"
	"sync"

	"flint/tools/porter/internal/ir"
)

// ---- R3's interface adapters (the whole-library compile) ----
//
// A lambda's class (B50) or a local class (B49) implementing an interface with default methods extends the
// interface's adapter: an abstract class of the root class (ADR-038 decision 2) that mixes the interface's default
// methods in once, declared beside the interface. Mixing `Defaults` into the lambda's own class would recurse when the
// lambda is created inside one of the interface's default methods (Predicate.negate, Comparator.reversed): the
// mixin declares the lambda's class, which mixes the template in again (D: "recursive mixin instantiation").

// adapterSet are the interfaces whose adapter a lambda or local class names, by type ID.
type adapterSet struct {
	mu  sync.Mutex
	ids map[string]bool
}

func (a *adapterSet) add(id string) {
	a.mu.Lock()
	defer a.mu.Unlock()
	if a.ids == nil {
		a.ids = map[string]bool{}
	}
	a.ids[id] = true
}

func (a *adapterSet) has(id string) bool {
	a.mu.Lock()
	defer a.mu.Unlock()
	return a.ids[id]
}

// needsAdapter reports whether an interface declares a default method (R3's Defaults) or redeclares one of the root
// class's methods: D doesn't take a base class's function as an interface's implementation, so the adapter forwards
// it (Comparator's equals).
func needsAdapter(t *ir.Node) bool {
	for _, m := range t.Members {
		if m.K == "Method" && (hasMod(m.Mods, "default") || objectMethod(m)) {
			return true
		}
	}
	return false
}

// objectMethod reports whether an interface method redeclares Object's equals, hashCode or toString.
func objectMethod(m *ir.Node) bool {
	if m.K != "Method" || hasMod(m.Mods, "default") || hasMod(m.Mods, "static") {
		return false
	}
	switch m.Name {
	case "equals":
		return len(m.Params) == 1 && m.Params[0].Type == "Ljava/lang/Object;"
	case "hashCode", "toString":
		return len(m.Params) == 0
	}
	return false
}

// adapterName is the D name of an interface's adapter in its module: its spelling there, dots as underscores.
func adapterName(lt *libType) string {
	rel := strings.TrimPrefix(lt.d, lt.top().module+".")
	return strings.ReplaceAll(rel, ".", "_") + "_Adapter"
}

// InterfaceAdapter is ir's adapter fact (R3): the base class spelling and import of the interface's adapter, "" when
// the interface declares no default method.
func (c *libCalls) InterfaceAdapter(owner *ir.Node, sig string) (string, []string, *ir.Refusal) {
	lt := c.l.typeOfSig(sig)
	if lt == nil {
		return "", nil, nil
	}
	t := c.nodes[lt.id]
	if t == nil || t.DKind != "interface" || !needsAdapter(t) {
		return "", nil, nil
	}
	for o := lt.outer; o != nil; o = o.outer {
		if len(o.node.TypeParams) > 0 {
			return "", nil, &ir.Refusal{Form: "interface adapter", Detail: lt.id + " is nested in a generic type",
				Slice: "rulebook", Rule: "R3"}
		}
	}
	if super := c.inheritedDefault(t, map[string]bool{}); super != "" {
		// D's mixin of a sub-interface's Defaults doesn't carry its super-interface's (and mixing both would collide)
		return "", nil, &ir.Refusal{Form: "interface adapter", Detail: lt.id + " inherits default methods of " + super,
			Slice: "rulebook", Rule: "R3"}
	}
	spelling, _, r := c.st.Facts().TypeD(owner, nil, sig)
	if r != nil {
		return "", nil, r
	}
	name := adapterName(lt)
	args := ""
	if len(lt.node.TypeParams) > 0 {
		i := strings.Index(spelling, "!")
		if i < 0 {
			return "", nil, &ir.Refusal{Form: "interface adapter", Detail: spelling + " has no instance arguments",
				Slice: "rulebook", Rule: "R3"}
		}
		args = spelling[i:]
	}
	c.l.adapters.add(lt.id)
	return name + args, []string{name + "=" + lt.top().module + "." + name}, nil
}

// placeAdapters declares, at a unit's module level, the adapter of each of its interfaces a lambda or local class
// names.
func (l *library) placeAdapters(p *Printer, u *ir.Unit) {
	root := l.types["java.lang.Object"]
	if root == nil || len(u.Decls) == 0 {
		return
	}
	var visit func(t *ir.Node)
	visit = func(t *ir.Node) {
		for _, m := range t.Members {
			if m.K == "Type" {
				visit(m)
			}
		}
		lt := l.types[libCanonical(strings.TrimPrefix(t.Sym, "T:"))]
		if t.DKind != "interface" || lt == nil || !l.adapters.has(lt.id) {
			return
		}
		rel := strings.TrimPrefix(lt.d, lt.top().module+".")
		params := typeParamList(t)
		iface, mixin := rel, rel+".Defaults"
		if params != "" {
			iface = rel + "!" + params
			mixin = iface + ".Defaults!" + params
		}
		text := "/// R3 (ADR-038): the base class of the lambdas and local classes that implement `" + rel + "`: the root " +
			"class with its default methods.\nabstract class " + adapterName(lt) + params + " : " + root.dname + ", " +
			iface + "\n{\n"
		if printsDefaults(t) {
			text += "    mixin " + mixin + ";\n"
		}
		for _, m := range t.Members {
			if !objectMethod(m) {
				continue
			}
			switch m.Name {
			case "equals":
				text += "    override bool equals(" + m.Params[0].DType + " obj)\n    {\n        return super.equals(obj);\n    }\n"
			case "hashCode":
				text += "    override int hashCode()\n    {\n        return super.hashCode();\n    }\n"
			case "toString":
				text += "    override string toString()\n    {\n        return super.toString();\n    }\n"
			}
		}
		text += "}"
		n := &ir.Node{K: "Alias", Name: "interface adapter", By: "compile-library", Implicit: true}
		p.Verbatim[n] = "\n\n" + text
		u.Decls = append(u.Decls, n)
		addForcedImport(u.Decls[0], root.dname+"="+root.d)
		l.analysis.note("CL56", lt.id)
	}
	for _, d := range u.Decls {
		if d.K == "Type" {
			visit(d)
		}
	}
}

// printsDefaults reports whether an interface's printed declaration has R3's `mixin template Defaults`: a default
// method with a body (a stub's included).
func printsDefaults(t *ir.Node) bool {
	for _, m := range t.Members {
		if m.K == "Method" && hasMod(m.Mods, "default") && m.Body != nil {
			return true
		}
	}
	return false
}

// inheritedDefault is a super-interface of t with a default method t doesn't redeclare ("" when none).
func (c *libCalls) inheritedDefault(t *ir.Node, seen map[string]bool) string {
	own := map[string]bool{}
	for _, m := range t.Members {
		if m.K == "Method" {
			own[m.Name+"/"+strconv.Itoa(len(m.Params))] = true
		}
	}
	var walk func(n *ir.Node) string
	walk = func(n *ir.Node) string {
		for _, sig := range n.Interfaces {
			slt := c.l.typeOfSig(sig)
			if slt == nil || seen[slt.id] {
				continue
			}
			seen[slt.id] = true
			s := c.nodes[slt.id]
			if s == nil {
				continue
			}
			for _, m := range s.Members {
				if m.K == "Method" && hasMod(m.Mods, "default") && !own[m.Name+"/"+strconv.Itoa(len(m.Params))] {
					return slt.id
				}
			}
			if id := walk(s); id != "" {
				return id
			}
		}
		return ""
	}
	return walk(t)
}

// overrideAdapterDefaults marks `override` on a class's own functions that its adapter base already declares through
// the interface's Defaults (Matcher#results' MatchResultIterator declares Iterator's forEachRemaining): D requires
// the keyword for a base class's function, where Java's default method needs none.
func (l *library) overrideAdapterDefaults(d *ir.Node, base string) {
	name, args := templateArgsOf(base)
	name = lastPart(name)
	var iface *ir.Node
	l.adapters.mu.Lock()
	for id := range l.adapters.ids {
		if lt := l.types[id]; lt != nil && adapterName(lt) == name {
			iface = l.calls.nodes[id]
		}
	}
	l.adapters.mu.Unlock()
	if iface == nil {
		return
	}
	sub := map[string]string{}
	for i, tp := range iface.TypeParams {
		if i < len(args) {
			sub[dNameOf(tp)] = args[i]
		}
	}
	defaults := map[string]bool{}
	for _, x := range iface.Members {
		if x.K == "Method" && hasWord(x.Mods, "default") && x.Body != nil {
			var ps []string
			for _, p := range paramTypes(x) {
				ps = append(ps, substitute(p, sub))
			}
			defaults[dNameOf(x)+"("+normType(strings.Join(ps, ","))+")"] = true
		}
	}
	for _, x := range d.Members {
		if x.K == "Method" && x.Role == "method" && !hasWord(x.DMods, "override") &&
			defaults[dNameOf(x)+"("+normType(strings.Join(paramTypes(x), ","))+")"] {
			x.DMods = append(x.DMods, "override")
		}
	}
}
