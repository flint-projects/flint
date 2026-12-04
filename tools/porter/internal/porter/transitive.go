// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"regexp"
	"sort"
	"strings"

	"flint/tools/porter/internal/py"
)

// Transitive emission (ADR-037 Phase B, compiler-ir.md 1.14): a batch emits the types its own declarations and bodies
// need, when the porter can derive them, so a body waiting on such a type is unblocked in the same run (B8's batch
// fixpoint settles the rest).
//
// What a batch pulls in:
//   - **Member types the API manifests leave out** (R13): a private or package-private nested class or interface of
//     an emitted type, which the manifest doesn't list because it isn't public API (`LinkedList.Node`,
//     `ReentrantReadWriteLock.Sync`). It is needed when a declaration or a body of its outer type (or of another member
//     type the batch emits) names it. It is emitted under R13's rules, in its outer type's region and module (so the
//     package placement, the DUB reachability rule and the outer type's closure probe and leaf budget are the outer
//     type's), with a manifest entry synthesized from its declaration so other bodies of the batch can call it.
//   - Not pulled: enums, records and annotations (R15, R18), an inner class of a generic type, serialization proxies,
//     member types ported by hand, the member types of a type whose port plan says `"nested": "pending"`, and a member
//     type nothing names.
//
// Every pulled type is recorded (`Porter.Pulled`) with the declaration that needs it; `--emit` reports them in its
// summary (`pulledTypes`).

// Pull is one type a batch pulled in, and why.
type Pull struct {
	Type string
	Why  string
}

// wordRe matches a Java identifier as a whole word.
func wordRe(name string) *regexp.Regexp {
	return regexp.MustCompile(`(^|[^\w$])` + regexp.QuoteMeta(name) + `([^\w$]|$)`)
}

// memberTexts are the texts of a type's own member declarations a member type may be named in, keyed by what each one
// is (for the pull's reason): field types and initializers, method and constructor signatures and bodies, and
// supertypes. A nested type's own members are not included.
func memberTexts(typeID string, decl *TypeDecl) [][2]string {
	var out [][2]string
	add := func(what string, texts ...*string) {
		for _, t := range texts {
			if t != nil && *t != "" {
				out = append(out, [2]string{what, *t})
			}
		}
	}
	add("the supertypes of "+typeID, decl.Superclass, decl.Interfaces)
	for _, f := range decl.Fields {
		for _, d := range f.Declarators {
			add("field "+typeID+"#"+d.Name, f.Type, d.Value)
		}
	}
	callables := append(append([]*Callable(nil), decl.Constructors...), decl.Methods...)
	for i, c := range callables {
		name := c.Name
		if i < len(decl.Constructors) {
			name = "<init>"
		}
		what := typeID + "#" + name + "(" + parameterTypes(c.Parameters) + ")"
		add("the signature of "+what, c.Type)
		for i := range c.Parameters {
			add("the signature of "+what, c.Parameters[i].Type)
		}
		add("the body of "+what, c.Body)
	}
	for _, init := range decl.Initializers {
		init := init
		add("an initializer of "+typeID, &init)
	}
	return out
}

// pullable is why a member type absent from the manifests can't be pulled in, or "".
func pullable(u *Universe, outer *Item, decl *TypeDecl) string {
	if plan := u.Plans[outer.Type]; plan != nil && plan.Nested == "pending" {
		return "the port plan keeps the nested types pending"
	}
	if decl.Kind != "class" && decl.Kind != "interface" {
		return "a " + decl.Kind
	}
	for _, m := range decl.Methods {
		if (m.Name == "readResolve" || m.Name == "writeReplace") && len(m.Parameters) == 0 {
			return "a serialization proxy"
		}
	}
	if generic(outer.Class) && !javaStatic(outer.Class, decl) {
		return "an inner class of a generic type"
	}
	return ""
}

// neededNested are the member types of item the manifests leave out that item's declarations (or those of another
// member type the batch emits) name, with the first declaration naming each: a fixpoint over the emitted member types.
func neededNested(u *Universe, item *Item) map[string]string {
	emitted := map[string]*TypeDecl{} // member types whose texts count: the manifest's, and those pulled so far
	candidates := map[string]*TypeDecl{}
	for _, decl := range item.Class.Types {
		id := item.Type + "." + decl.Name
		if _, pinned := u.Types[id]; pinned {
			if nestedPlan(u, item, decl) == "" {
				emitted[id] = decl
			}
			continue
		}
		if pullable(u, item, decl) == "" {
			candidates[id] = decl
		}
	}
	needed := map[string]string{}
	if len(candidates) == 0 {
		return needed
	}
	texts := memberTexts(item.Type, item.Class)
	for {
		added := false
		for _, id := range sortedDeclKeys(candidates) {
			if _, ok := needed[id]; ok {
				continue
			}
			re := wordRe(candidates[id].Name)
			for _, t := range texts {
				if re.MatchString(t[1]) {
					needed[id] = t[0]
					emitted[id] = candidates[id]
					texts = append(texts, memberTexts(id, candidates[id])...)
					added = true
					break
				}
			}
		}
		if !added {
			break
		}
	}
	return needed
}

func sortedDeclKeys(m map[string]*TypeDecl) []string {
	out := make([]string, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}

// visibilityOfDecl is a declaration's Java access: public, protected, private or package.
func visibilityOfDecl(mods []string) string {
	for _, v := range []string{"public", "protected", "private"} {
		if has(mods, v) {
			return v
		}
	}
	return "package"
}

// synthesizeEntry registers a manifest entry for a member type the API manifests leave out, read from its
// declaration: its members (every one, private included, since only its outer type's bodies use it), supertypes and
// type parameters, as the manifest generator writes them.
func synthesizeEntry(u *Universe, outer *Item, decl *TypeDecl, id string) {
	o := u.Types[outer.Type]
	if o == nil {
		return
	}
	vis := visibilityOfDecl(decl.Modifiers)
	t := &ManifestType{ID: id, Package: o.T.Package, Module: o.T.Module, File: o.T.File, Kind: decl.Kind,
		Visibility: &vis}
	if decl.Superclass != nil && *decl.Superclass != "" {
		t.Extends = append(t.Extends, py.Strip(*decl.Superclass))
	}
	if decl.Interfaces != nil {
		for _, i := range SplitArguments(*decl.Interfaces) {
			if i = py.Strip(i); i != "" {
				t.Extends = append(t.Extends, i)
			}
		}
	}
	if decl.TypeParameters != nil {
		params := py.Strip(*decl.TypeParameters)
		params = strings.TrimSuffix(strings.TrimPrefix(params, "<"), ">")
		for _, p := range SplitArguments(params) {
			t.TypeParameters = append(t.TypeParameters, py.Strip(p))
		}
	}
	strp := func(s string) *string { return &s }
	for _, f := range decl.Fields {
		for _, d := range f.Declarators {
			ft := str(f.Type) + str(d.Dimensions)
			t.Members = append(t.Members, Member{Kind: "field", Name: d.Name, Signature: strp(d.Name),
				Visibility: strp(visibilityOfDecl(f.Modifiers)), Modifiers: memberModifiers(f.Modifiers),
				Type: strp(ft)})
		}
	}
	params := func(ps []Param) []string {
		out := []string{}
		for _, p := range ps {
			text := p.TypeText()
			if p.Variadic {
				text += "..."
			}
			out = append(out, text+" "+p.Name)
		}
		return out
	}
	for _, c := range decl.Constructors {
		t.Members = append(t.Members, Member{Kind: "constructor", Name: "<init>",
			Signature: strp("<init>(" + parameterTypes(c.Parameters) + ")"), Visibility: strp(visibilityOfDecl(c.Modifiers)),
			Modifiers: memberModifiers(c.Modifiers), Parameters: params(c.Parameters)})
	}
	if len(decl.Constructors) == 0 && decl.Kind == "class" {
		// Java's default constructor has the class's access
		t.Members = append(t.Members, Member{Kind: "constructor", Name: "<init>", Signature: strp("<init>()"),
			Visibility: strp(vis), Parameters: []string{}})
	}
	for _, m := range decl.Methods {
		mods := memberModifiers(m.Modifiers)
		if decl.Kind == "interface" && m.Body != nil && !has(mods, "static") && !has(mods, "private") {
			mods = append(mods, "default")
		}
		var tps []string
		if m.TypeParameters != nil && py.Strip(*m.TypeParameters) != "" {
			inner := strings.TrimSuffix(strings.TrimPrefix(py.Strip(*m.TypeParameters), "<"), ">")
			for _, p := range SplitArguments(inner) {
				tps = append(tps, py.Strip(p))
			}
		}
		t.Members = append(t.Members, Member{Kind: "method", Name: m.Name, Signature: strp(Signature(m)),
			Visibility: strp(visibilityOfDecl(m.Modifiers)), Modifiers: mods,
			Type: strp(str(m.Type) + str(m.Dimensions)), Parameters: params(m.Parameters), TypeParameters: tps})
	}
	// not added to BySimple: the member type is named only inside its outer type, where scopes resolve it through the
	// outer type, and a new simple name must not make another type's resolution ambiguous
	if u.loadedTypes == nil { // copy on write: the loaded map may be shared with clones (the porter gate's)
		u.loadedTypes = u.Types
		u.Types = make(map[string]*TypeEntry, len(u.loadedTypes)+16)
		for k, v := range u.loadedTypes {
			u.Types[k] = v
		}
	}
	u.Types[id] = &TypeEntry{Project: o.Project, Tag: o.Tag, T: t}
}

// memberModifiers are the manifest's modifiers of a member: the non-access ones, in source order.
func memberModifiers(mods []string) []string {
	var out []string
	for _, m := range mods {
		switch m {
		case "public", "protected", "private":
		default:
			out = append(out, m)
		}
	}
	return out
}

// unusedPulled are the pulled member types (direct children of item) that item's derivation names nowhere but in
// their own declaration, their R13 alias and pending lines: nothing the batch emits needs them.
func unusedPulled(item *Item, d *Derived) []string {
	var out []string
	full := withoutPending(d.Text)
	for _, c := range item.Nested {
		nd, ok := item.nested[c.Type]
		if !c.Pulled || !ok {
			continue
		}
		own := withoutPending(nd.Text)
		names := []string{DName(c.Class.Name)}
		if c.Hoisted {
			names = append(names, lastPart(c.Symbol))
		}
		used := false
		for _, name := range names {
			re := wordRe(name)
			uses := len(re.FindAllStringIndex(full, -1)) - len(re.FindAllStringIndex(own, -1))
			if c.Hoisted {
				uses-- // its alias line names it, and the hoisted name, once each
			}
			used = used || uses > 0
		}
		if !used {
			out = append(out, c.Type)
		}
	}
	sort.Strings(out)
	return out
}

// withoutPending is a derivation's text without its `// port:pending` lines and its `port:body` regions: hand-written
// bodies declare what they use themselves (a local class may share a member type's name).
func withoutPending(text string) string {
	lines := strings.Split(text, "\n")
	kept := lines[:0]
	inBody := false
	for _, l := range lines {
		switch {
		case strings.Contains(l, "// port:body "):
			inBody = true
		case strings.Contains(l, "// port:end-body"):
			inBody = false
		case !inBody && !strings.Contains(l, "// port:pending "):
			kept = append(kept, l)
		}
	}
	return strings.Join(kept, "\n")
}
