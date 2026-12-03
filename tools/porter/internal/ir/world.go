// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"flint/tools/porter/internal/classify"
)

// The world pass (B1, compiler-ir.md 1.1): element IDs and mapping statuses from the repository's API data.
//
// It reads, from the api/ directory (State.API):
//   - upstreams.json, the pins: each project's mapping repository;
//   - upstream/*.json, the manifests (in file-name order; the first manifest listing a type ID wins);
//   - <repo>/mapping.json of every repository a corpus unit's project, or a manifest type the world names, maps to.
//
// It gives every corpus declaration outside a body its element ID (the mapping.json and manifest key), and every
// world symbol an element ID and an I3 status. An element ID is never re-spelled when a manifest lists the member: the
// manifest member with the same owner, name and erased descriptor gives it. A member the manifest doesn't list
// (private, package-private, mandated, or in a type no manifest lists) is spelled by the porter's rule (accessors.go
// Signature): erased source names, type variables by name, `[]` and `...` kept. Each file read is an input of the
// corpus, with its digest.

// WorldName is the world pass's name.
const WorldName = "world"

// WorldPass is B1's world pass.
var WorldPass = &Pass{Name: WorldName, Version: 1, Stage: StageJ, Needs: []string{"fir"}, Gives: []string{"world"},
	After: []string{LoadName}, Run: func(s *State) error {
		if s.API == "" {
			return fmt.Errorf("no api directory (--api)")
		}
		rep, err := BuildWorld(s.Corpus, s.API, s.JTree)
		if err != nil {
			return err
		}
		s.Elements = rep
		return nil
	}}

// The I3 statuses of a world symbol.
const (
	StatusMapped   = "mapped"   // a ported or adapted row classifies its element
	StatusExcluded = "excluded" // an excluded row does
	StatusUnmapped = "unmapped" // no row does, or it has no element ID
)

// ---- the API data ----

type manifestMember struct {
	Kind           string   `json:"kind"`
	Name           string   `json:"name"`
	Signature      string   `json:"signature"`
	Visibility     string   `json:"visibility"`
	TypeParameters []string `json:"typeParameters"`
}

type manifestType struct {
	ID             string           `json:"id"`
	Kind           string           `json:"kind"`
	TypeParameters []string         `json:"typeParameters"`
	Members        []manifestMember `json:"members"`
	project        string
}

type mappingRow struct {
	Status   string  `json:"status"`
	D        *string `json:"d"`
	Category *string `json:"category"`
}

type apiData struct {
	types  map[string]*manifestType // by type ID; the first manifest (by file name) wins
	repo   map[string]string        // project-version -> mapping repository
	byRepo map[string]*classify.Classifier[*mappingRow]
	repos  []string // the repositories loaded, sorted
	inputs []Input
	dir    string // the api directory
}

func (a *apiData) read(api, rel string, into any) error {
	data, err := os.ReadFile(filepath.Join(api, filepath.FromSlash(rel)))
	if err != nil {
		return err
	}
	sum := sha256.Sum256(data)
	a.inputs = append(a.inputs, Input{Path: "api/" + rel, SHA256: hex.EncodeToString(sum[:])})
	if err := json.Unmarshal(data, into); err != nil {
		return fmt.Errorf("api/%s: %w", rel, err)
	}
	return nil
}

func loadAPI(api string) (*apiData, error) {
	a := &apiData{types: map[string]*manifestType{}, repo: map[string]string{},
		byRepo: map[string]*classify.Classifier[*mappingRow]{}, dir: api}
	var pins struct {
		Upstreams []struct {
			Project string  `json:"project"`
			Version string  `json:"version"`
			Repo    *string `json:"repo"`
		} `json:"upstreams"`
	}
	if err := a.read(api, "upstreams.json", &pins); err != nil {
		return nil, err
	}
	for _, p := range pins.Upstreams {
		if p.Repo != nil {
			a.repo[p.Project+"-"+p.Version] = *p.Repo
		}
	}
	names, err := filepath.Glob(filepath.Join(api, "upstream", "*.json"))
	if err != nil {
		return nil, err
	}
	sort.Strings(names)
	for _, name := range names {
		var m struct {
			Project string          `json:"project"`
			Version string          `json:"version"`
			Types   []*manifestType `json:"types"`
		}
		if err := a.read(api, "upstream/"+filepath.Base(name), &m); err != nil {
			return nil, err
		}
		for _, t := range m.Types {
			if _, ok := a.types[t.ID]; !ok {
				t.project = m.Project + "-" + m.Version
				a.types[t.ID] = t
			}
		}
	}
	return a, nil
}

// loadRepo reads one repository's mapping.json, keeping its key order (the classifier's last tie-break).
func (a *apiData) loadRepo(api, repo string) error {
	if _, ok := a.byRepo[repo]; ok || repo == "" {
		return nil
	}
	var top struct {
		Elements json.RawMessage `json:"elements"`
	}
	rel := repo + "/mapping.json"
	if err := a.read(api, rel, &top); err != nil {
		if os.IsNotExist(err) {
			a.byRepo[repo] = nil
			return nil
		}
		return err
	}
	dec := json.NewDecoder(strings.NewReader(string(top.Elements)))
	if _, err := dec.Token(); err != nil {
		return fmt.Errorf("api/%s: %w", rel, err)
	}
	var order []string
	rows := map[string]*mappingRow{}
	for dec.More() {
		tok, err := dec.Token()
		if err != nil {
			return fmt.Errorf("api/%s: %w", rel, err)
		}
		key := tok.(string)
		var row mappingRow
		if err := dec.Decode(&row); err != nil {
			return fmt.Errorf("api/%s: %s: %w", rel, key, err)
		}
		if _, seen := rows[key]; !seen {
			order = append(order, key)
		}
		rows[key] = &row
	}
	a.byRepo[repo] = classify.New(order, rows)
	a.repos = append(a.repos, repo)
	sort.Strings(a.repos)
	return nil
}

// classify finds the row of an element in the repositories, in order: the first that classifies it wins.
func (a *apiData) classify(element string, repos []string) (key string, row *mappingRow) {
	for _, r := range repos {
		if c := a.byRepo[r]; c != nil {
			if k, row, ok := c.Classify(element); ok {
				return k, row
			}
		}
	}
	return "", nil
}

// ---- descriptors and spellings ----

// descParam is one erased parameter: array dimensions and a primitive name or a binary class name (dots).
type descParam struct {
	dims int
	base string
}

var descPrims = map[byte]string{'Z': "boolean", 'B': "byte", 'S': "short", 'C': "char", 'I': "int", 'J': "long",
	'F': "float", 'D': "double", 'V': "void"}

// parseDesc splits a method descriptor's parameters.
func parseDesc(desc string) ([]descParam, error) {
	if !strings.HasPrefix(desc, "(") {
		return nil, fmt.Errorf("descriptor %q", desc)
	}
	var out []descParam
	i := 1
	for i < len(desc) && desc[i] != ')' {
		p := descParam{}
		for i < len(desc) && desc[i] == '[' {
			p.dims++
			i++
		}
		if i >= len(desc) {
			return nil, fmt.Errorf("descriptor %q", desc)
		}
		if desc[i] == 'L' {
			j := strings.IndexByte(desc[i:], ';')
			if j < 0 {
				return nil, fmt.Errorf("descriptor %q", desc)
			}
			p.base = strings.ReplaceAll(desc[i+1:i+j], "/", ".")
			i += j + 1
		} else if prim, ok := descPrims[desc[i]]; ok {
			p.base = prim
			i++
		} else {
			return nil, fmt.Errorf("descriptor %q", desc)
		}
		out = append(out, p)
	}
	return out, nil
}

// splitMethodSym splits an M: symbol into its owner's binary name, its name and its descriptor.
func splitMethodSym(sym string) (owner, name, desc string) {
	s := strings.TrimPrefix(sym, "M:")
	paren := strings.IndexByte(s, '(')
	if paren < 0 {
		return "", "", ""
	}
	dot := strings.LastIndexByte(s[:paren], '.')
	return s[:dot], s[dot+1 : paren], s[paren:]
}

// splitFieldSym splits an F: symbol into its owner's binary name and its name.
func splitFieldSym(sym string) (owner, name string) {
	s := strings.TrimPrefix(sym, "F:")
	if colon := strings.IndexByte(s, ':'); colon >= 0 {
		s = s[:colon]
	}
	dot := strings.LastIndexByte(s, '.')
	return s[:dot], s[dot+1:]
}

// sourceName is a class's name as source spells it without its package: java.util.Map$Entry -> Map.Entry.
func sourceName(binary string) string {
	if i := strings.LastIndexByte(binary, '.'); i >= 0 {
		binary = binary[i+1:]
	}
	return strings.ReplaceAll(binary, "$", ".")
}

// spellSig is one parameter type by the spelling rule: a generic signature erased of its type arguments, a type
// variable by its name, a class by its source name without the package, and `[]` per dimension.
func spellSig(sig string) string {
	dims := 0
	for strings.HasPrefix(sig, "[") {
		dims++
		sig = sig[1:]
	}
	var base string
	switch {
	case strings.HasPrefix(sig, "T") && strings.HasSuffix(sig, ";"):
		base = sig[1 : len(sig)-1]
	case strings.HasPrefix(sig, "L"):
		erased := Erase(sig, nil) // Ljava/util/Map$Entry;
		base = sourceName(strings.ReplaceAll(erased[1:len(erased)-1], "/", "."))
	default:
		base = descPrims[sig[0]]
	}
	return base + strings.Repeat("[]", dims)
}

// spelledParam is one manifest signature parameter: its source spelling without dimensions, and its dimensions
// (varargs counting one).
type spelledParam struct {
	dims int
	base string
}

// parseSignature splits a manifest member's signature: name(A,B[],C...) or a bare name (fields, annotation
// elements).
func parseSignature(sig string) (name string, params []spelledParam, call bool) {
	open := strings.IndexByte(sig, '(')
	if open < 0 {
		return sig, nil, false
	}
	name = sig[:open]
	inner := strings.TrimSuffix(sig[open+1:], ")")
	if inner == "" {
		return name, nil, true
	}
	for _, p := range strings.Split(inner, ",") {
		sp := spelledParam{}
		p = strings.TrimSpace(p)
		for {
			switch {
			case strings.HasSuffix(p, "..."):
				sp.dims++
				p = p[:len(p)-3]
				continue
			case strings.HasSuffix(p, "[]"):
				sp.dims++
				p = p[:len(p)-2]
				continue
			}
			break
		}
		sp.base = p
		params = append(params, sp)
	}
	return name, params, true
}

// typeVars maps the type variables in scope of a manifest member to their erased bounds' source spellings (Object
// when unbounded): the member's own, then its type's, then each enclosing type's.
func (a *apiData) typeVars(t *manifestType, m *manifestMember) map[string]string {
	out := map[string]string{}
	add := func(tps []string) {
		for _, tp := range tps {
			name, bound, _ := strings.Cut(strings.TrimSpace(tp), " extends ")
			name = strings.TrimSpace(name)
			if _, seen := out[name]; seen {
				continue
			}
			bound = strings.TrimSpace(bound)
			if bound == "" {
				bound = "Object"
			}
			out[name] = eraseSpelling(firstBound(bound))
		}
	}
	if m != nil {
		add(m.TypeParameters)
	}
	for id := t.ID; id != ""; {
		if o := a.types[id]; o != nil {
			add(o.TypeParameters)
		}
		dot := strings.LastIndexByte(id, '.')
		if dot < 0 {
			break
		}
		id = id[:dot]
	}
	return out
}

// firstBound is the first of an intersection's bounds, at depth 0.
func firstBound(text string) string {
	depth := 0
	for i, c := range text {
		switch c {
		case '<':
			depth++
		case '>':
			depth--
		case '&':
			if depth == 0 {
				return strings.TrimSpace(text[:i])
			}
		}
	}
	return text
}

// eraseSpelling drops a source type's type arguments and annotations: Comparable<? super T> -> Comparable.
func eraseSpelling(text string) string {
	var b strings.Builder
	depth := 0
	for _, c := range text {
		switch {
		case c == '<':
			depth++
		case c == '>':
			depth--
		case depth == 0:
			b.WriteRune(c)
		}
	}
	fields := strings.Fields(b.String())
	if len(fields) == 0 {
		return ""
	}
	return fields[len(fields)-1]
}

// matches reports whether a manifest parameter's spelling names an erased descriptor parameter: the same
// dimensions, and the same primitive, or a class whose canonical name is the spelling or ends in "." + it. A type
// variable is compared through its erased bound (it adds the bound's dimensions: none).
func matches(sp spelledParam, dp descParam, vars map[string]string, canonical func(string) string) bool {
	base := sp.base
	for i := 0; i < 8; i++ {
		b, ok := vars[base]
		if !ok || b == base {
			break
		}
		base = b
	}
	if sp.dims != dp.dims {
		return false
	}
	if _, prim := primSig[dp.base]; prim {
		return base == dp.base
	}
	c := canonical(dp.base)
	return c == base || strings.HasSuffix(c, "."+base)
}

// ---- the report ----

// ElementReport is what the world pass found (flint.fir-elements/1): how the corpus's declarations got their element
// IDs, and the world's statuses.
type ElementReport struct {
	Schema string `json:"schema"`
	// ManifestTypes and ManifestMembers count the manifest types the corpus declares and their members; Matched
	// members got their element ID from a declaration. Unmatched and Ambiguous list the rest (B1's done criterion:
	// both empty).
	ManifestTypes   int      `json:"manifestTypes"`
	ManifestMembers int      `json:"manifestMembers"`
	Matched         int      `json:"matched"`
	Unmatched       []string `json:"unmatched"`
	Ambiguous       []string `json:"ambiguous"`
	// Spelled lists the declarations no manifest member names, by why: mandated (javac declared them), private,
	// package (package-private), unlisted-type (in a type no manifest lists), and listed (public or protected in a
	// listed type, yet not in the manifest).
	Spelled map[string][]string `json:"spelled"`
	// Respelled lists the matched members whose spelling-rule ID differs from the manifest's (manifest ID, then the
	// rule's after " <- "): the rule is only used where no manifest member exists, so these are informational.
	Respelled []string `json:"respelled"`
	// Local counts the declarations of local and anonymous classes, which have no element ID.
	Local int `json:"local"`
	// World counts the world symbols by kind and status, and those whose element a manifest gives.
	World         map[string]map[string]int `json:"world"`
	WorldManifest int                       `json:"worldManifest"`
}

// ---- the pass ----

type worldBuilder struct {
	api    *apiData
	corpus *Corpus
	canon  map[string]string // binary -> canonical, from the corpus and jtree's member-type lists
	repos  []string          // the repositories searched for an element without a manifest type, in order
	rep    *ElementReport
	errs   []string
}

func (w *worldBuilder) canonical(binary string) string {
	if c, ok := w.canon[binary]; ok {
		return c
	}
	return strings.ReplaceAll(binary, "$", ".")
}

// BuildWorld gives the corpus's declarations and world symbols their element IDs and statuses, and records the API
// files read as corpus inputs.
func BuildWorld(c *Corpus, api string, jt []JTreeInput) (*ElementReport, error) {
	a, err := loadAPI(api)
	if err != nil {
		return nil, err
	}
	w := &worldBuilder{api: a, corpus: c, canon: map[string]string{},
		rep: &ElementReport{Schema: "flint.fir-elements/1", Spelled: map[string][]string{},
			World: map[string]map[string]int{}, Unmatched: []string{}, Ambiguous: []string{}, Respelled: []string{}}}
	for _, in := range jt {
		for canonical, binary := range in.Unit.Binaries {
			w.canon[strings.ReplaceAll(binary, "/", ".")] = canonical
		}
	}
	repoSet := map[string]bool{}
	for _, u := range c.Units {
		for _, d := range u.Decls {
			Walk(d, "", func(_ string, n *Node) bool {
				if n.K == "Type" && n.Nesting != "local" && n.Nesting != "anonymous" {
					w.canon[strings.TrimPrefix(n.Sym, "T:")] = n.Name
				}
				return true
			})
		}
		project, _, _ := strings.Cut(u.Source, "/")
		if r := a.repo[project]; r != "" {
			repoSet[r] = true
		}
	}
	for r := range repoSet {
		w.repos = append(w.repos, r)
	}
	sort.Strings(w.repos)
	for _, r := range w.repos {
		if err := a.loadRepo(api, r); err != nil {
			return nil, err
		}
	}
	for _, u := range c.Units {
		for _, d := range u.Decls {
			if d.K == "Type" {
				w.typeDecl(d)
			}
		}
	}
	if err := w.symbols(); err != nil {
		return nil, err
	}
	if len(w.errs) > 0 {
		more := ""
		if len(w.errs) > 20 {
			more = fmt.Sprintf("; and %d more", len(w.errs)-20)
			w.errs = w.errs[:20]
		}
		return nil, fmt.Errorf("world: %s%s", strings.Join(w.errs, "; "), more)
	}
	sort.Slice(a.inputs, func(i, j int) bool { return a.inputs[i].Path < a.inputs[j].Path })
	c.Header.Inputs = append(c.Header.Inputs, a.inputs...)
	sort.Strings(w.rep.Unmatched)
	sort.Strings(w.rep.Ambiguous)
	sort.Strings(w.rep.Respelled)
	for k := range w.rep.Spelled {
		sort.Strings(w.rep.Spelled[k])
	}
	return w.rep, nil
}

func visibility(mods []string) string {
	for _, m := range mods {
		switch m {
		case "public", "protected", "private":
			return m
		}
	}
	return "package"
}

// typeDecl gives a member, top-level or nested Type and its members their element IDs.
func (w *worldBuilder) typeDecl(t *Node) {
	if t.Nesting == "local" || t.Nesting == "anonymous" {
		w.local(t)
		return
	}
	t.Element = t.Name
	mt := w.api.types[t.Name]
	if mt != nil {
		w.rep.ManifestTypes++
	}
	annotation := t.JavaKind == "annotation"
	var decls []*Node
	for _, m := range t.Members {
		switch m.K {
		case "Type":
			w.typeDecl(m)
		case "Method", "Field", "EnumConstant":
			decls = append(decls, m)
		}
		// bodies: local and anonymous classes
		if m.K != "Type" {
			Walk(m, "", func(_ string, n *Node) bool {
				if n != m && n.K == "Type" {
					w.local(n)
					return false
				}
				return true
			})
		}
	}
	if mt != nil {
		for i := range mt.Members {
			mm := &mt.Members[i]
			w.rep.ManifestMembers++
			id := t.Name + "#" + mm.Signature
			var found []*Node
			for _, d := range decls {
				if w.memberMatches(mt, mm, d) {
					found = append(found, d)
				}
			}
			switch {
			case len(found) == 0:
				w.rep.Unmatched = append(w.rep.Unmatched, id)
			case len(found) > 1:
				w.rep.Ambiguous = append(w.rep.Ambiguous, id)
			case found[0].Element != "":
				w.rep.Ambiguous = append(w.rep.Ambiguous, id+" (also "+found[0].Element+")")
			default:
				found[0].Element = id
				w.rep.Matched++
				if spelled := t.Name + "#" + spellMember(found[0], annotation); spelled != id {
					w.rep.Respelled = append(w.rep.Respelled, id+" <- "+spelled)
				}
			}
		}
	}
	seen := map[string]bool{}
	for _, d := range decls {
		if d.Element == "" {
			d.Element = t.Name + "#" + spellMember(d, annotation)
			why := visibility(d.Mods)
			switch {
			case d.Origin == "mandated" || d.Origin == "synthetic":
				why = d.Origin
			case mt == nil:
				why = "unlisted-type"
			case why == "public" || why == "protected":
				why = "listed"
			}
			w.rep.Spelled[why] = append(w.rep.Spelled[why], d.Element)
		}
		if seen[d.Element] {
			w.errs = append(w.errs, fmt.Sprintf("%s: element %s is given twice", t.Name, d.Element))
		}
		seen[d.Element] = true
	}
}

// local counts a local or anonymous class's declarations, which have no element ID.
func (w *worldBuilder) local(t *Node) {
	Walk(t, "", func(_ string, n *Node) bool {
		switch n.K {
		case "Type", "Method", "Field", "EnumConstant":
			w.rep.Local++
		}
		return true
	})
}

// spellMember is a declaration's element ID after the '#', by the spelling rule.
func spellMember(d *Node, annotation bool) string {
	if d.K != "Method" {
		return d.Name
	}
	if annotation && len(d.Params) == 0 {
		return d.Name // an annotation element, as the manifests spell one
	}
	parts := make([]string, len(d.Params))
	for i, p := range d.Params {
		parts[i] = spellSig(p.Type)
		if p.Varargs && strings.HasSuffix(parts[i], "[]") {
			parts[i] = strings.TrimSuffix(parts[i], "[]") + "..."
		}
	}
	return d.Name + "(" + strings.Join(parts, ",") + ")"
}

// memberMatches reports whether a manifest member names a corpus declaration.
func (w *worldBuilder) memberMatches(t *manifestType, m *manifestMember, d *Node) bool {
	switch m.Kind {
	case "field", "constant":
		return (d.K == "Field" || d.K == "EnumConstant") && d.Name == m.Name
	}
	if d.K != "Method" {
		return false
	}
	_, name, desc := splitMethodSym(d.Sym)
	return w.descMatches(t, m, name, desc)
}

// descMatches reports whether a manifest method, constructor or annotation element names a method by its name and
// erased descriptor.
func (w *worldBuilder) descMatches(t *manifestType, m *manifestMember, name, desc string) bool {
	mname, params, _ := parseSignature(m.Signature)
	if mname != name {
		return false
	}
	dps, err := parseDesc(desc)
	if err != nil || len(dps) != len(params) {
		return false
	}
	vars := w.api.typeVars(t, m)
	for i := range params {
		if !matches(params[i], dps[i], vars, w.canonical) {
			return false
		}
	}
	return true
}

// symbols gives each world symbol its element ID and status.
func (w *worldBuilder) symbols() error {
	for _, s := range w.corpus.World.Symbols {
		var owner, element string
		var mt *manifestType
		switch s.Kind {
		case "type":
			owner = w.canonical(strings.TrimPrefix(s.Sym, "T:"))
			element = owner
			if w.api.types[owner] != nil {
				w.rep.WorldManifest++
			}
		case "field":
			bin, name := splitFieldSym(s.Sym)
			owner = w.canonical(bin)
			element = owner + "#" + name
			if mt = w.api.types[owner]; mt != nil {
				for _, m := range mt.Members {
					if (m.Kind == "field" || m.Kind == "constant") && m.Name == name {
						w.rep.WorldManifest++
						break
					}
				}
			}
		case "method":
			bin, name, desc := splitMethodSym(s.Sym)
			owner = w.canonical(bin)
			mt = w.api.types[owner]
			if mt != nil {
				var found []string
				for i := range mt.Members {
					m := &mt.Members[i]
					if m.Kind != "field" && m.Kind != "constant" && w.descMatches(mt, m, name, desc) {
						found = append(found, owner+"#"+m.Signature)
					}
				}
				if len(found) > 1 {
					return fmt.Errorf("world: %s names %d manifest members: %s", s.Sym, len(found),
						strings.Join(found, ", "))
				}
				if len(found) == 1 {
					element = found[0]
					w.rep.WorldManifest++
				}
			}
			if element == "" {
				element = owner + "#" + spellDesc(name, desc, w.canonical)
			}
		default:
			return fmt.Errorf("world: %s has kind %q", s.Sym, s.Kind)
		}
		s.Element = element
		repos := w.repos
		if t := w.api.types[owner]; t != nil {
			if r := w.api.repo[t.project]; r != "" {
				if err := w.api.loadRepo(w.apiDir(), r); err != nil {
					return err
				}
				repos = append([]string{r}, repos...)
			}
		}
		key, row := w.api.classify(element, repos)
		s.Status, s.Row, s.D, s.Category = StatusUnmapped, "", "", ""
		if row != nil {
			switch row.Status {
			case "ported", "adapted":
				s.Status = StatusMapped
				if row.D != nil {
					s.D = *row.D
				}
			case "excluded":
				s.Status = StatusExcluded
				if row.Category != nil {
					s.Category = *row.Category
				}
			}
			if s.Status != StatusUnmapped && key != element {
				s.Row = key
			}
		}
		if w.rep.World[s.Kind] == nil {
			w.rep.World[s.Kind] = map[string]int{}
		}
		w.rep.World[s.Kind][s.Status]++
	}
	return nil
}

func (w *worldBuilder) apiDir() string { return w.api.dir }

// spellDesc is an external method's element ID after the '#' when no manifest lists it: its descriptor's classes by
// their source names (type variables are already erased).
func spellDesc(name, desc string, canonical func(string) string) string {
	dps, err := parseDesc(desc)
	if err != nil {
		return name + desc
	}
	parts := make([]string, len(dps))
	for i, p := range dps {
		base := p.base
		if _, prim := primSig[base]; !prim {
			c := canonical(base)
			pkg := base[:max(strings.LastIndexByte(base, '.'), 0)]
			base = strings.TrimPrefix(strings.TrimPrefix(c, pkg), ".")
		}
		parts[i] = base + strings.Repeat("[]", p.dims)
	}
	return name + "(" + strings.Join(parts, ",") + ")"
}

// SymElements are the element IDs of every symbol a corpus names, by symbol: the world's external methods and
// fields, and the corpus's own declarations (B5: the calls pass's facts are keyed by element).
func SymElements(c *Corpus) map[string]string {
	out := map[string]string{}
	for _, s := range c.World.Symbols {
		if s.Element != "" {
			out[s.Sym] = s.Element
		}
	}
	var typeDecl func(t *Node)
	typeDecl = func(t *Node) {
		for _, m := range t.Members {
			switch m.K {
			case "Type":
				typeDecl(m)
			case "Method", "Field":
				if m.Element != "" && m.Sym != "" {
					out[m.Sym] = m.Element
				}
			}
		}
	}
	for _, u := range c.Units {
		for _, d := range u.Decls {
			if d.K == "Type" {
				typeDecl(d)
			}
		}
	}
	return out
}

// SpellMethodSym is a method symbol's element ID by the spelling rule, for a symbol no manifest or corpus names.
func SpellMethodSym(sym string) string {
	bin, name, desc := splitMethodSym(sym)
	canon := func(b string) string { return strings.ReplaceAll(b, "$", ".") }
	return canon(bin) + "#" + spellDesc(name, desc, canon)
}
