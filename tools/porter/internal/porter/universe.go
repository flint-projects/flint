// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"runtime/debug"
	"sort"
	"strings"
	"sync"
	"unicode/utf8"

	"flint/tools/porter/internal/py"
)

// Problem kinds: accessors.Unsupported and its subclasses.
const (
	KindUnsupported = iota
	KindStripPending
	KindExcluded
)

// Unsupported is accessors.Unsupported: a declaration the rules can't port, with the reason.
type Unsupported struct {
	Msg  string
	Kind int
}

func (u *Unsupported) Error() string { return u.Msg }

// Unsupportedf is a plain Unsupported.
func Unsupportedf(format string, args ...any) error {
	return &Unsupported{Msg: fmt.Sprintf(format, args...)}
}

// AsUnsupported is the Unsupported an error is, or nil.
func AsUnsupported(err error) *Unsupported {
	if u, ok := err.(*Unsupported); ok {
		return u
	}
	return nil
}

// Pin is one entry of api/upstreams.json.
type Pin struct {
	Project        string  `json:"project"`
	Version        string  `json:"version"`
	Repo           *string `json:"repo"`
	Matrix         *string `json:"matrix"`
	SignaturesOnly any     `json:"signatures_only"`
}

// MatrixName is pin.get('matrix', project).
func (p *Pin) MatrixName(project string) string {
	if p.Matrix != nil {
		return *p.Matrix
	}
	return project
}

// Row is one element entry of a mapping.json.
type Row struct {
	Status    string   `json:"status"`
	D         *string  `json:"d"`
	Category  *string  `json:"category"`
	Generated any      `json:"generated"`
	Rules     []string `json:"rules"`
	// Predicted marks an R1 row the batch will create (Universe.Predicted).
	Predicted bool `json:"-"`
}

// DName is row.get('d', ”).
func (r *Row) DName() string { return str(r.D) }

// Member is one member of a manifest type.
type Member struct {
	Kind       string   `json:"kind"`
	Name       string   `json:"name"`
	Signature  *string  `json:"signature"`
	Visibility *string  `json:"visibility"`
	Modifiers  []string `json:"modifiers"`
	// Type, Parameters ("Type name" each) and TypeParameters type the member for the body translator.
	Type           *string  `json:"type"`
	Parameters     []string `json:"parameters"`
	TypeParameters []string `json:"typeParameters"`
}

// ManifestType is one type of an api/upstream manifest.
type ManifestType struct {
	ID             string   `json:"id"`
	Package        *string  `json:"package"`
	Module         *string  `json:"module"`
	File           *string  `json:"file"`
	Kind           string   `json:"kind"`
	Visibility     *string  `json:"visibility"`
	Members        []Member `json:"members"`
	Extends        []string `json:"extends"`
	TypeParameters []string `json:"typeParameters"`
}

// PackageOr is t.get('package', fallback).
func (t *ManifestType) PackageOr(fallback string) string {
	if t.Package != nil {
		return *t.Package
	}
	return fallback
}

// Manifest is one api/upstream/*.json.
type Manifest struct {
	Project string          `json:"project"`
	Version string          `json:"version"`
	Types   []*ManifestType `json:"types"`
}

// TypeEntry is Universe.types' value: (project, tag, manifest type).
type TypeEntry struct {
	Project, Tag string
	T            *ManifestType
}

// Plan is one api/port-plan entry.
type Plan struct {
	Kind      *string              `json:"kind"`
	Storage   *string              `json:"storage"`
	Accessors *map[string][]string `json:"accessors"`
	Methods   map[string][]string  `json:"methods"`
	// OracleSamples are static factory calls with literal arguments (`getInstance("USD")`) the body oracle samples a
	// D value type with, beside its own constants: a value type has no null (fix P4).
	OracleSamples []string `json:"oracleSamples"`
	// Interfaces replace the Java interfaces a type implements (or an interface extends) in its D base list, as Java
	// types (`Comparator<String>`), where the hand-designed D port chose other ones: none for Clock, which doesn't
	// implement the unported InstantSource (P4). Absent is Java's list.
	Interfaces *[]string `json:"interfaces"`
	// State "hand" says the D port's private state is hand-designed (an engine's), so a private instance field the
	// porter can't declare is pending instead of refusing the type (P4).
	State string `json:"state"`
	// Nested "pending" keeps the type's nested types pending instead of emitting them under R13 (P4): for a type
	// whose emitted nested types would raise its leaf's cap beyond what the porter may raise on its own.
	Nested string `json:"nested"`
	// The optimizer options of plan v2 (docs/spring/phase2/compiler-ir.md section 3). No pass reads them yet:
	// Extensible is O1's closed or open class (absent: derived), Value lets O2 make a final identity-free class a
	// struct, Optimize opts the type out of a pass ({"O3": false}), and Overlay gives the reasons of its port:hand
	// members (B11).
	Extensible *bool             `json:"extensible"`
	Value      bool              `json:"value"`
	Optimize   map[string]bool   `json:"optimize"`
	Overlay    map[string]string `json:"overlay"`
}

// PlanDefaults is a v2 plan file's "defaults": what a type of the upstream gets where its own entry says nothing.
type PlanDefaults struct {
	// Accessors are the attributes of the R6 accessors generated for a type whose entry has no "accessors" and whose
	// plan kind is not a value kind (jdk-port.md rule 6: every JDK hand port's trivial getter is const pure nothrow
	// @nogc).
	Accessors map[string][]string `json:"accessors"`
	Reason    string              `json:"reason"`
}

// KindText is str(plan.get('kind')): "None" when absent.
func (p *Plan) KindText() string {
	if p == nil || p.Kind == nil {
		return "None"
	}
	return *p.Kind
}

func (p *Plan) kind() string {
	if p == nil || p.Kind == nil {
		return ""
	}
	return *p.Kind
}

func (p *Plan) erased() bool { return p == nil || p.Storage == nil || *p.Storage == "erased" }

type pinKey struct{ project, tag string }

// Universe is accessors.Universe: every pinned manifest's types, every exact mapped type row and every port plan.
type Universe struct {
	Root, Cache string
	Pins        map[pinKey]*Pin
	Repos       []string // mapping repos in the order Python's glob lists them
	Classifiers map[string]*Classifier
	Manifests   []*Manifest // sorted by file name
	Types       map[string]*TypeEntry
	BySimple    map[string][]string
	Plans       map[string]*Plan
	Rows        map[string]*Row
	RowOrder    []string
	// Predict, Batch and Project are the attributes skeletons.py sets on its universe.
	Predict bool
	Batch   map[string]bool // nil is None
	Project string
	// Sources overrides Source (tests).
	Sources map[string]string
	// Bodies translates method bodies in Derive when set (porter-plan M5).
	Bodies *BodyTranslator
	// Bindings are api/port-plan/engine-bindings.json's rows, by internal Java method id (bindings.go).
	Bindings map[string]*Binding
	// Defaults are each upstream plan's "defaults" (plan v2), by plan file stem (<project>-<version>).
	Defaults map[string]*PlanDefaults
	// Jtree, when set, holds the typed javac trees the body translator is cross-checked against (jtree.go).
	Jtree *JtreeStore

	packagesOnce sync.Once
	packages     map[string]string
	indexMu      sync.Mutex
	index        map[string]*sourceIndex
	matrix       map[string]map[string]any
	templates    templateIndex // R27: hand-ported D templates' parameters
	// shared, when set, is the universe this one was cloned from: the pinned source index and the template index,
	// both read-only views of files nothing changes during a run, come from it (Clone).
	shared *Universe
}

// Clone is a universe over the same loaded data as u (pins, mappings, manifests, plans, plan defaults, rows and
// bindings, which nothing changes after NewUniverse) and the same source and template indexes, with its own batch,
// prediction, project, body translator and lazy package and matrix tables, as a fresh NewUniverse of the same
// checkout and cache starts with: RegenerateSkeletons gives each file one instead of loading and walking everything
// again. TestCloneSharesEveryLoadedField fails when a new loaded field is left out.
func (u *Universe) Clone() *Universe {
	base := u
	if u.shared != nil {
		base = u.shared
	}
	return &Universe{Root: u.Root, Cache: u.Cache, Pins: u.Pins, Repos: u.Repos, Classifiers: u.Classifiers,
		Manifests: u.Manifests, Types: u.Types, BySimple: u.BySimple, Plans: u.Plans, Rows: u.Rows, RowOrder: u.RowOrder,
		Bindings: u.Bindings, Defaults: u.Defaults, Jtree: u.Jtree, index: map[string]*sourceIndex{}, shared: base}
}

type sourceIndex struct {
	once   sync.Once
	byName map[string][]string
}

// Pin returns the pin of a project and tag.
func (u *Universe) Pin(project, tag string) *Pin { return u.Pins[pinKey{project, tag}] }

// planDefaults are the accessor defaults of a type's upstream plan (nil when it has none).
func (u *Universe) planDefaults(typeID string) map[string][]string {
	entry, ok := u.Types[typeID]
	if !ok {
		return nil
	}
	if d := u.Defaults[entry.Project+"-"+entry.Tag]; d != nil {
		return d.Accessors
	}
	return nil
}

func loadJSON(path string, into any) {
	data, err := os.ReadFile(path)
	if err != nil {
		panic(err)
	}
	if err := json.Unmarshal(data, into); err != nil {
		panic(fmt.Sprintf("%s: %v", path, err))
	}
}

// readDirOrder lists a directory in the order the file system returns, as os.scandir (and so glob) does.
func readDirOrder(dir string) []string {
	f, err := os.Open(dir)
	if err != nil {
		return nil
	}
	defer f.Close()
	names, _ := f.Readdirnames(-1)
	return names
}

// orderedElements decodes a mapping.json's "elements" object in file order.
func orderedElements(path string) ([]string, map[string]*Row) {
	data, err := os.ReadFile(path)
	if err != nil {
		panic(err)
	}
	var top map[string]json.RawMessage
	if err := json.Unmarshal(data, &top); err != nil {
		panic(fmt.Sprintf("%s: %v", path, err))
	}
	dec := json.NewDecoder(strings.NewReader(string(top["elements"])))
	if _, err := dec.Token(); err != nil {
		panic(err)
	}
	var order []string
	rows := map[string]*Row{}
	for dec.More() {
		tok, err := dec.Token()
		if err != nil {
			panic(err)
		}
		key := tok.(string)
		var row Row
		if err := dec.Decode(&row); err != nil {
			panic(fmt.Sprintf("%s: %s: %v", path, key, err))
		}
		if _, seen := rows[key]; !seen {
			order = append(order, key)
		}
		rows[key] = &row
	}
	return order, rows
}

// sortedGlob is sorted(dir.glob('*' + suffix)) for plain files.
func sortedGlob(dir, suffix string) []string {
	var out []string
	for _, name := range readDirOrder(dir) {
		if strings.HasSuffix(name, suffix) && !strings.HasPrefix(name, ".") {
			out = append(out, filepath.Join(dir, name))
		}
	}
	sort.Strings(out)
	return out
}

// NewUniverse loads the repository's pins, mappings, manifests and plans.
func NewUniverse(root, cache string) *Universe {
	u := &Universe{Root: root, Cache: cache, Pins: map[pinKey]*Pin{}, Classifiers: map[string]*Classifier{},
		Types: map[string]*TypeEntry{}, BySimple: map[string][]string{}, Plans: map[string]*Plan{},
		Rows: map[string]*Row{}, index: map[string]*sourceIndex{}}
	var upstreams struct {
		Upstreams []*Pin `json:"upstreams"`
	}
	loadJSON(filepath.Join(root, "api", "upstreams.json"), &upstreams)
	for _, p := range upstreams.Upstreams {
		u.Pins[pinKey{p.Project, p.Version}] = p
	}
	api := filepath.Join(root, "api")
	type repoRows struct {
		order []string
		rows  map[string]*Row
	}
	var repos []string
	for _, name := range readDirOrder(api) {
		if strings.HasPrefix(name, ".") {
			continue
		}
		if st, err := os.Stat(filepath.Join(api, name, "mapping.json")); err == nil && !st.IsDir() {
			repos = append(repos, name)
		}
	}
	loaded := make([]repoRows, len(repos))
	parallel(len(repos), func(i int) {
		order, rows := orderedElements(filepath.Join(api, repos[i], "mapping.json"))
		loaded[i] = repoRows{order, rows}
	})
	u.Repos = repos
	for i, repo := range repos {
		u.Classifiers[repo] = NewClassifier(loaded[i].order, loaded[i].rows)
	}
	manifests := sortedGlob(filepath.Join(api, "upstream"), ".json")
	u.Manifests = make([]*Manifest, len(manifests))
	parallel(len(manifests), func(i int) {
		var m Manifest
		loadJSON(manifests[i], &m)
		u.Manifests[i] = &m
	})
	for _, m := range u.Manifests {
		for _, t := range m.Types {
			if _, ok := u.Types[t.ID]; !ok {
				u.Types[t.ID] = &TypeEntry{m.Project, m.Version, t}
				u.BySimple[lastPart(t.ID)] = append(u.BySimple[lastPart(t.ID)], t.ID)
			}
		}
	}
	u.Bindings = LoadBindings(filepath.Join(api, "port-plan", "engine-bindings.json"))
	for _, path := range sortedGlob(filepath.Join(api, "port-plan"), ".json") {
		var plan struct {
			Upstream string           `json:"upstream"`
			Types    map[string]*Plan `json:"types"`
			Defaults *PlanDefaults    `json:"defaults"`
		}
		loadJSON(path, &plan)
		for k, v := range plan.Types {
			u.Plans[k] = v
		}
		if plan.Defaults != nil {
			if u.Defaults == nil {
				u.Defaults = map[string]*PlanDefaults{}
			}
			u.Defaults[plan.Upstream] = plan.Defaults
		}
	}
	for i := range repos {
		for _, key := range loaded[i].order {
			row := loaded[i].rows[key]
			if !strings.Contains(key, "#") && (row.Status == "ported" || row.Status == "adapted") &&
				strings.Contains(row.DName(), ".") {
				if _, ok := u.Rows[key]; !ok {
					u.Rows[key] = row
					u.RowOrder = append(u.RowOrder, key)
				}
			}
		}
	}
	return u
}

func lastPart(s string) string {
	if i := strings.LastIndex(s, "."); i >= 0 {
		return s[i+1:]
	}
	return s
}

// rsplit1 is s.rsplit('.', 1)[0].
func headPart(s string) string {
	if i := strings.LastIndex(s, "."); i >= 0 {
		return s[:i]
	}
	return s
}

// Predicted is Universe.predicted: with Predict on, the R1 row a pinned, not yet mapped type gets when it is
// ported in the same batch, its D module taken from the nearest mapped Java package. nil otherwise.
func (u *Universe) Predicted(typeID string) *Row {
	if !u.Predict {
		return nil
	}
	entry, ok := u.Types[typeID]
	if !ok || u.Exclusion(typeID) != "" {
		return nil
	}
	if u.Batch != nil && !u.Batch[typeID] {
		return nil
	}
	u.packagesOnce.Do(func() {
		u.packages = map[string]string{}
		for _, java := range u.RowOrder {
			row := u.Rows[java]
			t, ok := u.Types[java]
			if !ok || t.T.Package == nil || *t.T.Package == "" {
				continue
			}
			pkg := *t.T.Package
			if strings.HasPrefix(java, pkg+".") && !strings.Contains(java[len(pkg)+1:], ".") {
				if _, seen := u.packages[pkg]; !seen {
					u.packages[pkg] = headPart(row.DName())
				}
			}
		}
	})
	pkg := entry.T.PackageOr(headPart(typeID))
	name := sliceFrom(typeID, py.Len(pkg)+1)
	if strings.Contains(name, ".") {
		// R13: a nested type is declared inside its outer type's port, or hoisted beside a generic one; only a
		// batch emits it (its outer type's emit), so it is predicted only there
		outer := headPart(typeID)
		orow := MappedRow(u, outer)
		if u.Batch == nil || orow == nil || orow.DName() == "" {
			return nil
		}
		d := orow.DName() + "." + DName(lastPart(typeID))
		if o, ok := u.Types[outer]; ok && len(o.T.TypeParameters) > 0 {
			d = headPart(orow.DName()) + "." + lastPart(orow.DName()) + DName(lastPart(typeID))
		}
		return &Row{Status: "predicted", D: &d, Predicted: true}
	}
	if IsJDK(u, typeID) {
		_, symbol := JDKLeaf(pkg, name)
		return &Row{Status: "predicted", D: &symbol, Predicted: true}
	}
	parts := strings.Split(pkg, ".")
	var tail []string
	for len(parts) > 0 {
		if _, ok := u.packages[strings.Join(parts, ".")]; ok {
			break
		}
		tail = append([]string{parts[len(parts)-1]}, tail...)
		parts = parts[:len(parts)-1]
	}
	if len(parts) == 0 {
		return nil
	}
	module := strings.Join(append([]string{u.packages[strings.Join(parts, ".")]}, tail...), ".")
	d := module + "." + strings.ReplaceAll(name, "Spring", "Flint")
	return &Row{Status: "predicted", D: &d, Predicted: true}
}

// sliceFrom is s[n:] in code points.
func sliceFrom(s string, n int) string {
	if n <= 0 {
		return s
	}
	h := py.Head(s, n)
	return s[len(h):]
}

// Exclusion is the category of the row that excludes a type outright (not one merely deferred), or "".
func (u *Universe) Exclusion(typeID string) string {
	for _, repo := range u.Repos {
		_, row := u.Classifiers[repo].Classify(typeID)
		if row != nil && row.Status == "excluded" && row.Category != nil && *row.Category != "deferred" {
			return *row.Category
		}
	}
	return ""
}

// Row is the exact row of an element, or nil.
func (u *Universe) Row(project, tag, element string) *Row {
	pin := u.Pin(project, tag)
	if pin == nil || pin.Repo == nil {
		return nil
	}
	c := u.Classifiers[*pin.Repo]
	if c == nil {
		return nil
	}
	key, row := c.Classify(element)
	if row != nil && key == element {
		return row
	}
	return nil
}

// Source is Universe.source: (Java file, nested names) for a type, its own file or its outer type's.
func (u *Universe) Source(project, tag, typeID string) (string, []string, error) {
	if u.Sources != nil {
		return u.Sources[typeID], nil, nil
	}
	if u.shared != nil && u.shared.Sources == nil && u.shared.Cache == u.Cache {
		return u.shared.Source(project, tag, typeID)
	}
	root := filepath.Join(u.Cache, project+"-"+tag)
	u.indexMu.Lock()
	idx := u.index[root]
	if idx == nil {
		idx = &sourceIndex{}
		u.index[root] = idx
	}
	u.indexMu.Unlock()
	idx.once.Do(func() { idx.byName = walkSources(root) })
	parts := strings.Split(typeID, ".")
	for cut := len(parts); cut > 0; cut-- {
		suffix := "/" + strings.Join(parts[:cut], "/") + ".java"
		var found []string
		for _, p := range idx.byName[parts[cut-1]] {
			if strings.HasSuffix(p, suffix) {
				found = append(found, p)
			}
		}
		if len(found) == 1 {
			return found[0], parts[cut:], nil
		}
		if len(found) > 0 {
			return "", nil, Unsupportedf("%d candidate sources", len(found))
		}
	}
	return "", nil, Unsupportedf("no pinned source file")
}

// walkSources is the os.walk of Universe.source: top-down, directories sorted, test trees skipped.
func walkSources(root string) map[string][]string {
	byName := map[string][]string{}
	var walk func(dir string)
	walk = func(dir string) {
		entries := readDirOrder(dir)
		if entries == nil {
			if _, err := os.Stat(dir); err != nil {
				return
			}
		}
		var dirs, files []string
		for _, name := range entries {
			full := filepath.Join(dir, name)
			st, err := os.Stat(full)
			if err == nil && st.IsDir() {
				dirs = append(dirs, name)
			} else {
				files = append(files, name)
			}
		}
		sort.Strings(dirs)
		rel, _ := filepath.Rel(root, dir)
		rel += "/"
		skip := strings.Contains("/"+rel, "/src/test/") || strings.HasPrefix(rel, "test/") ||
			strings.Contains("/"+rel, "/testFixtures/")
		if !skip {
			sort.Strings(files)
			for _, f := range files {
				if strings.HasSuffix(f, ".java") {
					name := f[:len(f)-5]
					byName[name] = append(byName[name], filepath.Join(dir, f))
				}
			}
		}
		for _, d := range dirs {
			full := filepath.Join(dir, d)
			if st, err := os.Lstat(full); err == nil && st.Mode()&os.ModeSymlink != 0 {
				continue
			}
			walk(full)
		}
	}
	walk(root)
	return byName
}

// Matrix is the policy/upstream-licences.json project entries by name.
func (u *Universe) Matrix() map[string]map[string]any {
	if u.matrix == nil {
		var doc struct {
			Projects []map[string]any `json:"projects"`
		}
		loadJSON(filepath.Join(u.Root, "policy", "upstream-licences.json"), &doc)
		u.matrix = map[string]map[string]any{}
		for _, e := range doc.Projects {
			name, _ := e["name"].(string)
			u.matrix[name] = e
		}
	}
	return u.matrix
}

// ---- the classifier ----

const separators = ".#(),"

type pattern struct {
	rankN, stars, rankLen int
	key                   string
	tokens                []globToken
	row                   *Row
}

type globToken struct {
	kind int // 0 literal rune, 1 '*', 2 '**'
	r    rune
}

// Classifier is api_differences.Classifier: flint api coverage's precedence (exact id, then the longest literal
// prefix, then fewer '**', then the longer pattern; '*' stays within one name and '**' crosses everything).
type Classifier struct {
	exact    map[string]*Row
	byPrefix map[string][]*pattern
	lengths  []int
}

// NewClassifier indexes a mapping's elements.
func NewClassifier(order []string, rows map[string]*Row) *Classifier {
	c := &Classifier{exact: map[string]*Row{}, byPrefix: map[string][]*pattern{}}
	seen := map[int]bool{}
	for _, key := range order {
		row := rows[key]
		star := strings.Index(key, "*")
		if star < 0 {
			c.exact[key] = row
			continue
		}
		n := utf8.RuneCountInString(key[:star])
		p := &pattern{rankN: -n, stars: strings.Count(key, "**"), rankLen: -utf8.RuneCountInString(key), key: key,
			row: row, tokens: globTokens(key)}
		c.byPrefix[key[:star]] = append(c.byPrefix[key[:star]], p)
		if !seen[n] {
			seen[n] = true
			c.lengths = append(c.lengths, n)
		}
	}
	sort.Sort(sort.Reverse(sort.IntSlice(c.lengths)))
	return c
}

func globTokens(key string) []globToken {
	var out []globToken
	runes := []rune(key)
	for i := 0; i < len(runes); i++ {
		if runes[i] == '*' {
			if i+1 < len(runes) && runes[i+1] == '*' {
				out = append(out, globToken{kind: 2})
				i++
			} else {
				out = append(out, globToken{kind: 1})
			}
			continue
		}
		out = append(out, globToken{kind: 0, r: runes[i]})
	}
	return out
}

func globMatch(tokens []globToken, s []rune) bool {
	if len(tokens) == 0 {
		return len(s) == 0
	}
	t := tokens[0]
	switch t.kind {
	case 0:
		return len(s) > 0 && s[0] == t.r && globMatch(tokens[1:], s[1:])
	case 1:
		for i := 0; ; i++ {
			if globMatch(tokens[1:], s[i:]) {
				return true
			}
			if i >= len(s) || strings.ContainsRune(separators, s[i]) {
				return false
			}
		}
	default:
		for i := 0; i <= len(s); i++ {
			if globMatch(tokens[1:], s[i:]) {
				return true
			}
		}
		return false
	}
}

func (p *pattern) less(q *pattern) bool {
	if p.rankN != q.rankN {
		return p.rankN < q.rankN
	}
	if p.stars != q.stars {
		return p.stars < q.stars
	}
	if p.rankLen != q.rankLen {
		return p.rankLen < q.rankLen
	}
	return p.key < q.key
}

// Classify returns (key, row) of the entry that classifies an element, or ("", nil).
func (c *Classifier) Classify(element string) (string, *Row) {
	if row, ok := c.exact[element]; ok {
		return element, row
	}
	runes := []rune(element)
	var best *pattern
	for _, n := range c.lengths {
		if n > len(runes) {
			continue
		}
		for _, p := range c.byPrefix[string(runes[:n])] {
			if (best == nil || p.less(best)) && globMatch(p.tokens, runes) {
				best = p
			}
		}
		if best != nil {
			return best.key, best.row
		}
	}
	return "", nil
}

// ---- concurrency ----

// Workers bounds every concurrent fan-out (runtime.NumCPU() unless set).
var Workers = defaultWorkers()

func defaultWorkers() int { return runtime.NumCPU() }

// parallel runs f(0..n-1) on at most Workers goroutines and waits; a panic is re-raised once all have stopped.
func parallel(n int, f func(int)) {
	if n == 0 {
		return
	}
	workers := Workers
	if workers > n {
		workers = n
	}
	if workers < 1 {
		workers = 1
	}
	var wg sync.WaitGroup
	next := make(chan int)
	var panicked any
	var once sync.Once
	call := func(i int) {
		defer func() {
			if r := recover(); r != nil {
				once.Do(func() {
					panicked = r
					if os.Getenv("FLINT_PORTER_STACK") != "" { // the worker's stack, which the re-panic loses
						os.Stderr.Write(debug.Stack())
					}
				})
			}
		}()
		f(i)
	}
	for w := 0; w < workers; w++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for i := range next {
				call(i)
			}
		}()
	}
	for i := 0; i < n; i++ {
		next <- i
	}
	close(next)
	wg.Wait()
	if panicked != nil {
		panic(panicked)
	}
}
