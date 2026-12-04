// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"regexp"
	"sort"
	"strings"

	"flint/tools/porter/internal/py"
)

// R13, nested and inner classes (docs/spring/api-mapping.md), in emit mode: a public or protected nested class,
// interface or constants-only enum of an emitted type is emitted with it, in the same region.
//   - A static nested class is a `static` nested D class with the same name (`KeyStore.PasswordProtection`), a
//     nested interface or enum a nested D interface or enum; its row names the D symbol through the outer type.
//   - An inner (non-static) class is a D nested class, which keeps its outer object as Java's does.
//   - A nested type of a generic type is hoisted out of the template to module level as `<Outer><Name>` and aliased
//     back inside it (`alias Name = OuterName;`), so it isn't instantiated per type argument; its row cites R13. An
//     inner class of a generic type would lose its outer object there and stays pending.
//
// A private or package-private nested class the batch needs is pulled in too (transitive.go). Anything else (other
// private and package-private nested types, annotations, records, enums with fields, methods or
// interfaces, serialization proxies with readResolve or writeReplace, nested types ported by hand, and the nested
// types of a type whose port plan says "nested": "pending") stays a `// port:pending <id>: a nested <kind> (R13)`
// line, as before. A nested type whose derivation
// fails, or that the compile check points into, is pending with the reason, without its outer type.

// javaStatic reports whether a member type is static in Java: declared static, an interface, enum, record or
// annotation (implicitly static), or a member of an interface.
func javaStatic(outer, decl *TypeDecl) bool {
	return has(decl.Modifiers, "static") || decl.Kind != "class" || outer.Kind == "interface"
}

// generic reports whether a declaration has type parameters (R27: a D template).
func generic(decl *TypeDecl) bool { return py.Strip(str(decl.TypeParameters)) != "" }

// nestedPlan is why a nested type isn't emitted under R13, or "".
func nestedPlan(u *Universe, outer *Item, decl *TypeDecl) string {
	id := outer.Type + "." + decl.Name
	if plan := u.Plans[outer.Type]; plan != nil && plan.Nested == "pending" {
		return "the port plan keeps the nested types pending"
	}
	entry, ok := u.Types[id]
	if !ok || (str(entry.T.Visibility) != "public" && str(entry.T.Visibility) != "protected" && u.Pulled[id] == "") {
		return "not public API"
	}
	if row := u.Rows[id]; row != nil && (row.Status == "ported" || row.Status == "adapted") && row.Generated == nil {
		return "ported by hand" // Provider.Service, PSource.PSpecified: hoisted by hand, their rows map them
	}
	for _, m := range decl.Methods {
		if (m.Name == "readResolve" || m.Name == "writeReplace") && len(m.Parameters) == 0 {
			// Certificate.CertificateRep, CertPath.CertPathRep: serialization proxies (jdk-port.md: Java serialization
			// is excluded)
			return "a serialization proxy"
		}
	}
	switch decl.Kind {
	case "class", "interface":
	case "enum":
		if why := constantsOnly(u, id, decl); why != "" {
			return why
		}
	default:
		return "a " + decl.Kind
	}
	if generic(outer.Class) && !javaStatic(outer.Class, decl) {
		return "an inner class of a generic type"
	}
	return ""
}

// constantsOnly is "" for an enum the rulebook ports as a plain D enum (R15: constants only), else why not.
func constantsOnly(u *Universe, typeID string, decl *TypeDecl) string {
	if len(decl.Fields) > 0 || len(decl.Methods) > 0 || len(decl.Constructors) > 0 || len(decl.Types) > 0 ||
		str(decl.Interfaces) != "" || len(decl.Initializers) > 0 {
		return "an enum with fields, methods or interfaces (R15, R18, R20)"
	}
	if len(enumConstants(u, typeID)) == 0 {
		return "an enum without constants"
	}
	return ""
}

// enumConstants are an enum's constants in declaration order, from its manifest.
func enumConstants(u *Universe, typeID string) []string {
	entry, ok := u.Types[typeID]
	if !ok {
		return nil
	}
	var out []string
	for _, m := range entry.T.Members {
		if m.Kind == "constant" {
			out = append(out, m.Name)
		}
	}
	return out
}

// NestItems gives an emitted item its R13 nested items, recursively: same module, place and package, the D symbol
// through the outer type (or hoisted beside a generic one).
func (p *Porter) NestItems(item *Item) {
	item.Nested = nil
	if item.Tree == nil {
		return
	}
	if p.Transitive {
		// transitive emission: the member types the manifests leave out that the batch needs
		needed := neededNested(p.U, item)
		for _, decl := range item.Class.Types {
			id := item.Type + "." + decl.Name
			why, ok := needed[id]
			if _, pinned := p.U.Types[id]; !ok || pinned {
				continue
			}
			synthesizeEntry(p.U, item, decl, id)
			if _, registered := p.U.Types[id]; !registered {
				continue
			}
			if p.U.Pulled == nil {
				p.U.Pulled = map[string]string{}
			}
			p.U.Pulled[id] = "named by " + why
		}
	}
	for _, decl := range item.Class.Types {
		if nestedPlan(p.U, item, decl) != "" {
			continue
		}
		id := item.Type + "." + decl.Name
		chain := append(append([]ChainLink{}, item.Chain...), ChainLink{id, decl})
		child := &Item{Type: id, Project: item.Project, Tag: item.Tag, Kind: decl.Kind, Class: decl,
			Scope: NewScope(p.U, item.Tree, chain), Tree: item.Tree, Chain: chain, Outer: item,
			Module: item.Module, Place: item.Place, Package: item.Package, JDK: item.JDK}
		if generic(item.Class) {
			child.Hoisted = true
			child.Symbol = item.Module + "." + lastPart(item.Symbol) + DName(decl.Name)
		} else {
			child.Symbol = item.Symbol + "." + DName(decl.Name)
		}
		child.Pulled = p.U.Pulled[id] != ""
		child.DefaultPlan = DefaultPlan(child)
		child.Scope.SelfRow = &Row{Status: "predicted", D: &child.Symbol, Predicted: true}
		item.Nested = append(item.Nested, child)
		p.NestItems(child)
	}
}

// Descendants are an item's nested items, depth first.
func (item *Item) Descendants() []*Item {
	var out []*Item
	for _, c := range item.Nested {
		out = append(out, c)
		out = append(out, c.Descendants()...)
	}
	return out
}

// DeriveTree derives an item's nested items first (each one checked by check, and refused when dropped names it),
// then the item itself with them embedded.
func DeriveTree(item *Item, u *Universe, facts map[string]Facts, filled map[string][]string, strip bool,
	dropped map[string]string, check func(*Derived, string) error) (*Derived, error) {
	item.nested, item.refused = map[string]*Derived{}, map[string]string{}
	var handNames map[string]bool
	if hand, ok := filled[HandKey(item.Type)]; ok {
		handNames = memberNamesOf(strings.Join(hand, "\n"))
	}
	for _, child := range item.Nested {
		if why, ok := dropped[child.Type]; ok {
			item.refused[child.Type] = refusedWhy(child, why)
			continue
		}
		if child.Pulled && handNames[DName(child.Class.Name)] {
			item.refused[child.Type] = "" // a port:hand block declares it: never pulled
			continue
		}
		var d *Derived
		var err error
		if child.Class.Kind == "enum" {
			d, err = deriveEnum(child, u)
		} else {
			d, err = DeriveTree(child, u, facts, filled, strip, dropped, check)
		}
		if err == nil && check != nil {
			err = check(d, child.Module)
		}
		if err != nil {
			if AsUnsupported(err) == nil {
				return nil, err
			}
			item.refused[child.Type] = refusedWhy(child, err.Error())
			continue
		}
		item.nested[child.Type] = d
	}
	d, err := Derive(item, u, facts[item.Type], filled, strip)
	for err == nil {
		// transitive emission: a pulled member type nothing the batch emits names is left out again
		unused := unusedPulled(item, d)
		if len(unused) == 0 {
			break
		}
		for _, id := range unused {
			u.Bodies.forgetDeclared(item.nested[id])
			delete(item.nested, id)
			item.refused[id] = ""
		}
		d, err = Derive(item, u, facts[item.Type], filled, strip)
	}
	return d, err
}

// refusedWhy is the pending reason of a nested type that isn't emitted: a pulled one (transitive emission) keeps the
// line the batch wrote before it was pulled.
func refusedWhy(child *Item, why string) string {
	if child.Pulled {
		return ""
	}
	return why
}

// deriveEnum is a constants-only enum (R15's first case): a D enum with Java's constants in order, `ported`.
func deriveEnum(item *Item, u *Universe) (*Derived, error) {
	if err := CheckAnnotations(item.Class.Annotations, "type"); err != nil {
		return nil, err
	}
	d := &Derived{Rows: map[string]RowStatus{}, Pending: map[string]string{}, Imports: newUsed()}
	d.setRow(item.Type, RowStatus{"ported", []string{}})
	var lines []string
	for _, c := range enumConstants(u, item.Type) {
		lines = append(lines, "    "+DName(c)+",")
		d.setRow(item.Type+"#"+c, RowStatus{"ported", []string{}})
	}
	name := DName(item.Class.Name)
	if item.Hoisted {
		name = lastPart(item.Symbol)
	}
	head := strings.Join(append(deprecation(item.Class.Annotations), "enum", name), " ")
	d.Text = joinLines(ddoc(item.Class.Javadoc, 0), []string{head + "\n{\n" + strings.Join(lines, "\n") + "\n}"})
	d.Name = name
	return d, nil
}

// embedNested is Derive's R13 step: the nested types of decl as lined members (static and inner ones in place, an
// alias for a hoisted one), the hoisted types' text, and a pending line for each nested type not emitted.
func embedNested(item *Item, decl *TypeDecl, d *Derived) (members []lined, hoisted []string) {
	children := map[string]*Item{}
	for _, c := range item.Nested {
		children[c.Type] = c
	}
	for _, nested := range decl.Types {
		id := item.Type + "." + nested.Name
		child, nd := children[id], item.nested[id]
		if child == nil || nd == nil {
			reason := "a nested " + nested.Kind + " (R13)"
			if why, ok := item.refused[id]; ok && why != "" {
				reason += ": " + why
			}
			d.setPending(id, reason)
			continue
		}
		if child.Hoisted {
			hoisted = append(hoisted, nd.Text)
			members = append(members, lined{nested.Line, "alias " + DName(nested.Name) + " = " +
				lastPart(child.Symbol) + ";"})
			continue
		}
		members = append(members, lined{nested.Line, nd.Text})
	}
	return members, hoisted
}

// mergeNested adds the emitted nested types' rows, pending members, bodies, imports and D symbols to their outer
// type's derivation, after its own text is written (their pending lines are already in their own bodies).
func mergeNested(item *Item, d *Derived, used *Used) {
	ids := make([]string, 0, len(item.nested))
	for id := range item.nested {
		ids = append(ids, id)
	}
	sort.Strings(ids)
	byID := map[string]*Item{}
	for _, c := range item.Nested {
		byID[c.Type] = c
	}
	for _, id := range ids {
		nd, child := item.nested[id], byID[id]
		for _, k := range nd.RowKeys {
			row := nd.Rows[k]
			if k == id && child.Hoisted {
				rules := Rules{"R13": true}
				for _, r := range row.Rules {
					rules[r] = true
				}
				row = status(rules)
			}
			d.setRow(k, row)
		}
		for _, k := range nd.pendingOrder {
			d.setPending(k, nd.Pending[k])
		}
		for k, h := range nd.Heads {
			d.setHead(k, h, nd.DeclRows[k])
		}
		d.Bodies = append(d.Bodies, nd.Bodies...)
		d.replays += nd.replays
		if nd.Imports != nil {
			for _, k := range nd.Imports.Keys {
				used.Set(k, nd.Imports.M[k])
			}
		}
		if d.Symbols == nil {
			d.Symbols = map[string]string{}
		}
		d.Symbols[id] = child.Symbol
		for k, v := range nd.Symbols {
			d.Symbols[k] = v
		}
	}
}

// SymbolOf is the D symbol of a type or member element a derivation declares: a nested type's (R13) through its
// own symbol, else the item's.
func (d *Derived) SymbolOf(itemSymbol, typeID, element string) string {
	owner, _, _ := strings.Cut(element, "#")
	symbol := itemSymbol
	if s, ok := d.Symbols[owner]; ok && owner != typeID {
		symbol = s
	}
	if !strings.Contains(element, "#") {
		return symbol
	}
	return MemberSymbol(symbol, element)
}

// NestedTypes are the ids of the nested types a derivation emits (R13), sorted.
func (d *Derived) NestedTypes() []string {
	out := make([]string, 0, len(d.Symbols))
	for id := range d.Symbols {
		out = append(out, id)
	}
	sort.Strings(out)
	return out
}

var nestedDropRe = regexp.MustCompile(`(?m)^\s*// port:pending (\S+): (a nested \w+ \(R13\): does not compile .*)$`)

// CommittedNestedDrops are the nested types committed regions leave pending because the compile check pointed into
// them: the gate's regeneration refuses them the same way.
func CommittedNestedDrops(text string) map[string]string {
	out := map[string]string{}
	for _, m := range nestedDropRe.FindAllStringSubmatch(text, -1) {
		_, why, _ := strings.Cut(m[2], "(R13): ")
		out[m[1]] = why
	}
	return out
}

// nestedSpan is the lines [start, end] of a nested type's declaration in a module.
type nestedSpan struct {
	start, end int
	typeID     string
}

// nestedSpans finds, inside the lines (from, to] of a region, the declarations of the nested types a derivation
// emits, by their D names, so a compile error inside one drops that nested type instead of its outer type.
func nestedSpans(text string, from, to int, d *Derived) []nestedSpan {
	if d == nil || len(d.Symbols) == 0 {
		return nil
	}
	lines := py.SplitLines(text, true)
	if to > len(lines) {
		to = len(lines)
	}
	region := strings.Join(lines[from:to], "")
	tokens := Scan(region)
	lineOf := func(off int) int { return from + strings.Count(region[:off], "\n") + 1 }
	var out []nestedSpan
	for _, id := range d.NestedTypes() {
		name := lastPart(d.Symbols[id])
		for i := 0; i+1 < len(tokens); i++ {
			if t := tokens[i].Text; (t != "class" && t != "interface" && t != "enum") || tokens[i+1].Text != name {
				continue
			}
			open := -1
			for j := i + 2; j < len(tokens); j++ {
				if tokens[j].Text == "{" {
					open = j
					break
				}
				if tokens[j].Text == ";" {
					break
				}
			}
			if open < 0 {
				continue
			}
			closing, err := Matching(tokens, open)
			if err != nil {
				continue
			}
			out = append(out, nestedSpan{lineOf(tokens[i].Off), lineOf(tokens[closing].Off), id})
			break
		}
	}
	return out
}

// innermostNested is the nested type whose span holds line n most tightly, or "".
func innermostNested(spans []nestedSpan, n int) string {
	best, size := "", -1
	for _, s := range spans {
		if s.start <= n && n <= s.end && (size < 0 || s.end-s.start < size) {
			best, size = s.typeID, s.end-s.start
		}
	}
	return best
}

// DerivedOf is the derivation that declares a type: its own, or its outer type's for a nested type emitted inside or
// beside it (R13); nil when none does.
func (r *EmitResult) DerivedOf(typeID string) *Derived {
	for t := typeID; ; t = headPart(t) {
		if d, ok := r.Derived[t]; ok {
			if t == typeID {
				return d
			}
			if _, nested := d.Symbols[typeID]; nested {
				return d
			}
			return nil
		}
		if !strings.Contains(t, ".") {
			return nil
		}
	}
}

// replayClass is how a module-level replay spells the type it calls: its name, a nested type's path through its
// outer types (`ProcessBuilder.Redirect`, R13), or a hoisted one's own name. The runner only reaches module-level
// unittests, so a nested type's replays follow its outermost type.
func replayClass(item *Item) string {
	if item.Outer != nil && item.Module != "" && strings.HasPrefix(item.Symbol, item.Module+".") {
		return strings.TrimPrefix(item.Symbol, item.Module+".")
	}
	return DName(item.Class.Name)
}

// symbolModule is the module of a D symbol: the dotted parts before its first capitalized one, so a nested type's
// symbol (`flint.java.util.locale.Locale.Category`, R13) names `flint.java.util.locale`; else its head part.
func symbolModule(symbol string) string {
	plain := plainSymbol(symbol)
	parts := strings.Split(plain, ".")
	for i, part := range parts {
		if i > 0 && part != "" && part[0] >= 'A' && part[0] <= 'Z' {
			return strings.Join(parts[:i], ".")
		}
	}
	return headPart(symbol)
}
