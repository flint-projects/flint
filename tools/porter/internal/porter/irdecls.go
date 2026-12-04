// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"flint/tools/porter/internal/ir"
	"flint/tools/porter/internal/py"
	"flint/tools/porter/internal/tables"
)

// The declaration bridge and superset check (ADR-037 Phase B, B3). The IR's declaration passes (select, place,
// types, members, constants; internal/ir/decl.go) read what only the porter knows through ir.DeclInputs: rows and
// R1 predictions, port plans, the D facts of hand-written bases, port:hand blocks, and the source facts jtree doesn't
// carry yet (annotations, Javadoc, a literal as written, R6's accessor shape). porterInputs serves them from an emit's
// final batch. IRDecls then compares every declaration and row the emit derived with the IR's (compiler-ir.md 7's
// superset check: each one the pre-IR porter emits must come out the same; the IR may add).

// porterInputs serves ir.DeclInputs from an emit's final batch.
type porterInputs struct {
	p      *Porter
	result *EmitResult
	items  map[string]*Item
	types  map[string]*ir.TypeInfo
}

// NewPorterInputs are the declaration inputs of an emit's final batch.
func NewPorterInputs(p *Porter, result *EmitResult) ir.DeclInputs {
	in := &porterInputs{p: p, result: result, items: map[string]*Item{}, types: map[string]*ir.TypeInfo{}}
	add := func(item *Item) {
		in.items[item.Type] = item
		for _, c := range item.Descendants() {
			in.items[c.Type] = c
		}
	}
	for _, item := range p.DerivedItem { // every type an attempt derived (B3's census lowers all their bodies)
		add(item)
	}
	for _, t := range result.Order {
		add(result.Items[t])
	}
	return in
}

func (in *porterInputs) Emit() bool { return in.p.U.Batch != nil }

func (in *porterInputs) Type(java string) *ir.TypeInfo {
	if info, ok := in.types[java]; ok {
		return info
	}
	u := in.p.U
	_, pinned := u.Types[java]
	row := MappedRow(u, java)
	item := in.items[java]
	if !pinned && row == nil && item == nil {
		in.types[java] = nil
		return nil
	}
	info := &ir.TypeInfo{Excluded: u.Exclusion(java), JDK: IsJDK(u, java)}
	if item != nil && item.Scope != nil && item.Scope.Unreachable != nil {
		if pkg := item.Scope.Unreachable("flint.conc.slot"); pkg != "" || len(in.p.Index()["flint.conc.slot"]) == 0 {
			info.NoSlot = ":" + item.Package + " has no DUB dependency on flint:conc (ProcessSlot)"
		}
	}
	if row != nil {
		info.D, info.Predicted = row.DName(), row.Predicted
	}
	if item != nil && info.D == "" && item.Symbol != "" {
		info.D, info.Predicted = item.Symbol, true // R13: a nested type's symbol through its outer type
	}
	plan := u.Plans[java]
	info.Kind, info.Templated = plan.kind(), !plan.erased()
	for _, tp := range javaTypeParameters(u, java) {
		bound := tp.Bound
		if bound != "" && bound != "Object" && bound != "java.lang.Object" && !strings.Contains(bound, "<") {
			if full := resolveIn(u, java, bound); full != "" {
				bound = full
			}
		}
		info.Params = append(info.Params, ir.TypeParamInfo{Name: tp.Name, Bound: bound})
	}
	if row != nil {
		if lo, hi, known := dTemplateArity(u, java, row); known {
			info.Arity = []int{lo, hi}
		}
	}
	info.Throwable, info.Parent = Throwable(u, java), ParentOf(u, java)
	if entry, ok := u.Types[java]; ok {
		for _, m := range entry.T.Members {
			if m.Kind == "method" && has(m.Modifiers, "default") {
				info.DefaultMethods = true
			}
		}
	}
	info.Value = tables.ValueKind(plan.kind()) || javaValueEnum(u, java)
	if item != nil {
		pl := plan
		if pl == nil {
			pl = item.DefaultPlan
		}
		if pl != nil {
			pi := &ir.PlanInfo{Kind: pl.kind(), Methods: pl.Methods, State: pl.State, Default: u.Plans[java] == nil,
				Defaults: u.planDefaults(java), Optimize: pl.Optimize}
			if pl.Storage != nil {
				pi.Storage = *pl.Storage
			}
			if pl.Accessors != nil {
				pi.Accessors, pi.HasAccessors = *pl.Accessors, true
			}
			if pl.Interfaces != nil {
				pi.Interfaces, pi.HasInterfaces = *pl.Interfaces, true
			}
			info.Plan = pi
		}
	}
	in.types[java] = info
	return info
}

func (in *porterInputs) Hand(java string) *ir.HandInfo {
	block, ok := in.result.Filled[HandKey(java)] // the same committed blocks every attempt reads
	if !ok {
		return nil
	}
	return &ir.HandInfo{Lines: block, Names: sortedKeys(memberNamesOf(strings.Join(block, "\n")))}
}

func (in *porterInputs) Facts(java string) *ir.BaseFacts {
	d := in.result.Derived[java]
	if d == nil {
		d = in.p.Derivations[java]
	}
	if d == nil {
		return nil
	}
	f := d.BaseFacts
	out := &ir.BaseFacts{Overloads: f.Overloads, HasOverloads: f.Overloads != nil, HasMembers: f.Members != nil,
		HasDDefaults: f.DDefaults != nil}
	out.Members = sortedKeys(f.Members)
	out.DDefaults = sortedKeys(f.DDefaults)
	conv := func(sigs []DSig) []ir.DSig {
		var o []ir.DSig
		for _, s := range sigs {
			o = append(o, ir.DSig{Returns: s.Returns, Params: s.Params})
		}
		return o
	}
	if f.Methods != nil {
		out.Methods = map[string][]ir.DSig{}
		for k, v := range f.Methods {
			out.Methods[k] = conv(v)
		}
	}
	if f.Bases != nil {
		out.Bases = map[string]map[string][]ir.DSig{}
		for b, m := range f.Bases {
			out.Bases[b] = map[string][]ir.DSig{}
			for k, v := range m {
				out.Bases[b][k] = conv(v)
			}
		}
	}
	return out
}

func (in *porterInputs) Overrides(java, sig string) bool { return Overrides(in.p.U, java, sig) }

func (in *porterInputs) ThrowableChain(java, sig string) (bool, bool) {
	return ThrowableChainDeclares(in.p.U, java, sig)
}

// Source reads a declaration's source facts from the porter's reading of its type (until jtree carries them).
func (in *porterInputs) Source(element string) *ir.SourceInfo {
	typeID, sig, member := strings.Cut(element, "#")
	item := in.items[typeID]
	if item == nil || item.Class == nil {
		return nil
	}
	decl := item.Class
	if !member {
		src := &ir.SourceInfo{Deprecated: deprecation(decl.Annotations), Doc: ddocText(decl.Javadoc)}
		src.Annotations = annotationNames(decl.Annotations)
		if err := CheckAnnotations(decl.Annotations, "type"); err != nil {
			src.Unknown = err.Error()
		}
		return src
	}
	for _, f := range decl.Fields {
		for _, d := range f.Declarators {
			if d.Name != sig {
				continue
			}
			src := &ir.SourceInfo{Annotations: annotationNames(f.Annotations), Doc: ddocText(f.Javadoc),
				Nullable: nullableDecl(f.Annotations, str(f.Type))}
			if err := CheckAnnotations(f.Annotations, "field"); err != nil {
				src.Unknown = err.Error()
			}
			if v := str(d.Value); v != "" && Literal.MatchString(py.Strip(v)) {
				src.Literal = py.Strip(v)
			}
			return src
		}
	}
	callable := func(c *Callable, what string) *ir.SourceInfo {
		src := &ir.SourceInfo{Annotations: annotationNames(c.Annotations), Doc: ddocText(c.Javadoc),
			Deprecated: deprecation(c.Annotations), Nullable: nullableDecl(c.Annotations, str(c.Type))}
		for _, a := range c.Annotations {
			if p := Inline(simpleName(a)); p != "" {
				src.Inline = append(src.Inline, p)
			}
		}
		if err := CheckAnnotations(c.Annotations, what); err != nil {
			src.Unknown = err.Error()
		}
		for _, p := range c.Parameters {
			_, inner := StripAnnotations(p.TypeText())
			src.Params = append(src.Params, ir.SourceParam{Annotations: annotationNames(p.Annotations),
				Nullable: annotated(p.Annotations, "Nullable") || inner})
		}
		return src
	}
	written := func(c *Callable, ctor bool) string {
		if ctor {
			return ctorSignature(c)
		}
		return Signature(c)
	}
	// a member no manifest lists: B1's spelling rule may spell a parameter type otherwise than the source wrote it
	loose := func(s string) string {
		name, params, _ := strings.Cut(strings.TrimSuffix(s, ")"), "(")
		var out []string
		for _, p := range SplitArguments(params) {
			out = append(out, lastPart(strings.ReplaceAll(p, "...", "[]")))
		}
		return name + "(" + strings.Join(out, ",") + ")"
	}
	find := func(list []*Callable, ctor bool) *Callable {
		for _, c := range list {
			if written(c, ctor) == sig {
				return c
			}
		}
		var found []*Callable
		for _, c := range list {
			if loose(written(c, ctor)) == loose(sig) {
				found = append(found, c)
			}
		}
		if len(found) == 1 {
			return found[0]
		}
		return nil
	}
	if c := find(decl.Constructors, true); c != nil {
		src := callable(c, "constructor")
		src.Element = typeID + "#" + ctorSignature(c)
		return src
	}
	if m := find(decl.Methods, false); m != nil {
		src := callable(m, "method")
		src.Element = typeID + "#" + Signature(m)
		if decl.Kind != "interface" {
			for _, a := range AccessorsOf(decl) {
				if a.Method == m {
					src.Accessor = a.Declarator.Name
				}
			}
		}
		return src
	}
	return nil
}

func annotationNames(list []Annotation) []string {
	var out []string
	for _, a := range list {
		out = append(out, a.Name)
	}
	return out
}

// DeclareCorpus runs load, world and the declaration passes over a jtree corpus with an emit's inputs, checking the
// IR's invariants after each pass.
func DeclareCorpus(root, jtreeDir string, inputs ir.DeclInputs) (*ir.State, error) {
	all, err := ir.ReadJTreeDir(jtreeDir)
	if err != nil {
		return nil, err
	}
	var trees []ir.JTreeInput
	for _, t := range all {
		if t.Unit.Clean() { // load takes only units javac attributed cleanly; the rest stay undeclared
			trees = append(trees, t)
		}
	}
	st := &ir.State{JTree: trees, API: filepath.Join(root, "api"), Inputs: inputs}
	_, err = ir.Default().Run(st, ir.Options{Passes: []string{ir.LoadName, ir.WorldName, ir.SelectName,
		ir.PlaceName, ir.TypesName, ir.MembersName, ir.ConstantsName}, Initial: []string{"jtree"}, Verify: true})
	return st, err
}

// ---- the superset check ----

// IRDeclsReport is the superset check's report: flint.fir-decls-check/1.
type IRDeclsReport struct {
	Schema string `json:"schema"`
	// Types the emit derived, and of those the IR declared and refused.
	Types      int `json:"types"`
	IRDeclared int `json:"irDeclared"`
	// Declarations (heads) and rows the emit derived, and how many the IR gives the same, gives otherwise, or lacks.
	Heads        int `json:"heads"`
	HeadsSame    int `json:"headsSame"`
	HeadsDiffer  int `json:"headsDiffer"`
	HeadsMissing int `json:"headsMissing"`
	Rows         int `json:"rows"`
	RowsSame     int `json:"rowsSame"`
	RowsDiffer   int `json:"rowsDiffer"`
	RowsMissing  int `json:"rowsMissing"`
	// IRAdded are declarations only the IR gives (the emit left them pending or refused their type).
	IRAdded int `json:"irAdded"`
	// Expected are the differences coordinator decision 4 makes on purpose (volatile fields).
	Expected int `json:"expected"`
	// Missing gives each missing declaration's reason in the IR, by form; Differences lists every other one.
	MissingWhy  map[string]int     `json:"missingWhy"`
	Differences []IRDeclDifference `json:"differences"`
	Refused     map[string]string  `json:"refusedTypes,omitempty"` // emitted types the IR refused, with why
	// Atomic are the volatile fields of the emitted types the IR declares on ProcessWord or ProcessSlot (decision 4),
	// with their D type; Pending counts the IR's pending members of the emitted types by reason.
	Atomic  map[string]string `json:"atomic,omitempty"`
	Pending map[string]int    `json:"pending,omitempty"`
}

// IRDeclDifference is one declaration or row that differs.
type IRDeclDifference struct {
	Element string `json:"element"`
	What    string `json:"what"` // head, row, missing
	Emit    string `json:"emit"`
	IR      string `json:"ir"`
}

// irDecl is one IR declaration's head and row.
type irDecl struct {
	head, row, pending string
	atomic             string // a volatile field's D storage (decision 4)
}

// IRDeclarations reads every element's declaration, row and pending reason off a declared corpus.
func IRDeclarations(st *ir.State, root string) map[string]*irDecl {
	p := &Printer{Root: root}
	out := map[string]*irDecl{}
	row := func(rules []string) string {
		var r []string
		for _, x := range rules {
			if strings.HasPrefix(x, "R") {
				r = append(r, x)
			}
		}
		rs := Rules{}
		for _, x := range r {
			rs[x] = true
		}
		s := status(rs)
		return s.Status + " " + strings.Join(s.Rules, ",")
	}
	var visit func(t *ir.Node)
	visit = func(t *ir.Node) {
		if t.DKind == "" {
			return
		}
		out[t.Element] = &irDecl{head: irHead(p, t), row: row(t.Rules)}
		for _, m := range t.Members {
			switch m.K {
			case "Type":
				visit(m)
			case "Refused":
				out[m.Element] = &irDecl{pending: m.Why}
			case "Field":
				if m.Storage == "skipped" || m.Storage == ir.StorageHandle || m.Element == "" {
					continue
				}
				d := &irDecl{head: irFieldHead(p, m)}
				if m.Storage == ir.StorageAtomic {
					d.atomic = m.DType
				}
				if !hasMod(m.Mods, "private") {
					d.row = row(m.Rules)
				}
				out[m.Element] = d
			case "Method":
				if m.Origin == "mandated" || m.Element == "" {
					continue
				}
				d := &irDecl{row: row(m.Rules)}
				if m.Origin != "implicit" {
					d.head = irMethodHead(p, m)
				}
				out[m.Element] = d
			}
		}
	}
	for _, u := range st.Corpus.Units {
		for _, t := range u.Decls {
			if t.K == "Type" {
				visit(t)
			}
		}
	}
	return out
}

// irHead is a type's head as Derive writes it.
func irHead(p *Printer, t *ir.Node) (head string) {
	defer func() {
		if recover() != nil {
			head = "<unprintable>"
		}
	}()
	return p.typeHead(t)
}

// irFieldHead is a field's declaration lines as Derive writes them.
func irFieldHead(p *Printer, f *ir.Node) (head string) {
	defer func() {
		if r := recover(); r != nil {
			head = fmt.Sprintf("<unprintable: %v>", r)
		}
	}()
	g := *f
	g.Doc, g.Annotations = "", nil
	if f.Storage == ir.StorageLazy { // B45: the getter and its slot
		return p.lazyStatic(&g, nil)
	}
	lines := p.field(&g, nil)
	line := lines[len(lines)-1]
	if f.Storage == ir.StorageAccessor {
		var parts []string
		vis := visibilityOf(f.Mods, false)
		if vis != "public" {
			parts = append(parts, vis)
		}
		parts = append(parts, "final "+f.DType+" "+strings.TrimSuffix(dNameOf(f), "_")+"() => "+dNameOf(f)+";")
		return line + "\n" + strings.Join(parts, " ")
	}
	return line
}

// irMethodHead is a function's declaration without its body.
func irMethodHead(p *Printer, m *ir.Node) (head string) {
	defer func() {
		if r := recover(); r != nil {
			head = fmt.Sprintf("<unprintable: %v>", r)
		}
	}()
	g := *m
	g.Annotations = nil
	return p.signature(&g)
}

// CheckDecls compares an emit's derivations with the IR's declarations.
func CheckDecls(result *EmitResult, decls map[string]*irDecl, refused map[string]string) *IRDeclsReport {
	rep := &IRDeclsReport{Schema: "flint.fir-decls-check/1", MissingWhy: map[string]int{},
		Refused: map[string]string{}}
	var typeIDs []string
	for t := range result.Derived {
		typeIDs = append(typeIDs, t)
	}
	sort.Strings(typeIDs)
	seen := map[string]bool{}
	for _, t := range typeIDs {
		d := result.Derived[t]
		rep.Types++
		if why, ok := refused[t]; ok {
			rep.Refused[t] = why
		} else if decls[t] != nil && decls[t].head != "" {
			rep.IRDeclared++
		}
		var elements []string
		for el := range d.DeclRows {
			elements = append(elements, el)
		}
		sort.Strings(elements)
		for _, el := range elements {
			seen[el] = true
			emitRow := d.DeclRows[el]
			rowText := emitRow.Status + " " + strings.Join(emitRow.Rules, ",")
			rep.Rows++
			x := decls[el]
			if x == nil || x.pending != "" || x.row == "" {
				why := "not declared"
				if x != nil && x.pending != "" {
					why = x.pending
				} else if r, ok := refused[strings.SplitN(el, "#", 2)[0]]; ok {
					why = "type refused: " + r
				}
				rep.RowsMissing++
				if d.Heads[el] != "" {
					rep.Heads++
					rep.HeadsMissing++
				}
				rep.MissingWhy[formOf(why)]++
				rep.Differences = append(rep.Differences, IRDeclDifference{Element: el, What: "missing",
					Emit: d.Heads[el], IR: why})
				continue
			}
			if x.row == rowText {
				rep.RowsSame++
			} else {
				rep.RowsDiffer++
				rep.Differences = append(rep.Differences, IRDeclDifference{Element: el, What: "row", Emit: rowText,
					IR: x.row})
			}
			if d.Heads[el] == "" {
				continue
			}
			rep.Heads++
			switch {
			case x.head == d.Heads[el]:
				rep.HeadsSame++
			case strings.Contains(x.head, "ProcessWord") || strings.Contains(x.head, "ProcessSlot"):
				rep.Expected++
				rep.Differences = append(rep.Differences, IRDeclDifference{Element: el, What: "head (decision 4)",
					Emit: d.Heads[el], IR: x.head})
			default:
				rep.HeadsDiffer++
				rep.Differences = append(rep.Differences, IRDeclDifference{Element: el, What: "head",
					Emit: d.Heads[el], IR: x.head})
			}
		}
	}
	rep.Atomic, rep.Pending = map[string]string{}, map[string]int{}
	for el, x := range decls {
		owner, _, _ := strings.Cut(el, "#")
		if _, emitted := result.Derived[headOfNested(result, owner)]; !emitted {
			continue
		}
		if x.atomic != "" {
			rep.Atomic[el] = x.atomic
		}
		if x.pending != "" {
			rep.Pending[formOf(x.pending)]++
		}
		if seen[el] || x.pending != "" || x.row == "" {
			continue
		}
		rep.IRAdded++
	}
	return rep
}

// headOfNested is the top-level type of a (possibly nested) type ID the emit derived.
func headOfNested(result *EmitResult, typeID string) string {
	for t := typeID; t != ""; t = headPart(t) {
		if _, ok := result.Derived[t]; ok {
			return t
		}
		if !strings.Contains(t, ".") {
			break
		}
	}
	return typeID
}

// formOf is a refusal reason's form, its words before the first detail.
func formOf(why string) string {
	for _, cut := range []string{": ", " (", " %"} {
		if i := strings.Index(why, cut); i > 0 {
			why = why[:i]
		}
	}
	for _, prefix := range []string{"type ", "base ", "raw generic type ", "overrides "} {
		if strings.HasPrefix(why, prefix) {
			words := strings.Fields(why)
			if len(words) > 2 {
				return prefix + "X " + strings.Join(words[len(strings.Fields(prefix))+1:], " ")
			}
		}
	}
	return why
}

// WriteDeclsCheck runs the declaration passes on an emit's final batch and writes the superset report.
func (p *Porter) WriteDeclsCheck(jtreeDir, path string) (*IRDeclsReport, *ir.State, error) {
	if p.LastEmit == nil {
		return nil, nil, fmt.Errorf("no emit to compare")
	}
	// the batch is every type an attempt derived: a type the compile check dropped keeps its R1 prediction, so its
	// users' declarations spell it as they did when it derived
	batch := p.U.Batch
	union := map[string]bool{}
	for t := range batch {
		union[t] = true
	}
	for t, item := range p.DerivedItem {
		union[t] = true
		for _, c := range item.Descendants() {
			union[c.Type] = true
		}
	}
	p.U.Batch = union
	st, err := DeclareCorpus(p.U.Root, jtreeDir, NewPorterInputs(p, p.LastEmit))
	p.U.Batch = batch
	if err != nil {
		return nil, nil, err
	}
	rep := CheckDecls(p.LastEmit, IRDeclarations(st, p.U.Root), st.Declared.Refused)
	data, err := json.MarshalIndent(rep, "", " ")
	if err != nil {
		return nil, nil, err
	}
	return rep, st, os.WriteFile(path, append(data, '\n'), 0o644)
}
