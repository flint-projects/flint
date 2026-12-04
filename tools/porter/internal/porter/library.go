// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"runtime/debug"
	"sort"
	"strings"
	"unicode/utf16"

	"flint/tools/porter/internal/ir"
	"flint/tools/porter/internal/py"
	"flint/tools/porter/internal/tables"
)

// The whole-library compile (ADR-038): every type of the jtree corpus (javac's typed trees of the in-scope OpenJDK
// packages) is declared by the compiler itself and printed into a parallel tree. Nothing here reads a mapping row, a
// port plan, a port:hand block or a hand-written D type of the library: names and signatures come from javac and the
// rulebook, the D facts of a base from the compiler's own declarations of the previous round, callee facts from its
// declarations of the whole library, and JDK internals only from api/port-plan/engine-bindings.json. A body the IR
// passes can't lower becomes a stub that throws UnsupportedOperationException("compiler: <refusal>"), so the tree
// builds and every refusal is counted (library_census.go). The emit path (Porter.Emit) and every committed region are
// untouched: this mode writes only into its own output tree.

// LibraryOptions select one whole-library compile.
type LibraryOptions struct {
	JTree   string // the jtree corpus directory
	Out     string // the parallel tree's directory
	Prefix  string // the D module prefix of the compiled tree (flint.jdk until cutover, then flint)
	Project string // the upstream project (openjdk)
	Census  string // the census JSON path ("" : <Out>/census.json)
	Rounds  int    // the most declaration rounds (base facts and refusals settle across rounds)
	Log     func(string)
	// NoValidate turns G9's refusing rules off (--validate off): the tree the surprises metric classifies against the
	// validated tree's findings (tools/compile_library.py surprises).
	NoValidate bool
	// Oracle, when set, is a census whose build section names the modules that type-check: every compiled body of
	// those is replayed against Temurin on DMD and LDC (library_oracle.go), and the census keeps that build section.
	Oracle        string
	OracleScratch string
	// Quarantine, when set, is a census whose build section names the modules the D compilers reject (the
	// analysis's surprises, G9's): their types are refused from the first round, so the rest of the tree builds and
	// the oracle can link it. The census then says so; the surprise count stays the unquarantined run's.
	Quarantine string
	// BuildInit runs build-time class initialization (buildinit: the simulator and Temurin) and emits the statics it
	// proves as static data (S1, S2).
	BuildInit bool
	Jobs      int
	// O4 runs ADR-037 Phase C's O4 on the lowered tree (F1's ()-templates, E1's engine split): "" off, "corpus" with
	// CorpusInstances' over-approximation, or a G2 analysis report (flint-porter analysis --report) whose unreachable
	// methods make State.Instances (ir.ReachableInstances).
	O4 string
}

// languageTypes are the Java types the type map spells itself, so the compiler never declares them: they are D's own
// (string, Nullable!int, Any, druntime's Throwable and Exception) or a plan choice (Class).
func languageType(id string) string {
	row := tables.Type(id)
	if row == nil {
		return ""
	}
	switch {
	case row.Druntime != "":
		return "druntime's " + row.Druntime + " (R8)"
	case row.Refuse != "":
		return row.Refuse
	case row.Arity > 0, id == "java.lang.Object", boxedClass[id]:
		// List, Set, Collection, Map, Optional: library types the compiler declares; Object and the boxes are
		// compiled classes too (ADR-038 decision 2, R5 and R23 for compiled code)
		return ""
	case row.D != "":
		return "the rulebook's " + row.D + " (" + strings.Join(row.Rules, ",") + ")"
	}
	return ""
}

// libType is one Java type of the corpus.
type libType struct {
	id      string // canonical ID
	binary  string // binary name
	node    *ir.Node
	unit    *ir.Unit
	outer   *libType
	d       string // its D symbol in the compiled tree
	module  string // its unit's D module (top-level types)
	lang    string // a language type's reason (never declared)
	refused string // why the compiler refuses it (sticky across rounds)
	dname   string // its D name (R13: a member type of a generic type is <Outer><Name>)
	hoisted bool   // R13: a member type of a generic type, printed at module level beside it
}

// base is the type a spelling of lt starts from: its nearest top-level or hoisted ancestor (itself included).
func (lt *libType) base() *libType {
	t := lt
	for t.outer != nil && !t.hoisted {
		t = t.outer
	}
	return t
}

// top is lt's top-level type.
func (lt *libType) top() *libType {
	t := lt
	for t.outer != nil {
		t = t.outer
	}
	return t
}

// library is one whole-library compile.
type library struct {
	throwableRoots map[*ir.Node]bool // CL62's throwable classes over druntime's (their cause and suppression)
	sources        map[string]string // unit source path -> its Java text (licence, Javadoc)
	docs           map[string]string // element -> its Javadoc comment (C5)
	cutOver        map[string]bool   // policy/compiled-packages.json's Java types: their modules take the hand names (C7)
	fillRoots      map[*ir.Node]bool // CL61's throwable classes over druntime's
	topLevel       map[string]bool   // the D names of the top-level types it declares (declaresTopLevel)
	root           string
	u              *Universe
	opts           LibraryOptions
	base           *ir.State // load and world, never lowered
	types          map[string]*libType
	order          []string // type IDs, units in name order, outer types first
	// facts are the previous round's base facts of each declared type, by type ID
	facts map[string]*ir.BaseFacts
	// unclean are the corpus units javac didn't attribute cleanly (not loaded)
	unclean []string
	// final is the last round's declared state
	final    *ir.State
	modules  map[string]string // D module -> its source path in the repository (engine bindings)
	stubs    map[*ir.Node]string
	calls    *libCalls
	census   *LibraryCensus
	analysis *analysis
	// folded are the classes whose instance initializers CL57 moved into their constructors
	folded []string
	// stubLater are bodies the analysis refused before lowering (CL2c)
	stubLater [][2]*ir.Node
	// byDName is the first declared library type of each D name (libTypeNamed)
	byDName map[string]*libType
	// widened are the methods (by symbol) whose D result CL2c changed from Java's (CL31)
	widened map[string]bool
	// lazy are the B45 lazy statics, by field symbol
	lazy       map[string]bool
	lazyThrows map[string]bool // CL72: B45 lazy statics whose getter may throw
	// runtime are the classes initialized at run time (CL75), by canonical type ID
	runtime map[string]*runtimeClass
	// valueArgs are each template's type parameters an instance binds to a value type (CL42)
	valueArgs map[*libType]map[string]bool
	// bounds are the Java bounds of the class checkOverrides is on, by type parameter (CL2c's covariance)
	bounds map[string]string
	// snapshots are each module's build-time initialization forms (library_bti.go), bti the census section
	snapshots map[string]*libSnapshot
	bti       *BTIReport
	// adapters are the interfaces whose R3 adapter a lambda or local class extends (library_adapter.go, CL56)
	adapters adapterSet
}

func (l *library) log(format string, args ...any) {
	if l.opts.Log != nil {
		l.opts.Log(fmt.Sprintf(format, args...))
	}
}

// CompileLibrary runs the whole-library compile and writes the tree and its census.
func CompileLibrary(root, cache string, opts LibraryOptions) (*LibraryCensus, error) {
	if opts.Prefix == "" {
		opts.Prefix = "flint.jdk"
	}
	if opts.Project == "" {
		opts.Project = "openjdk"
	}
	if opts.Rounds == 0 {
		opts.Rounds = 12
	}
	if opts.Census == "" {
		opts.Census = filepath.Join(opts.Out, "census.json")
	}
	debug.SetGCPercent(50) // the rounds copy the corpus: keep the peak near the live set
	l := &library{root: root, u: NewUniverse(root, cache), opts: opts, types: map[string]*libType{},
		facts: map[string]*ir.BaseFacts{}, stubs: map[*ir.Node]string{}}
	if err := l.load(); err != nil {
		return nil, err
	}
	if err := l.loadCutOver(); err != nil {
		return nil, err
	}
	l.index()
	for _, q := range strings.Split(opts.Quarantine, ",") {
		if q == "" {
			continue
		}
		if err := l.quarantine(q); err != nil {
			return nil, err
		}
	}
	if err := l.declare(); err != nil {
		return nil, err
	}
	l.analysis = &analysis{l: l, findings: map[string]*AnalysisFinding{}}
	for _, sym := range l.folded {
		l.analysis.note("CL57", sym)
	}
	if opts.BuildInit {
		if err := l.buildInit(); err != nil {
			return nil, err
		}
	}
	l.calls = newLibCalls(l, l.final)
	l.log("%d statics folded to constants with the library's call facts (M6, CL77)", l.libraryConstants())
	l.runtimeInit()
	l.census = newCensus(l)
	l.analyzeDecls()
	l.lower()
	if opts.O4 != "" {
		if err := l.runO4(); err != nil {
			return nil, err
		}
	}
	if l.validating() {
		l.widenProtected()
	}
	l.ctorDelegation()
	l.dropMandated()
	l.hoist()
	l.visibleHeads()
	l.lazySignatures()
	l.lazyFloatStrings()
	l.javaThreadFactory()
	l.javaClassNames()
	var previous map[string]json.RawMessage
	if opts.Oracle != "" {
		data, err := os.ReadFile(opts.Oracle)
		if err != nil {
			return nil, err
		}
		if err := json.Unmarshal(data, &previous); err != nil {
			return nil, err
		}
		l.census.Build, l.census.Sizes = previous["build"], previous["sizes"]
	}
	if err := l.write(); err != nil {
		return nil, err
	}
	if opts.Oracle != "" {
		debug.FreeOSMemory() // the JVMs and compilers that follow need the room
		res := l.runOracle(LibraryOracleOptions{Clean: cleanModules(previous["build"], l.census.Modules.List),
			Scratch: opts.OracleScratch, Jobs: opts.Jobs, Compiler: compilerBinaries(root)})
		if err := l.writeOracle(res); err != nil {
			return nil, err
		}
		summary := *res
		summary.Results = nil
		raw, _ := json.Marshal(summary)
		l.census.Oracle = raw
		if err := l.census.write(l.opts.Census, filepath.Join(l.opts.Out, "summary.md")); err != nil {
			return nil, err
		}
	}
	return l.census, nil
}

// load reads the corpus (the units javac attributed cleanly) and runs load and world. The world's mapping statuses are
// cleared: a hand-written row is never a compiled type's callee.
func (l *library) load() error {
	all, err := ir.ReadJTreeDir(l.opts.JTree)
	if err != nil {
		return err
	}
	var trees []ir.JTreeInput
	for _, t := range all {
		if t.Unit.Clean() {
			trees = append(trees, t)
		} else {
			l.unclean = append(l.unclean, t.Unit.Source)
		}
	}
	sort.Strings(l.unclean)
	st := &ir.State{JTree: trees, API: filepath.Join(l.root, "api")}
	if _, err := ir.Default().Run(st, ir.Options{Passes: []string{ir.LoadName, ir.WorldName},
		Initial: []string{"jtree"}}); err != nil {
		return err
	}
	l.log("%d Java enums declared as classes (R15/R18 for compiled code)", l.enumsAsClasses(st.Corpus))
	l.log("%d classes run their instance initializers in their constructors (CL57)", l.foldInitializers(st.Corpus))
	for _, s := range st.Corpus.World.Symbols {
		if s.Status == ir.StatusMapped {
			s.Status, s.D = ir.StatusUnmapped, ""
		}
	}
	l.base = st
	l.log("loaded %d units (%d not clean), %d world symbols", len(st.Corpus.Units), len(l.unclean),
		len(st.Corpus.World.Symbols))
	return nil
}

// leafModule is a top-level type's leaf module in the compiled tree (jdk-port.md rule 1 under the tree's prefix).
func (l *library) leafModule(pkg, name string) string {
	parts := strings.Split(l.opts.Prefix, ".")
	for _, p := range strings.Split(pkg, ".") {
		parts = append(parts, DName(p))
	}
	return strings.Join(append(parts, DName(strings.ToLower(name))), ".")
}

// HandModulePrefix is the hand library's module prefix, which a cut-over type's module takes (C7).
const HandModulePrefix = "flint"

// index names every type of the corpus (top-level and member types; local and anonymous classes stay in their
// bodies) and gives each its D symbol.
func (l *library) index() {
	packages := map[string]bool{}
	var visit func(u *ir.Unit, t *ir.Node, outer *libType)
	visit = func(u *ir.Unit, t *ir.Node, outer *libType) {
		binary := strings.TrimPrefix(t.Sym, "T:")
		lt := &libType{id: libCanonical(binary), binary: binary, node: t, unit: u, outer: outer,
			lang: languageType(libCanonical(binary))}
		if outer == nil {
			lt.module = l.leafModule(u.Package, lastPart(lt.id))
			if l.cutOver[lt.id] {
				// C7 (ADR-038 rule 6, Q1): a cut-over type takes the hand module's name, flint.<package>.<leaf>, so
				// its users change no imports; the rest of the tree keeps the parallel prefix
				lt.module = HandModulePrefix + strings.TrimPrefix(lt.module, l.opts.Prefix)
			}
		}
		l.types[lt.id] = lt
		l.order = append(l.order, lt.id)
		for _, m := range t.Members {
			if m.K == "Type" && m.Nesting != "local" && m.Nesting != "anonymous" {
				visit(u, m, lt)
			}
		}
	}
	for _, u := range l.base.Corpus.Units {
		for _, d := range u.Decls {
			if d.K == "Type" {
				visit(u, d, nil)
			}
		}
		parts := strings.Split(u.Package, ".")
		for i := range parts {
			packages[l.leafModule(strings.Join(parts[:i+1], "."), "")] = true
		}
	}
	// a leaf module named like a package of the tree takes R19's underscore
	for _, id := range l.order {
		lt := l.types[id]
		if lt.outer == nil && packages[lt.module+"."] {
			lt.module += "_"
		}
	}
	// D names and symbols, outer types first (R13: a member type of a generic type is hoisted to module level as
	// <Outer><Name>; any other member type is declared inside its outer type)
	for _, id := range l.order {
		lt := l.types[id]
		switch {
		case lt.outer == nil:
			lt.dname = reservedName(lastPart(lt.id))
			lt.d = lt.module + "." + lt.dname
		case len(lt.outer.node.TypeParams) > 0:
			lt.dname, lt.hoisted = lt.outer.dname+DName(lastPart(lt.id)), true
			lt.d = lt.top().module + "." + lt.dname
		default:
			lt.dname = DName(lastPart(lt.id))
			lt.d = lt.outer.d + "." + lt.dname
		}
	}
	for _, id := range l.order {
		if lt := l.types[id]; lt.lang != "" {
			lt.refused = "a language type the rulebook spells: " + lt.lang
		}
	}
}

// ---- declaration rounds ----

// declare runs the declaration passes in rounds over a fresh copy of the corpus. A round's inputs are the previous
// round's base facts (the compiler's own declarations: R8's Throwable constructors, R26's base signatures, R3's
// Defaults, overload aliases) and the types it refused for good (a Java enum, record or annotation; a refused base),
// which later rounds no longer spell. It stops when a round repeats the previous one's refusals and facts.
func (l *library) declare() error {
	prev := ""
	for round := 1; round <= l.opts.Rounds; round++ {
		st, err := l.round()
		if err != nil {
			return err
		}
		l.final = st
		changed := false
		for id, why := range st.Declared.Refused {
			lt := l.types[id]
			if lt == nil || lt.refused != "" || factDependent(why) {
				continue
			}
			lt.refused = why
			changed = true
		}
		// a member type of a refused type has no declaration either
		for _, id := range l.order {
			lt := l.types[id]
			if lt.refused == "" && lt.outer != nil && lt.outer.refused != "" {
				lt.refused = "its outer type " + lt.outer.id + " is refused"
				changed = true
			}
		}
		l.facts = l.collectFacts(st)
		digest := l.factsDigest()
		declared := 0
		for _, id := range l.order {
			if l.types[id].node != nil && l.declaredNode(st, id) != nil {
				declared++
			}
		}
		l.log("round %d: %d types declared, %d refused", round, declared, len(st.Declared.Refused))
		if !changed && digest == prev {
			// settled: a type still refused for want of base facts is refused for good, and its users re-spell
			for id := range st.Declared.Refused {
				if lt := l.types[id]; lt != nil && lt.refused == "" {
					lt.refused = st.Declared.Refused[id]
					changed = true
				}
			}
			if !changed {
				return nil
			}
		}
		prev = digest
	}
	l.log("declaration rounds did not settle in %d rounds", l.opts.Rounds)
	return nil
}

// factDependent reports a refusal that a later round's base facts may lift.
func factDependent(why string) bool {
	return strings.Contains(why, "D base constructors are unknown")
}

// round is one run of the declaration passes over a fresh copy of the loaded corpus.
func (l *library) round() (*ir.State, error) {
	c := &ir.Corpus{Header: l.base.Corpus.Header, World: l.base.Corpus.World}
	c.Header.Passes = append([]ir.PassStamp(nil), l.base.Corpus.Header.Passes...)
	for _, u := range l.base.Corpus.Units {
		cu := *u
		cu.Decls = make([]*ir.Node, len(u.Decls))
		for i, d := range u.Decls {
			cu.Decls[i] = ir.CopyNode(d)
		}
		c.Units = append(c.Units, &cu)
	}
	st := &ir.State{Corpus: c, Inputs: &libraryInputs{l: l, cache: map[string]*ir.TypeInfo{}}}
	_, err := ir.Default().Run(st, ir.Options{Passes: []string{ir.SelectName, ir.PlaceName, ir.TypesName,
		ir.MembersName, ir.ConstantsName}, Initial: []string{"jtree", "fir", "world"}})
	return st, err
}

// declaredNode is a type's Type node in a declared corpus, when the passes declared it.
func (l *library) declaredNode(st *ir.State, id string) *ir.Node {
	n := l.nodeIn(st, id)
	if n == nil || n.DKind == "" {
		return nil
	}
	return n
}

// nodeIn finds a type's node in a corpus copy by symbol.
func (l *library) nodeIn(st *ir.State, id string) *ir.Node {
	lt := l.types[id]
	if lt == nil {
		return nil
	}
	var found *ir.Node
	var visit func(t *ir.Node)
	visit = func(t *ir.Node) {
		if found != nil {
			return
		}
		if t.Sym == lt.node.Sym {
			found = t
			return
		}
		for _, m := range t.Members {
			if m.K == "Type" {
				visit(m)
			}
		}
	}
	for _, u := range st.Corpus.Units {
		if u.Name != lt.unit.Name {
			continue
		}
		for _, d := range u.Decls {
			if d.K == "Type" {
				visit(d)
			}
		}
	}
	return found
}

// declaredIndex maps every declared type's D symbol to its node and unit in a declared corpus, nested ones included.
func declaredIndex(st *ir.State, symbol func(u *ir.Unit, path []*ir.Node) string) *IRFacts {
	f := &IRFacts{types: map[string]*ir.Node{}, units: map[string]*ir.Unit{}}
	var visit func(u *ir.Unit, path []*ir.Node)
	visit = func(u *ir.Unit, path []*ir.Node) {
		t := path[len(path)-1]
		if t.DKind == "" {
			return
		}
		s := symbol(u, path)
		f.types[s], f.units[s] = t, u
		for _, m := range t.Members {
			if m.K == "Type" {
				visit(u, append(append([]*ir.Node(nil), path...), m))
			}
		}
	}
	for _, u := range st.Corpus.Units {
		for _, d := range u.Decls {
			if d.K == "Type" {
				visit(u, []*ir.Node{d})
			}
		}
	}
	return f
}

// collectFacts reads each declared type's base facts off a declared corpus (AssembleFacts over the IR's facts).
func (l *library) collectFacts(st *ir.State) map[string]*ir.BaseFacts {
	idx := declaredIndex(st, func(_ *ir.Unit, path []*ir.Node) string {
		return l.types[libCanonical(strings.TrimPrefix(path[len(path)-1].Sym, "T:"))].d
	})
	lookup := func(symbol string) (DFacts, bool) {
		t, ok := idx.types[plainSymbol(symbol)]
		if !ok {
			return DFacts{}, false
		}
		return idx.of(idx.units[plainSymbol(symbol)], t), true
	}
	out := map[string]*ir.BaseFacts{}
	for _, id := range l.order {
		lt := l.types[id]
		if lt.lang != "" {
			continue
		}
		base := ""
		if lt.node.JavaKind != "interface" {
			if sup := l.typeOfSig(lt.node.Super); sup != nil && sup.lang == "" {
				base = sup.d
			}
		}
		var implemented []string
		for _, i := range lt.node.Interfaces {
			if it := l.typeOfSig(i); it != nil && it.lang == "" {
				implemented = append(implemented, it.d)
			}
		}
		if base == "" && len(implemented) == 0 {
			continue
		}
		f := AssembleFacts(base, implemented, lookup)
		if base == "" {
			f.Overloads = nil // Java's Object, or druntime's base: R8 knows its constructors
		}
		out[id] = baseFactsOf(f)
	}
	return out
}

// baseFactsOf is a Facts as the declaration passes read it.
func baseFactsOf(f Facts) *ir.BaseFacts {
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

// factsDigest is a digest of every type's base facts and refusal (a round's fixpoint test).
func (l *library) factsDigest() string {
	h := sha256.New()
	for _, id := range l.order {
		lt := l.types[id]
		fmt.Fprintf(h, "%s\x00%s\x00", id, lt.refused)
		if f := l.facts[id]; f != nil {
			fmt.Fprintf(h, "%v\x00%v\x00%v\x00", f.Overloads, f.Members, f.DDefaults)
			for _, k := range sortedKeysOf(sigKeys(f.Methods)) {
				fmt.Fprintf(h, "%s=%v\x00", k, f.Methods[k])
			}
		}
	}
	return hex.EncodeToString(h.Sum(nil))
}

func sigKeys(m map[string][]ir.DSig) map[string][]string {
	out := map[string][]string{}
	for k := range m {
		out[k] = nil
	}
	return out
}

// typeOfSig is the corpus type a class type signature names (nil for Object, a type variable or a world type).
func (l *library) typeOfSig(sig string) *libType {
	if !strings.HasPrefix(sig, "L") {
		return nil
	}
	name := strings.TrimPrefix(sig, "L")
	if i := strings.IndexAny(name, "<;"); i >= 0 {
		name = name[:i]
	}
	return l.types[libCanonical(strings.ReplaceAll(name, "/", "."))]
}

// ---- the declaration inputs ----

// libraryInputs are ir.DeclInputs from the corpus itself.
type libraryInputs struct {
	l     *library
	cache map[string]*ir.TypeInfo
	names map[string]map[string]string // top-level type ID -> the simple names its module binds (CL18)
}

// Bind is CL18: each module binds a simple name to one symbol, its own types' names first.
func (in *libraryInputs) Bind(self, name, symbol string) bool {
	lt := in.l.types[self]
	if lt == nil {
		return true
	}
	top := lt.top()
	if in.names == nil {
		in.names = map[string]map[string]string{}
	}
	names := in.names[top.id]
	if names == nil {
		names = map[string]string{}
		for _, id := range in.l.order {
			if t := in.l.types[id]; t.top() == top {
				if t.outer == nil || t.hoisted {
					names[t.dname] = t.d
				} else if _, ok := names[t.dname]; !ok {
					names[t.dname] = t.d
				}
			}
		}
		for _, entry := range tables.RulebookImports() {
			if in.l.declaresTopLevel(entry[0]) {
				// the compiled library's own type (java.util's List, Map, ...), not the rulebook's: reserving the name
				// would spell every use through its module, and DMD's IFTI can't deduce a type parameter through a
				// package-qualified template (InMemoryCookieStore#addIndex's Map!(T, ...))
				continue
			}
			if _, ok := names[entry[0]]; !ok {
				names[entry[0]] = entry[1] + "." + entry[0]
			}
		}
		in.names[top.id] = names
	}
	if have, ok := names[name]; ok {
		if have == symbol {
			return true
		}
		if t := in.l.types[self]; t != nil && strings.HasPrefix(symbol, have+".") {
			return true
		}
		in.l.noteBind(name, symbol)
		return false
	}
	names[name] = symbol
	return true
}

func (in *libraryInputs) Emit() bool { return true }

// Source is the declaration's Javadoc as its doc comment (C5, Q6: the compiler writes the doc comments); nothing else of
// emit mode's source facts.
func (in *libraryInputs) Source(element string) *ir.SourceInfo {
	if doc := in.l.javadoc(element); doc != "" {
		if text := ddocText(&doc); text != "" {
			return &ir.SourceInfo{Doc: text}
		}
	}
	return nil
}
func (in *libraryInputs) Hand(string) *ir.HandInfo { return nil }

// ThrowableChain reports whether a compiled class between a throwable type and druntime's root declares the Java
// method sig (R8): druntime's Throwable and Exception declare none of Java's Throwable methods, so a method only
// Java's Throwable declares (fillInStackTrace, getMessage) overrides nothing in D.
func (in *libraryInputs) ThrowableChain(id, sig string) (bool, bool) {
	lt := in.l.types[id]
	if lt == nil || !in.l.throwable(lt) {
		return false, false
	}
	for t, n := in.l.typeOfSig(lt.node.Super), 0; t != nil && n < 32; t, n = in.l.typeOfSig(t.node.Super), n+1 {
		if t.lang != "" {
			return false, true
		}
		for _, m := range t.node.Members {
			if m.K == "Method" && strings.HasSuffix(m.Element, "#"+sig) {
				return true, true
			}
		}
	}
	return false, false
}

// Library marks the inputs of the whole-library compile: the type map's library types (List, Set, Collection, Map,
// Optional) yield to the compiler's own declarations.
func (in *libraryInputs) Library() bool { return true }

func (in *libraryInputs) Facts(java string) *ir.BaseFacts { return in.l.facts[java] }

func (in *libraryInputs) Type(java string) *ir.TypeInfo {
	if info, ok := in.cache[java]; ok {
		return info
	}
	info := in.typeInfo(java)
	in.cache[java] = info
	return info
}

func (in *libraryInputs) typeInfo(java string) *ir.TypeInfo {
	l := in.l
	lt := l.types[java]
	if row := tables.EngineType(java); row != nil && lt == nil {
		// M3: a JDK-internal type as the tree runtime's type (InternalLock under useMonitors)
		return &ir.TypeInfo{D: l.runtimePrefix() + "." + row.Module + "." + row.D, Kind: "final class", JDK: true,
			Arity: []int{0, 0}}
	}
	if lt == nil || lt.lang != "" {
		return nil
	}
	if lt.refused != "" {
		return &ir.TypeInfo{Excluded: "refused by the compiler: " + lt.refused}
	}
	t := lt.node
	info := &ir.TypeInfo{D: lt.d, Predicted: true, JDK: lt.outer == nil}
	switch {
	case t.JavaKind == "interface":
		info.Kind = "interface"
	case hasWord(t.Mods, "final"):
		info.Kind = "final class"
	default:
		info.Kind = "class"
	}
	for _, tp := range t.TypeParams {
		p := ir.TypeParamInfo{Name: tp.Name}
		if len(tp.Bounds) > 0 {
			b := tp.Bounds[0]
			if strings.HasPrefix(b, "L") {
				name := strings.TrimSuffix(strings.TrimPrefix(b, "L"), ";")
				generic := strings.Contains(name, "<")
				if i := strings.Index(name, "<"); i >= 0 {
					name = name[:i]
				}
				p.Bound = libCanonical(strings.ReplaceAll(name, "/", "."))
				if generic {
					p.Bound += "<>"
				}
				if p.Bound == "java.lang.Object" {
					p.Bound = ""
				}
			}
		}
		info.Params = append(info.Params, p)
	}
	n := len(t.TypeParams)
	info.Arity = []int{n, n}
	info.Throwable = l.throwable(lt)
	if sup := l.typeOfSig(t.Super); sup != nil && t.JavaKind != "interface" {
		info.Parent = sup.id
	} else if t.Super != "" && t.Super != "Ljava/lang/Object;" && strings.HasPrefix(t.Super, "L") {
		name := strings.TrimSuffix(strings.TrimPrefix(t.Super, "L"), ";")
		if i := strings.Index(name, "<"); i >= 0 {
			name = name[:i]
		}
		info.Parent = libCanonical(strings.ReplaceAll(name, "/", "."))
	}
	for _, m := range t.Members {
		if m.K == "Method" && hasWord(m.Mods, "default") {
			info.DefaultMethods = true
		}
	}
	info.Plan = &ir.PlanInfo{Kind: info.Kind, Default: true, State: "compiled"}
	return info
}

// throwable reports whether a type's superclass chain reaches java.lang.Throwable.
func (l *library) throwable(lt *libType) bool {
	for t, n := lt, 0; t != nil && n < 32; n++ {
		if t.id == "java.lang.Throwable" {
			return true
		}
		if t.node.JavaKind == "interface" {
			return false
		}
		t = l.typeOfSig(t.node.Super)
	}
	return false
}

// Overrides reports whether a superclass in the corpus declares the same non-private instance method: the same
// element signature, or the same name and erased descriptor.
func (in *libraryInputs) Overrides(java, sig string) bool {
	l := in.l
	lt := l.types[java]
	if lt == nil {
		return false
	}
	var desc string
	for _, m := range lt.node.Members {
		if m.K == "Method" && m.Element == java+"#"+sig {
			desc = methodNameDesc(m.Sym)
		}
	}
	for t, n := l.typeOfSig(lt.node.Super), 0; t != nil && n < 32; n++ {
		for _, m := range t.node.Members {
			if m.K != "Method" || m.Role != "method" || hasWord(m.Mods, "private") || hasWord(m.Mods, "static") {
				continue
			}
			_, s, _ := strings.Cut(m.Element, "#")
			if s == sig || (desc != "" && methodNameDesc(m.Sym) == desc) {
				return true
			}
		}
		if t.node.JavaKind == "interface" {
			break
		}
		t = l.typeOfSig(t.node.Super)
	}
	return false
}

// methodNameDesc is a method symbol's name and parameter descriptor ("put(Ljava/lang/Object;)").
func methodNameDesc(sym string) string {
	s := strings.TrimPrefix(sym, "M:")
	paren := strings.IndexByte(s, '(')
	if paren < 0 {
		return ""
	}
	dot := strings.LastIndexByte(s[:paren], '.')
	end := strings.IndexByte(s[paren:], ')')
	if end < 0 {
		return ""
	}
	return s[dot+1 : paren+end+1]
}

// ---- reading the source licence ----

func (l *library) licence(u *ir.Unit) string {
	java := l.sourceText(u)
	if java == "" {
		return ""
	}
	return LicenceHeader(java)
}

// sourceText is a unit's Java source: under the API cache, or a generated source jtree_corpus.py extracted from the
// JDK's src.zip (<release>/src/<module>/gensrc/classes/<path> is .flint/jdk-gensrc/<release>/<module>/<path>).
func (l *library) sourceText(u *ir.Unit) string {
	if text, ok := l.sources[u.Source]; ok {
		return text
	}
	path := filepath.Join(l.u.Cache, u.Source)
	if parts := strings.SplitN(u.Source, "/", 6); len(parts) == 6 && parts[1] == "src" && parts[3] == "gensrc" {
		path = filepath.Join(l.root, ".flint", "jdk-gensrc", parts[0], parts[2], strings.TrimPrefix(parts[5], "classes/"))
	}
	text, err := py.ReadText(path)
	if err != nil {
		text = ""
	}
	if l.sources == nil {
		l.sources = map[string]string{}
	}
	l.sources[u.Source] = text
	return text
}

// javadoc is the Javadoc comment (/** ... */) right before a type, method or field of the corpus, by element.
func (l *library) javadoc(element string) string {
	if l.docs == nil {
		l.docs = map[string]string{}
		for _, u := range l.base.Corpus.Units {
			text := l.sourceText(u)
			if text == "" {
				continue
			}
			units := utf16.Encode([]rune(text)) // javac's positions count UTF-16 units
			for _, d := range u.Decls {
				ir.Walk(d, "", func(_ string, n *ir.Node) bool {
					if (n.K == "Type" || n.K == "Method" || n.K == "Field") && n.Element != "" && len(n.P) == 2 {
						if doc := javadocBefore(units, n.P[0]); doc != "" {
							l.docs[n.Element] = doc
						}
					}
					return n.K != "Method" && n.K != "Field" // no local classes' members
				})
			}
		}
	}
	return l.docs[element]
}

// javadocBefore is the /** ... */ comment that ends right before a position (only whitespace between), or "".
func javadocBefore(units []uint16, at int) string {
	i := at
	if i > len(units) {
		return ""
	}
	for i > 0 && (units[i-1] == ' ' || units[i-1] == '\t' || units[i-1] == '\n' || units[i-1] == '\r') {
		i--
	}
	if i < 2 || units[i-1] != '/' || units[i-2] != '*' {
		return ""
	}
	for j := i - 3; j >= 1; j-- {
		if units[j] == '*' && units[j-1] == '/' {
			if j+1 < i-2 && units[j+1] == '*' {
				return string(utf16.Decode(units[j-1 : i]))
			}
			return "" // a plain /* comment
		}
	}
	return ""
}

// writeFile writes a file, creating its directory.
func writeLibFile(path, text string) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	if strings.HasSuffix(path, ".d") && strings.Contains(text, strings.TrimSpace(Marker)) {
		text = RedigestRegions(text) // C12: the region digests the porter gate computes from the final text
	}
	return os.WriteFile(path, []byte(text), 0o644)
}

// LibraryMain is `flint-porter compile-library`.
//
//	flint-porter compile-library --jtree DIR --out DIR [--cache C] [--project openjdk] [--prefix flint.jdk]
//	                             [--census FILE] [--rounds N]
func LibraryMain(args []string, root string, stdout, stderr io.Writer) int {
	opts := LibraryOptions{}
	cache := filepath.Join(os.Getenv("HOME"), ".flint", "cache", "api")
	for i := 0; i < len(args); i++ {
		name, value, inline := strings.Cut(args[i], "=")
		if !inline {
			if i+1 >= len(args) {
				fmt.Fprintf(stderr, "flint-porter compile-library: %s expects a value\n", name)
				return 2
			}
			i++
			value = args[i]
		}
		switch name {
		case "--jtree":
			opts.JTree = value
		case "--out":
			opts.Out = value
		case "--cache":
			cache = value
		case "--project":
			opts.Project = value
		case "--prefix":
			opts.Prefix = value
		case "--census":
			opts.Census = value
		case "--rounds":
			fmt.Sscan(value, &opts.Rounds)
		case "--validate":
			if value != "on" && value != "off" {
				fmt.Fprintf(stderr, "flint-porter compile-library: --validate takes on or off\n")
				return 2
			}
			opts.NoValidate = value == "off"
		case "--oracle":
			opts.Oracle = value
		case "--quarantine":
			opts.Quarantine = value
		case "--build-init":
			opts.BuildInit = value != "false"
		case "--oracle-scratch":
			opts.OracleScratch = value
		case "--jobs":
			fmt.Sscan(value, &opts.Jobs)
		case "--o4":
			opts.O4 = value
		default:
			fmt.Fprintf(stderr, "flint-porter compile-library: unknown argument %s\n", name)
			return 2
		}
	}
	if opts.Oracle != "" && opts.OracleScratch == "" {
		opts.OracleScratch = filepath.Join(filepath.Dir(opts.Out), "oracle")
	}
	if opts.JTree == "" || opts.Out == "" {
		fmt.Fprintln(stderr, "usage: flint-porter compile-library --jtree DIR --out DIR [--cache C] [--project P] "+
			"[--prefix flint.jdk] [--census FILE] [--rounds N] [--validate on|off]")
		return 2
	}
	var qs []string
	for _, q := range strings.Split(opts.Quarantine, ",") {
		if abs, err := filepath.Abs(q); err == nil && q != "" {
			qs = append(qs, abs)
		}
	}
	opts.Quarantine = strings.Join(qs, ",")
	if opts.O4 != "" && opts.O4 != "corpus" {
		if abs, err := filepath.Abs(opts.O4); err == nil {
			opts.O4 = abs
		}
	}
	for _, path := range []*string{&opts.JTree, &opts.Out, &opts.Census, &opts.Oracle, &opts.OracleScratch} {
		if *path != "" {
			if abs, err := filepath.Abs(*path); err == nil {
				*path = abs // the oracle's JVMs and runners run in directories of their own
			}
		}
	}
	opts.Log = func(s string) { fmt.Fprintln(stderr, "compile-library:", s) }
	c, err := CompileLibrary(root, cache, opts)
	if err != nil {
		fmt.Fprintln(stderr, "error:", err)
		return 1
	}
	fmt.Fprint(stdout, c.Summary())
	return 0
}

// libCanonical is a binary type name's canonical spelling.
func libCanonical(binary string) string { return strings.ReplaceAll(binary, "$", ".") }

// hasWord reports whether a list holds a word.
func hasWord(list []string, w string) bool {
	for _, x := range list {
		if x == w {
			return true
		}
	}
	return false
}

// reservedName is a top-level type's D name: druntime's object.d reserves its classes' names (Error), which take
// R19's underscore as the hand port's Error_ does.
func reservedName(name string) string {
	switch name {
	case "Object", "Throwable", "Exception", "Error", "TypeInfo", "ModuleInfo":
		return name + "_"
	}
	return name
}

// noteBind counts a CL18 spelling (once a library's analysis exists).
func (l *library) noteBind(name, symbol string) {
	if l.analysis != nil {
		l.analysis.note("CL18", symbol)
	}
}

// boxedClass are Java's boxed classes, compiled classes in the whole-library compile (ADR-038 decision 2).
var boxedClass = map[string]bool{"java.lang.Boolean": true, "java.lang.Byte": true, "java.lang.Short": true,
	"java.lang.Character": true, "java.lang.Integer": true, "java.lang.Long": true, "java.lang.Float": true,
	"java.lang.Double": true}

// cleanModules are the modules a build section reports clean on every compiler it ran.
func cleanModules(build json.RawMessage, modules []*LibraryModule) map[string]bool {
	var b struct {
		Compilers map[string]struct {
			Failing map[string][]string `json:"failing"`
		} `json:"compilers"`
	}
	out := map[string]bool{}
	if json.Unmarshal(build, &b) != nil || len(b.Compilers) == 0 {
		return out
	}
	for _, m := range modules {
		ok := true
		for _, c := range b.Compilers {
			if _, failing := c.Failing[m.Module]; failing {
				ok = false
			}
		}
		out[m.Module] = ok
	}
	return out
}

// compilerBinaries are the pinned DMD and LDC of the checkout's .tools, else the PATH's.
func compilerBinaries(root string) map[string]string {
	out := map[string]string{"dmd": "dmd", "ldc2": "ldc2"}
	for name, rel := range map[string]string{"dmd": ".tools/dmd2/linux/bin64/dmd",
		"ldc2": ".tools/ldc2-1.43.0-linux-x86_64/bin/ldc2"} {
		if _, err := os.Stat(filepath.Join(root, rel)); err == nil {
			out[name] = filepath.Join(root, rel)
		}
	}
	return out
}

// quarantine refuses the types of the modules a census's build found failing (and whose instantiations failed).
func (l *library) quarantine(path string) error {
	data, err := os.ReadFile(path)
	if err != nil {
		return err
	}
	var c struct {
		Modules struct {
			List []*LibraryModule `json:"list"`
		} `json:"modules"`
		Build struct {
			Compilers map[string]struct {
				Failing      map[string][]string `json:"failing"`
				Instantiated map[string][]string `json:"instantiationFailing"`
			} `json:"compilers"`
		} `json:"build"`
	}
	if err := json.Unmarshal(data, &c); err != nil {
		return err
	}
	bad := map[string]bool{}
	for _, b := range c.Build.Compilers {
		for m := range b.Failing {
			bad[m] = true
		}
		for m := range b.Instantiated {
			bad[m] = true
		}
	}
	n := 0
	for _, m := range c.Modules.List {
		if bad[m.Module] {
			if lt := l.types[m.Java]; lt != nil && lt.refused == "" {
				lt.refused = "quarantined: the D compilers reject its module (a G9 surprise)"
				n++
			}
		}
	}
	l.log("quarantined %d types", n)
	return nil
}

// runO4 is O4 on the lowered tree, with G2's instantiation sets when a report is given (State.Instances).
func (l *library) runO4() error {
	st := &ir.State{Corpus: l.final.Corpus}
	if l.opts.O4 != "corpus" {
		data, err := os.ReadFile(l.opts.O4)
		if err != nil {
			return err
		}
		var report struct {
			Unreachable []string `json:"unreachable"`
		}
		if err := json.Unmarshal(data, &report); err != nil {
			return err
		}
		unreachable := map[string]bool{}
		for _, sym := range report.Unreachable {
			unreachable[sym] = true
		}
		st.Instances = ir.ReachableInstances(l.final.Corpus, unreachable)
		// what G2's sets change against CorpusInstances: the closed generic types whose instance count differs, and
		// those that cross E1's evidence threshold (two distinct instances)
		corpus := ir.CorpusInstances(l.final.Corpus)
		closed, fewer, crossed, dropped := 0, 0, 0, 0
		for _, u := range l.final.Corpus.Units {
			for _, d := range u.Decls {
				if d.K != "Type" || len(d.TypeParams) == 0 {
					continue
				}
				a, open := st.Instances.Instances(d.Sym)
				b, _ := corpus.Instances(d.Sym)
				dropped += len(b) - len(a)
				if open {
					continue
				}
				closed++
				if len(a) < len(b) {
					fewer++
				}
				if len(a) < 2 && len(b) >= 2 {
					crossed++
				}
			}
		}
		l.log("O4: G2's sets: %d instantiations of unreachable code dropped; %d closed generic types, %d with fewer "+
			"instances than CorpusInstances, %d below E1's two-instance evidence", dropped, closed, fewer, crossed)
	}
	if err := ir.O4Pass.Run(st); err != nil {
		return err
	}
	split, lazy := 0, 0
	for _, u := range l.final.Corpus.Units {
		if len(u.Decls) > 1 && u.Decls[1].K == "Type" && strings.HasPrefix(u.Decls[1].DName, ir.O4EnginePrefix) {
			split++
		}
		for _, d := range u.Decls {
			ir.Walk(d, "", func(_ string, n *ir.Node) bool {
				if n.K == "Method" && ir.IsLazy(n) {
					lazy++
				}
				return true
			})
		}
	}
	l.log("O4: %d engine splits, %d members made ()-templates (instances: %s)", split, lazy, l.opts.O4)
	return nil
}

// declaresTopLevel reports whether the compiled library declares a top-level type of that D name.
func (l *library) declaresTopLevel(name string) bool {
	if l.topLevel == nil {
		l.topLevel = map[string]bool{}
		for _, id := range l.order {
			if lt := l.types[id]; lt.outer == nil && lt.refused == "" && lt.lang == "" {
				l.topLevel[lt.dname] = true
			}
		}
	}
	return l.topLevel[name]
}

// loadCutOver reads policy/compiled-packages.json's types (C7): the modules that take the hand names.
func (l *library) loadCutOver() error {
	policy, err := LoadCompiledPackages(l.root)
	if err != nil {
		return err
	}
	l.cutOver = map[string]bool{}
	for java := range policy.Types {
		l.cutOver[libCanonical(java)] = true
	}
	return nil
}

// treeModule reports whether the compiled tree declares a module: its prefix's, or a cut-over type's hand name (C7).
func (l *library) treeModule(module string) bool {
	if strings.HasPrefix(module, l.opts.Prefix+".") || strings.HasPrefix(module, l.runtimePrefix()+".") {
		return true
	}
	for id := range l.cutOver {
		if lt := l.types[id]; lt != nil && lt.module == module {
			return true
		}
	}
	return false
}

// CompiledRuntimePrefix is the compiled tree's runtime support modules' prefix once a type is cut over (C7, Q9): no
// flint.jdk module may stay in a cut-over closure, and flint:java's own flint.java.internal.* keep their names.
const CompiledRuntimePrefix = "flint.java.internal.compiled"

// runtimePrefix is the prefix of the compiled tree's runtime support modules (CL52 and after): <prefix>.internal,
// or CompiledRuntimePrefix when policy/compiled-packages.json lists a type.
func (l *library) runtimePrefix() string {
	if len(l.cutOver) > 0 {
		return CompiledRuntimePrefix
	}
	return l.opts.Prefix + ".internal"
}
