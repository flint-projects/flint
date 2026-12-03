// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"fmt"
	"io"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"

	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/jtree"
	"flint/tools/porter/internal/py"
)

// ADR-037 Phase A: the typed javac trees (flint.jtree/1, tools/porter/javac-plugin) beside the tree-sitter ones.
// With --jtree DIR the body translator's type decisions are cross-checked against javac's: every overload chosen,
// every name's symbol and every typed name, field access, call and object creation. The check only observes; the
// output stays byte-identical, and each disagreement is a heuristic bug, reported with --jtree-report FILE.

// ListSources prints every type an --emit package selector offers, with its Java package and source file (--list-sources): the corpus the javac
// plugin runs on (tools/porter/jtree_corpus.py).
func ListSources(u *Universe, stdout io.Writer) int {
	lines := map[string]bool{}
	for t := range emitCandidates(u) {
		entry, ok := u.Types[t]
		if !ok {
			continue
		}
		path, _, err := u.Source(entry.Project, entry.Tag, t)
		if err != nil || path == "" {
			continue
		}
		lines[entry.Project+"\t"+entry.Tag+"\t"+str(entry.T.Package)+"\t"+t+"\t"+path] = true
	}
	out := make([]string, 0, len(lines))
	for l := range lines {
		out = append(out, l)
	}
	sort.Strings(out)
	for _, l := range out {
		fmt.Fprintln(stdout, l)
	}
	return 0
}

// JtreeStore reads the jtree unit of a Java source on demand: DIR/<source relative to the cache>.jtree.json.
type JtreeStore struct {
	Dir, Cache string
	// Typed lets the translator use the typed trees where the source leaves it without an answer (B34, --typed);
	// without it the trees only cross-check.
	Typed bool

	mu    sync.Mutex
	files map[string]*jtreeFile
	Log   *JtreeLog
}

type jtreeFile struct {
	once   sync.Once
	unit   *jtree.Unit
	tokens []jtree.Token
	err    error
	names  map[string]string // simple or partly qualified type name -> javac's qualified name ("" when ambiguous)
}

// Resolve is javac's reading of a type name written in typeID's source: the qualified type the unit's declarations
// name with that simple (or partly qualified) spelling. known is false without a clean typed tree or when the unit
// never names it, or names two types with that spelling; the caller keeps its own lookup then.
func (s *JtreeStore) Resolve(u *Universe, typeID, text string) (string, bool) {
	if s == nil {
		return "", false
	}
	entry, ok := u.Types[typeID]
	if !ok {
		return "", false
	}
	path, _, err := u.Source(entry.Project, entry.Tag, typeID)
	if err != nil || path == "" {
		return "", false
	}
	f := s.file(path)
	if f.err != nil || !f.unit.Clean() {
		return "", false
	}
	q := f.names[strings.TrimSpace(text)]
	return q, q != ""
}

// NewJtreeStore reads units under dir for sources under cache.
func NewJtreeStore(dir, cache string) *JtreeStore {
	return &JtreeStore{Dir: dir, Cache: cache, files: map[string]*jtreeFile{}, Log: NewJtreeLog()}
}

func (s *JtreeStore) file(source string) *jtreeFile {
	s.mu.Lock()
	f := s.files[source]
	if f == nil {
		f = &jtreeFile{}
		s.files[source] = f
	}
	s.mu.Unlock()
	f.once.Do(func() {
		rel, err := filepath.Rel(s.Cache, source)
		if err != nil || strings.HasPrefix(rel, "..") {
			f.err = fmt.Errorf("%s is outside the cache", source)
			return
		}
		f.unit, f.err = jtree.Read(filepath.Join(s.Dir, rel+".jtree.json"))
		if f.err != nil {
			return
		}
		src, err := os.ReadFile(source)
		if err != nil {
			f.err = err
			return
		}
		f.tokens = jtree.Lex(src, 0, 1<<62)
		f.names = jtree.DeclaredNames(f.unit)
	})
	return f
}

// Checker is the cross-check of one body, or nil when the body has no usable typed tree (the reason is counted).
func (s *JtreeStore) Checker(source, element, typeID string, line int, name string, ast *body.Node) body.Checker {
	if c := s.Body(source, element, typeID, line, name, ast); c != nil {
		return c
	}
	return nil
}

// Body is one body's aligned typed tree, or nil when it has none (the reason is counted).
func (s *JtreeStore) Body(source, element, typeID string, line int, name string, ast *body.Node) *jtreeChecker {
	f := s.file(source)
	if f.err != nil {
		s.Log.body(element, "no jtree unit")
		return nil
	}
	if !f.unit.Clean() {
		s.Log.body(element, "unit attributed with errors")
		return nil
	}
	member, chain := f.unit.MemberIn(line, name)
	if member == nil || member.Body == nil && member.Init == nil {
		s.Log.body(element, "no jtree member")
		return nil
	}
	root := member.Body
	if root == nil {
		root = member.Init
	}
	start, end := root.Start(), root.End()
	lo := sort.Search(len(f.tokens), func(i int) bool { return f.tokens[i].Offset >= start })
	hi := sort.Search(len(f.tokens), func(i int) bool { return f.tokens[i].Offset >= end })
	var leaves []jtree.Leaf[*body.Node]
	ast.Walk(func(n *body.Node) bool {
		if n.X != nil && (n.K == "identifier" || n.K == "type_identifier" || n.K == "this" || n.K == "super") {
			leaves = append(leaves, jtree.Leaf[*body.Node]{Key: n, Text: *n.X})
		}
		return true
	})
	offsets, missed := jtree.Align(leaves, f.tokens[lo:hi])
	if s.Log.body(element, "checked") {
		s.Log.count("leaves", len(leaves))
		s.Log.count("leaves unaligned", missed)
	}
	this := typeID
	if len(chain) > 0 {
		this = chain[len(chain)-1].Name
	}
	return &jtreeChecker{log: s.Log, element: element, this: this, offsets: offsets, idx: jtree.NewIndex(root),
		bounds: jtree.Bounds(member, chain)}
}

// jtreeChecker compares one body's decisions with javac's.
type jtreeChecker struct {
	log     *JtreeLog
	element string
	this    string
	offsets map[*body.Node]int
	idx     jtree.Index
	bounds  map[string]string
}

// anchor is the identifier leaf that carries a node's name token.
func anchor(n *body.Node) *body.Node {
	if n == nil {
		return nil
	}
	switch n.K {
	case "identifier", "type_identifier", "this", "super":
		return n
	case "method_invocation":
		return n.Field("name")
	case "field_access":
		return n.Field("field")
	case "explicit_constructor_invocation":
		return n.Field("constructor")
	case "object_creation_expression", "cast_expression":
		return typeName(n.Field("type"))
	}
	return nil
}

// jtreeTypes answers the translator's type questions from javac's tree (B34, flint-porter --typed).
type jtreeTypes struct{ c *jtreeChecker }

// Types is the body's typed tree for the translator.
func (c *jtreeChecker) Types() body.Typed { return jtreeTypes{c} }

func (x jtreeTypes) Call(n *body.Node) *body.TypedCall {
	j := x.c.find(n, "call", "new")
	if j == nil || j.Callee == nil {
		return nil
	}
	tc := &body.TypedCall{Owner: j.Callee.Owner, Name: j.Callee.Name, Params: j.Callee.Params,
		Static: j.Callee.Static, Interface: j.Callee.Interface, Dispatch: j.Dispatch}
	if j.Varargs {
		return nil // the translator's varargs form is its own
	}
	for _, a := range j.Args {
		tc.ArgConv = append(tc.ArgConv, append([]string{}, a.Conv...))
	}
	return tc
}

func (x jtreeTypes) Node(n *body.Node) *body.TypedNode {
	kinds := []string{"ident", "select", "call", "new"}
	if n.K == "cast_expression" {
		kinds = []string{"cast"}
	}
	j := x.c.find(n, kinds...)
	if j == nil {
		return nil
	}
	tn := &body.TypedNode{Kind: j.K, Type: jtree.Erasure(j.T, x.c.bounds), Cast: j.Cast}
	if j.K == "cast" {
		tn.Type = jtree.Erasure(j.Type, x.c.bounds)
	}
	if j.Sym != nil {
		tn.SymKind, tn.SymOwner, tn.SymStatic = j.Sym.Kind, j.Sym.Owner, j.Sym.Static
	}
	return tn
}

// typeName is the simple-name leaf of a type node: `Foo` in `a.b.Foo<T>`.
func typeName(n *body.Node) *body.Node {
	if n == nil {
		return nil
	}
	switch n.K {
	case "type_identifier", "identifier":
		return n
	case "generic_type":
		kids := n.Kids()
		if len(kids) > 0 {
			return typeName(kids[0])
		}
	case "array_type":
		return typeName(n.Field("element"))
	case "scoped_type_identifier", "annotated_type":
		kids := n.Kids()
		for i := len(kids) - 1; i >= 0; i-- {
			if kids[i].K == "type_identifier" || kids[i].K == "identifier" || kids[i].K == "generic_type" {
				return typeName(kids[i])
			}
		}
	}
	return nil
}

// key names a node of the body for counting: its anchor's offset, or its text when it has none.
func (c *jtreeChecker) key(n *body.Node) string {
	if a := anchor(n); a != nil {
		if off, ok := c.offsets[a]; ok {
			return fmt.Sprintf("%s@%d:%s", c.element, off, n.K)
		}
	}
	return c.element + "?" + n.K + ":" + n.Text()
}

func (c *jtreeChecker) find(n *body.Node, kinds ...string) *jtree.Node {
	a := anchor(n)
	if a == nil {
		return nil
	}
	off, ok := c.offsets[a]
	if !ok {
		return nil
	}
	return c.idx.At(off, kinds...)
}

// spell is the porter's type as the schema's erasure spells it, or "" when it isn't comparable (an unresolved or
// unknown type).
func spell(t body.JType) string {
	switch t.Kind {
	case body.Void:
		return "void"
	case body.Null:
		return "null"
	case body.Prim:
		return t.Name
	case body.Str:
		return "java.lang.String"
	case body.Array:
		if t.Elem == nil {
			return ""
		}
		inner := spell(*t.Elem)
		if inner == "" {
			return ""
		}
		return inner + "[]"
	case body.Ref:
		if t.Name == body.Unknown || t.Name == "" {
			return ""
		}
		if t.IsAny() {
			return "java.lang.Object"
		}
		return t.Name
	}
	return ""
}

func (c *jtreeChecker) Call(n *body.Node, callee *body.Callee) {
	key := c.key(n)
	j := c.find(n, "call", "new")
	if j == nil || j.Callee == nil {
		c.log.decision("call", false, key)
		return
	}
	if callee.Typed {
		c.log.decision("call (javac's, B34)", true, key)
		return
	}
	c.log.decision("call", true, key)
	where := c.element + " " + strings.TrimSpace(n.Text())
	if len(callee.Params) != len(j.Callee.Params) {
		c.log.disagree("overload", where, fmt.Sprintf("porter %s, javac %s#%s%s", callee.Element, j.Callee.Owner,
			j.Callee.Name, j.Callee.Desc))
		return
	}
	for i, p := range callee.Params {
		ps := spell(p)
		if ps == "" {
			continue
		}
		if ps != j.Callee.Params[i] {
			c.log.disagree("overload", where, fmt.Sprintf("porter %s, javac %s#%s(%s)", callee.Element,
				j.Callee.Owner, j.Callee.Name, strings.Join(j.Callee.Params, ",")))
			return
		}
	}
	if !callee.Ctor && callee.Static != j.Callee.Static {
		c.log.disagree("static", where, fmt.Sprintf("porter static=%v, javac static=%v", callee.Static,
			j.Callee.Static))
	}
	if owner, _, ok := strings.Cut(callee.Element, "#"); ok && owner != "" && owner != j.Callee.Owner {
		c.log.disagree("owner", where, fmt.Sprintf("porter %s, javac %s", owner, j.Callee.Owner))
	}
}

// exprKind is the jtree kind of a tree-sitter expression node the checker types (flint.jtree/1's own names).
func exprKind(k string) string {
	switch k {
	case "identifier":
		return "ident"
	case "field_access":
		return "select"
	case "method_invocation":
		return "call"
	case "object_creation_expression":
		return "new"
	}
	return ""
}

func (c *jtreeChecker) Expr(n *body.Node, t body.JType) {
	kind := exprKind(n.K)
	key := c.key(n)
	j := c.find(n, kind)
	if j == nil || j.T == "" {
		c.log.decision("type", false, key)
		return
	}
	ps := spell(t)
	if ps == "" {
		c.log.decision("type (porter type unknown)", false, key)
		return
	}
	c.log.decision("type", true, key)
	want := jtree.Erasure(j.T, c.bounds)
	if ps != want {
		c.log.disagree("type of a "+kind, c.element+" "+strings.TrimSpace(n.Text()),
			fmt.Sprintf("porter %s, javac %s", ps, j.T))
	}
}

func (c *jtreeChecker) Name(n *body.Node, v *body.Var) {
	key := c.key(n)
	j := c.find(n, "ident", "select")
	if j == nil || j.Sym == nil {
		c.log.decision("name", false, key)
		return
	}
	c.log.decision("name", true, key)
	where := c.element + " " + n.Text()
	if v == nil {
		if !j.Sym.Local() {
			c.log.disagree("local or field", where, "porter local, javac "+j.Sym.Kind+" of "+j.Sym.Owner)
		}
		return
	}
	if !j.Sym.Field() {
		c.log.disagree("local or field", where, "porter field, javac "+j.Sym.Kind)
		return
	}
	if v.Static != j.Sym.Static {
		c.log.disagree("field static", where, fmt.Sprintf("porter static=%v, javac static=%v", v.Static,
			j.Sym.Static))
	}
	if v.Owner != "" && v.Owner != j.Sym.Owner {
		c.log.disagree("field owner", where, fmt.Sprintf("porter %s, javac %s", v.Owner, j.Sym.Owner))
	}
	if j.Via != "" && strings.HasPrefix(j.Via, "outer:") {
		c.log.disagree("field owner", where, "porter "+v.Owner+", javac reaches it through "+j.Via)
	}
}

// JtreeLog collects the cross-check's counts and disagreements; derivations run concurrently.
type JtreeLog struct {
	mu           sync.Mutex
	bodies       map[string]int
	counts       map[string]int
	checked      map[string]int
	unmatched    map[string]int
	seen         map[string]bool
	disagreeKeys map[string]bool
	items        map[string][]string
}

// NewJtreeLog is an empty log.
func NewJtreeLog() *JtreeLog {
	return &JtreeLog{bodies: map[string]int{}, counts: map[string]int{}, checked: map[string]int{},
		unmatched: map[string]int{}, seen: map[string]bool{}, disagreeKeys: map[string]bool{},
		items: map[string][]string{}}
}

// body counts a body's outcome once (it is translated in several derivations); it reports whether this is the first.
func (l *JtreeLog) body(element, outcome string) bool {
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.seen["body\x00"+element] {
		return false
	}
	l.seen["body\x00"+element] = true
	l.bodies[outcome]++
	return true
}

func (l *JtreeLog) count(what string, n int) {
	l.mu.Lock()
	l.counts[what] += n
	l.mu.Unlock()
}

// decision counts one decision once: key names the body and the node (a body is translated in several rounds and
// derivations).
func (l *JtreeLog) decision(kind string, matched bool, key string) {
	l.mu.Lock()
	k := kind + "\x00" + key
	if l.seen[k] {
		l.mu.Unlock()
		return
	}
	l.seen[k] = true
	if matched {
		l.checked[kind]++
	} else {
		l.unmatched[kind]++
	}
	l.mu.Unlock()
}

// disagree records one disagreement once (a body is translated again in each fixpoint round and derivation).
func (l *JtreeLog) disagree(category, where, detail string) {
	key := category + "\x00" + where + "\x00" + detail
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.disagreeKeys[key] {
		return
	}
	l.disagreeKeys[key] = true
	l.items[category] = append(l.items[category], where+": "+detail)
}

// Report is the log as JSON: body outcomes, decisions checked and unmatched, and the disagreements by category.
func (l *JtreeLog) Report() *py.Dict {
	l.mu.Lock()
	defer l.mu.Unlock()
	dict := func(m map[string]int) *py.Dict {
		d := py.NewDict()
		keys := make([]string, 0, len(m))
		for k := range m {
			keys = append(keys, k)
		}
		sort.Strings(keys)
		for _, k := range keys {
			d.Set(k, m[k])
		}
		return d
	}
	counts := map[string]int{}
	cats := make([]string, 0, len(l.items))
	for k, v := range l.items {
		counts[k] = len(v)
		cats = append(cats, k)
	}
	sort.Strings(cats)
	all := py.NewDict()
	for _, k := range cats {
		items := append([]string(nil), l.items[k]...)
		sort.Strings(items)
		list := make([]any, len(items))
		for i, s := range items {
			list[i] = s
		}
		all.Set(k, list)
	}
	return py.NewDict().Set("schema", "flint.jtree-check/1").Set("bodies", dict(l.bodies)).
		Set("tokens", dict(l.counts)).Set("decisionsChecked", dict(l.checked)).
		Set("decisionsUnmatched", dict(l.unmatched)).Set("disagreements", dict(counts)).Set("details", all)
}

// WriteReport writes the report to path, with every body's outcome in the last derivation (element -> "" when
// translated, else the refusal), and a one-line summary to w.
func (l *JtreeLog) WriteReport(path string, w io.Writer, bodies *BodyTranslator) {
	r := l.Report()
	if bodies != nil {
		bodies.outcomeMu.Lock()
		keys := make([]string, 0, len(bodies.Outcome))
		for k := range bodies.Outcome {
			keys = append(keys, k)
		}
		sort.Strings(keys)
		outcomes := py.NewDict()
		for _, k := range keys {
			outcomes.Set(k, bodies.Outcome[k])
		}
		bodies.outcomeMu.Unlock()
		r.Set("outcomes", outcomes)
	}
	if path != "" {
		if err := os.WriteFile(path, []byte(py.Dumps(r, 1, true, false)+"\n"), 0o644); err != nil {
			panic(err)
		}
	}
	l.mu.Lock()
	total := 0
	for _, v := range l.items {
		total += len(v)
	}
	l.mu.Unlock()
	fmt.Fprintf(w, "jtree cross-check: %d disagreements\n", total)
}
