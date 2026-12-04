// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"fmt"
	"os/exec"
	"regexp"
	"sort"
	"strconv"
	"strings"

	g2 "flint/tools/porter/internal/analysis"
	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/ir"
	"flint/tools/porter/internal/tables"
)

// The whole-library oracle's reach beyond a class's own constructed object (oracle.json "library", ADR-038): the
// erased instance of a generic class, a compiled concrete subclass or implementation that G2 says is instantiated for
// an abstract class's or an interface's body, a minimal subclass for an abstract class's constructor, the no-run list
// followed through the compiled calls, and replays isolated from each other when one doesn't compile.

// oracleIndex is what the shapes of the oracle's bodies read about the compiled hierarchy.
type oracleIndex struct {
	l     *library
	rules tables.OracleLibrary
	clean map[string]bool
	// instantiated are the types G2's points-to analysis marks instantiated (nil when it didn't run)
	instantiated map[string]bool
	g2           string // why G2's facts are missing ("" when they're there)
	// subtypes are each type's direct compiled subtypes (classes and interfaces), by type ID
	subtypes map[string][]string
	// methods are the compiled corpus's methods by symbol, and noRun the memo of their no-run reasons
	methods map[string]*ir.Node
	noRun   map[string]string
	// concrete memoizes each declaring type's concrete receivers
	concrete map[string][]*concreteReceiver
	// elements are the compiled corpus's methods and constructors by element (a receiver maker's own guards)
	elements map[string]*ir.Node
	// objects memoizes each reference type's object sample ("" for none); exprs the samples built from their parts,
	// by type and depth, and exprTypes the types each one's D expression names
	objects   map[string]body.Value
	exprs     map[string]body.Value
	exprTypes map[body.Value][]string
}

// concreteReceiver is a compiled class whose object stands in for an abstract class's or an interface's: its D
// spelling (the erased instance of a generic class), the constructor that makes it, and the imports both need.
type concreteReceiver struct {
	lt      *libType
	spelled string
	maker   *classMember
	imports []string
	hops    int
}

// newOracleIndex indexes the compiled tree for the oracle's shapes; G2 runs on the loaded corpus when concrete
// receivers are on (after the tree is written, so its facts never reach the compile).
func (l *library) newOracleIndex(clean map[string]bool) *oracleIndex {
	ix := &oracleIndex{l: l, rules: libReceivers(), clean: clean, subtypes: map[string][]string{},
		methods: map[string]*ir.Node{}, noRun: map[string]string{}, concrete: map[string][]*concreteReceiver{},
		elements: map[string]*ir.Node{}, objects: map[string]body.Value{}, exprs: map[string]body.Value{},
		exprTypes: map[body.Value][]string{}}
	for id, n := range l.calls.nodes {
		lt := l.types[id]
		if lt == nil || n.DKind == "" {
			continue
		}
		for _, sig := range append([]string{n.Super}, n.Interfaces...) {
			if sup := l.typeOfSig(erasedSig(sig, nil)); sup != nil && sup.id != id {
				ix.subtypes[sup.id] = append(ix.subtypes[sup.id], id)
			}
		}
		for _, m := range n.Members {
			if m.K == "Method" && strings.HasPrefix(m.Sym, "M:") {
				ix.methods[m.Sym] = m
			}
			if m.K == "Method" && m.Element != "" {
				ix.elements[m.Element] = m
			}
		}
	}
	for id := range ix.subtypes {
		sort.Strings(ix.subtypes[id])
	}
	if ix.rules.ConcreteReceivers {
		ix.instantiated, ix.g2 = l.g2Instantiated()
		if ix.g2 != "" {
			l.log("oracle: G2's instantiated types are missing (%s): no concrete receivers", ix.g2)
		} else {
			l.log("oracle: G2 marks %d types instantiated", len(ix.instantiated))
		}
	}
	return ix
}

// g2Instantiated runs G2 (the hierarchy and points-to passes, library mode) over the loaded corpus and returns the
// types it marks instantiated, by type ID.
func (l *library) g2Instantiated() (map[string]bool, string) {
	st := l.base
	if st == nil || st.Corpus == nil {
		return nil, "no loaded corpus"
	}
	if _, err := g2.Registry().Run(st, ir.Options{Passes: []string{g2.HierarchyName, g2.PTAName},
		Initial: []string{"jtree", "fir", "world"}}); err != nil {
		return nil, err.Error()
	}
	out := map[string]bool{}
	var visit func(t *ir.Node)
	visit = func(t *ir.Node) {
		if hasWord(strings.Fields(t.Facts["pta"]), "instantiated") {
			out[libCanonical(strings.TrimPrefix(t.Sym, "T:"))] = true
		}
		for _, m := range t.Members {
			if m.K == "Type" {
				visit(m)
			}
		}
	}
	for _, u := range st.Corpus.Units {
		for _, d := range u.Decls {
			if d.K == "Type" {
				visit(d)
			}
		}
	}
	return out, ""
}

// ---- erasure and the erased instance ----

// typeVarScope are the type parameters a signature's type variables name: the method's, then its class's and the
// enclosing classes'.
type typeVarScope []*ir.Node

func (s typeVarScope) bound(name string) (string, bool) {
	for _, tp := range s {
		if tp.Name == name || dNameOf(tp) == name {
			if len(tp.Bounds) > 0 {
				return tp.Bounds[0], true
			}
			return "Ljava/lang/Object;", true
		}
	}
	return "", false
}

// erasedSig is a JVM type signature's erasure (JLS 4.6): a type variable is its first bound's erasure (Object
// without one), a parameterized type its class, an array its element's erasure.
func erasedSig(sig string, scope typeVarScope) string {
	for depth := 0; depth < 16; depth++ {
		switch {
		case strings.HasPrefix(sig, "["):
			return "[" + erasedSig(sig[1:], scope)
		case strings.HasPrefix(sig, "T") && strings.HasSuffix(sig, ";"):
			b, ok := scope.bound(sig[1 : len(sig)-1])
			if !ok {
				return "Ljava/lang/Object;"
			}
			sig = b
			continue
		case strings.HasPrefix(sig, "L") && strings.Contains(sig, "<"):
			var b strings.Builder
			depth := 0
			for _, c := range sig {
				switch {
				case c == '<':
					depth++
				case c == '>':
					depth--
				case depth == 0:
					b.WriteRune(c)
				}
			}
			return b.String()
		}
		return sig
	}
	return "Ljava/lang/Object;"
}

// scopeOf is a member's type-variable scope: its own type parameters, then its class's and the enclosing classes'.
func (l *library) scopeOf(lt *libType, m *ir.Node) typeVarScope {
	var s typeVarScope
	if m != nil {
		s = append(s, m.TypeParams...)
	}
	for t := lt; t != nil; t = t.outer {
		if n := l.calls.nodes[t.id]; n != nil {
			s = append(s, n.TypeParams...)
		}
	}
	return s
}

// objectClass is the compiled root class's D name and its import.
func (l *library) objectClass() (string, string) {
	module := l.opts.Prefix + ".java.lang.object"
	if root := l.types["java.lang.Object"]; root != nil && root.module != "" {
		module = root.module // C7: flint.java.lang.object once java.lang.Object is cut over
	}
	return "Object_", "import " + module + " : Object_;"
}

// erasedInstance is a generic class's D instance the oracle runs its members on (oracle.json "library"
// erasedInstances): each D template parameter bound to its erasure's compiled class (the first bound's class,
// instantiated over Object_ when it is generic itself, else the root class Object_), the instance that runs what
// Java's erased bytecode runs. It returns the spelling, the substitution of the template parameters, and the imports
// they need; why says when the class has no such instance.
func (l *library) erasedInstance(t *ir.Node, lt *libType) (string, map[string]string, []string, string) {
	spelled, _ := l.calls.spelled(lt)
	if len(t.TypeParams) == 0 {
		if l.genericOuter(lt) && !lt.hoisted {
			return "", nil, nil, "a member type of a generic class that D declares inside it (no instance to name)"
		}
		return spelled, nil, nil, ""
	}
	object, objectImport := l.objectClass()
	scope := l.scopeOf(lt, nil)
	subst := map[string]string{}
	imports := []string{objectImport}
	var args []string
	for _, tp := range t.TypeParams {
		arg := object
		if len(tp.Bounds) > 0 {
			if b := l.typeOfSig(erasedSig(tp.Bounds[0], scope)); b != nil && b.refused == "" && b.lang == "" &&
				b.id != "java.lang.Object" {
				bs, imp := l.calls.spelled(b)
				name, symbol, _ := strings.Cut(imp, "=")
				imports = append(imports, "import "+headPart(symbol)+" : "+name+";")
				arg = bs
				if bn := l.calls.nodes[b.id]; bn != nil && len(bn.TypeParams) > 0 {
					objects := make([]string, len(bn.TypeParams))
					for i := range objects {
						objects[i] = object
					}
					arg = bs + "!(" + strings.Join(objects, ", ") + ")"
				}
			}
		}
		subst[dNameOf(tp)] = arg
		args = append(args, arg)
	}
	return spelled + "!(" + strings.Join(args, ", ") + ")", subst, imports, ""
}

// typeVarRe finds a D type's words, to tell whether a substituted type still names a template parameter.
var typeVarRe = regexp.MustCompile(`\b[A-Za-z_]\w*\b`)

// stillGeneric reports whether a D type names one of a template's parameters (none was substituted).
func stillGeneric(d string, params []*ir.Node) bool {
	for _, w := range typeVarRe.FindAllString(d, -1) {
		for _, tp := range params {
			if dNameOf(tp) == w {
				return true
			}
		}
	}
	return false
}

// ---- concrete receivers ----

// concreteFor is the compiled concrete class whose object runs an abstract class's or an interface's instance body
// (oracle.json "library" concreteReceivers): a class G2 marks instantiated, in a module that type-checks clean, made by
// a compiled constructor the oracle samples (receiverMaker), that reaches the body by Java's dispatch: no class
// between it and the declaring type, and for an interface no other supertype, declares a method of the body's name
// (D's overloads by name hide a base's). The closest such class wins, then the fewest constructor parameters, then the
// type ID. cast is the declaring type as the receiver's class instantiates it (the object's static type in D).
func (ix *oracleIndex) concreteFor(decl *libType, m *ir.Node) (*concreteReceiver, string, string) {
	if ix.instantiated == nil {
		return nil, "", "G2's instantiated types are missing (" + ix.g2 + ")"
	}
	cands, ok := ix.concrete[decl.id]
	if !ok {
		cands = ix.concreteReceivers(decl)
		ix.concrete[decl.id] = cands
	}
	if len(cands) == 0 {
		return nil, "", "no compiled concrete subclass or implementation that G2 marks instantiated is made by a " +
			"constructor the oracle samples"
	}
	for _, c := range cands {
		if ix.overrides(c.lt, decl, m.Name) {
			continue
		}
		cast := ix.castOf(c, decl)
		if cast == "" {
			continue
		}
		return c, cast, ""
	}
	return nil, "", "every concrete receiver overrides it (" + m.Name + ")"
}

// concreteReceivers are decl's candidate receivers, closest first.
func (ix *oracleIndex) concreteReceivers(decl *libType) []*concreteReceiver {
	l := ix.l
	var out []*concreteReceiver
	seen := map[string]bool{decl.id: true}
	type step struct {
		id   string
		hops int
	}
	queue := []step{{decl.id, 0}}
	for len(queue) > 0 {
		s := queue[0]
		queue = queue[1:]
		for _, sub := range ix.subtypes[s.id] {
			if seen[sub] {
				continue
			}
			seen[sub] = true
			queue = append(queue, step{sub, s.hops + 1})
			lt, n := l.types[sub], l.calls.nodes[sub]
			if lt == nil || n == nil || n.DKind != "class" || hasWord(n.DMods, "abstract") || lt.refused != "" ||
				lt.lang != "" || !ix.instantiated[sub] || !ix.clean[l.moduleOf(lt)] || hasWord(n.DMods, "private") ||
				lt.outer != nil && !lt.hoisted && n.Nesting == "inner" || n.Facts["compile-library"] == "enum" {
				continue
			}
			maker := l.receiverMaker(n)
			if maker == nil || !l.reachable(n, lt, decl) || !l.reachable(l.ctorNode(n, maker), lt, decl) {
				continue
			}
			spelled, _, imports, why := l.erasedInstance(n, lt)
			if why != "" {
				continue
			}
			_, imp := l.calls.spelled(lt)
			name, symbol, _ := strings.Cut(imp, "=")
			imports = append(imports, "import "+headPart(symbol)+" : "+name+";")
			out = append(out, &concreteReceiver{lt: lt, spelled: spelled, maker: maker, imports: imports,
				hops: s.hops + 1})
		}
	}
	sort.SliceStable(out, func(i, j int) bool {
		a, b := out[i], out[j]
		if a.hops != b.hops {
			return a.hops < b.hops
		}
		if len(a.maker.params) != len(b.maker.params) {
			return len(a.maker.params) < len(b.maker.params)
		}
		return a.lt.id < b.lt.id
	})
	return out
}

// moduleOf is a type's D module (its top-level type's unit).
func (l *library) moduleOf(lt *libType) string {
	for lt.outer != nil {
		lt = lt.outer
	}
	return lt.module
}

// supertypeIDs are a type's proper compiled supertypes, by type ID, with the classes (its superclass chain) first.
func (ix *oracleIndex) supertypeIDs(id string) (classes, ifaces []string) {
	l := ix.l
	seen := map[string]bool{id: true}
	var walk func(id string, class bool)
	walk = func(id string, class bool) {
		n := l.calls.nodes[id]
		if n == nil {
			return
		}
		for i, sig := range append([]string{n.Super}, n.Interfaces...) {
			sup := l.typeOfSig(erasedSig(sig, nil))
			if sup == nil || seen[sup.id] {
				continue
			}
			seen[sup.id] = true
			if i == 0 && class {
				classes = append(classes, sup.id)
				walk(sup.id, true)
			} else {
				ifaces = append(ifaces, sup.id)
				walk(sup.id, false)
			}
		}
	}
	walk(id, true)
	return classes, ifaces
}

// overrides reports whether something between a concrete class and the declaring type could take the call by name:
// the class itself or a superclass below decl (for an interface's body, any superclass), or another interface.
func (ix *oracleIndex) overrides(c, decl *libType, name string) bool {
	declares := func(id string) bool {
		n := ix.l.calls.nodes[id]
		if n == nil {
			return true // unknown: assume it does
		}
		for _, m := range n.Members {
			if (m.K == "Method" || m.K == "Refused") && m.Name == name && m.Role != "ctor" {
				return true
			}
		}
		return false
	}
	if declares(c.id) {
		return true
	}
	classes, ifaces := ix.supertypeIDs(c.id)
	for _, id := range classes {
		if id == decl.id {
			return false
		}
		if declares(id) {
			return true
		}
	}
	for _, id := range ifaces {
		if id != decl.id && declares(id) {
			return true
		}
	}
	return false
}

// castOf is the declaring type as the concrete receiver's D class instantiates it: its own spelling when it isn't
// generic, else the supertype of the receiver's instance that names it ("" when none does).
func (ix *oracleIndex) castOf(c *concreteReceiver, decl *libType) string {
	l := ix.l
	spelled, _ := l.calls.spelled(decl)
	n := l.calls.nodes[decl.id]
	if n == nil {
		return ""
	}
	if len(n.TypeParams) == 0 && !l.genericOuter(decl) {
		return spelled
	}
	for s := range l.supertypes(c.spelled) {
		name, _ := templateArgsOf(s)
		if lastPart(name) == decl.dname && strings.Contains(s, "!") {
			return s
		}
	}
	return ""
}

// ---- the no-run list (oracle.json "library" noRun) ----

// noRunWhy is why a body never runs on Temurin because it controls processes, threads, the JVM or the file system
// outside the sandbox: a member of a listed type, or a call to one (other than the type's listed reads), directly or
// through the compiled bodies it calls ("" if none).
func (ix *oracleIndex) noRunWhy(typeID string, m *ir.Node) string {
	row := ix.rules.NoRun
	if t := row.TypeOf(typeID); t != nil && !t.Allows(m.Name) {
		return "it controls processes, threads or the JVM (" + t.Java + ")"
	}
	if why := ix.callsNoRun(m, map[string]bool{}); why != "" {
		return "it controls processes, threads or the JVM (" + why + ")"
	}
	return ""
}

// callsNoRun is the first listed call a body makes, directly or through the compiled bodies it calls.
func (ix *oracleIndex) callsNoRun(m *ir.Node, visiting map[string]bool) string {
	if m == nil || m.Body == nil {
		return ""
	}
	if why, ok := ix.noRun[m.Sym]; ok && m.Sym != "" {
		return why
	}
	if m.Sym != "" {
		if visiting[m.Sym] {
			return ""
		}
		visiting[m.Sym] = true
	}
	row := ix.rules.NoRun
	why := ""
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		if why != "" || !strings.HasPrefix(n.Sym, "M:") {
			return why == ""
		}
		owner, name := symOwnerName(n.Sym)
		if t := row.TypeOf(owner); t != nil {
			if !t.Allows(name) {
				why = "calls " + owner + "." + name
			}
			return why == ""
		}
		if row.Transitive {
			if callee := ix.methods[n.Sym]; callee != nil && callee != m {
				if w := ix.callsNoRun(callee, visiting); w != "" {
					why = w
					if !strings.Contains(w, " through ") {
						why += " through " + callee.Element
					}
				}
			}
		}
		return why == ""
	})
	if m.Sym != "" {
		ix.noRun[m.Sym] = why
	}
	return why
}

// symOwnerName splits a method symbol (M:owner.name(descriptor)) into its canonical owner and its name.
func symOwnerName(sym string) (string, string) {
	s := strings.TrimPrefix(sym, "M:")
	if i := strings.Index(s, "("); i >= 0 {
		s = s[:i]
	}
	dot := strings.LastIndex(s, ".")
	if dot < 0 {
		return "", s
	}
	return libCanonical(s[:dot]), s[dot+1:]
}

// ---- replays isolated from each other ----

// replayError is one compiler error of a runner, with every line of the module copy it names (the error's own and
// its instantiation trace's).
type replayError struct {
	text  string
	lines []int
}

var compilerLineRe = regexp.MustCompile(`^(.+?)\((\d+)(?:,\d+)?\): (.*)$`)

// runnerErrors are a failed runner build's errors, each with the lines of path its messages name.
func runnerErrors(stderr, path string) []replayError {
	var out []replayError
	cur := -1
	for _, line := range strings.Split(stderr, "\n") {
		trimmed := strings.TrimSpace(line)
		m := compilerLineRe.FindStringSubmatch(trimmed)
		if m == nil {
			continue
		}
		msg := m[3]
		switch {
		case strings.HasPrefix(msg, "Error: "):
			out = append(out, replayError{text: strings.TrimPrefix(msg, "Error: ")})
			cur = len(out) - 1
		case strings.HasPrefix(msg, "Deprecation: "), strings.HasPrefix(msg, "Warning: "):
			cur = -1
			continue
		}
		if cur < 0 {
			continue
		}
		if m[1] == path {
			var n int
			fmt.Sscan(m[2], &n)
			out[cur].lines = append(out[cur].lines, n)
		}
	}
	return out
}

// replaySpan is the lines of the module copy one body's replay takes.
type replaySpan struct {
	ob         *oracleBody
	start, end int
}

// culprits are the replays a runner's errors name: an error belongs to the first replay one of its lines falls in.
// ok is false when no error names a replay (the runner fails for another reason).
func culprits(errs []replayError, spans []replaySpan) (map[*oracleBody]string, bool) {
	out := map[*oracleBody]string{}
	for _, e := range errs {
		// an error naming no replay (one inside a template a replay instantiates, reported without the replay's
		// line) is left for the next build: when only such errors remain, the runner is unbuilt
	lines:
		for _, n := range e.lines {
			for _, s := range spans {
				if n >= s.start && n <= s.end {
					if _, ok := out[s.ob]; !ok {
						out[s.ob] = e.text
					}
					break lines
				}
			}
		}
	}
	return out, len(out) > 0
}

// moduleCopy is a module's scratch copy with its replays appended, and the lines each replay takes.
func moduleCopy(text string, imports []string, obs []*oracleBody) (string, []replaySpan) {
	var b strings.Builder
	// an import the module already has at its top level is left out: a second import of a template's name makes
	// an overload set, and a module's own deduction against it (List!T) fails
	extra := newImports(text, imports)
	text, unplaced := oracleBase(text, obs)
	b.WriteString(text + "\n" + strings.Join(extra, "\n") + "\n")
	var spans []replaySpan
	for _, ob := range obs {
		b.WriteString("\n")
		start := strings.Count(b.String(), "\n") + 1
		ob.replay = unforwarded(ob.replay, ob, unplaced)
		b.WriteString(ob.replay)
		spans = append(spans, replaySpan{ob: ob, start: start, end: start + strings.Count(ob.replay, "\n")})
	}
	return b.String(), spans
}

// unboxing is a box type's accessor (oracle.json "library" boxes), or nil.
func unboxing(t body.JType) *body.Unboxing {
	if t.Kind != body.Ref {
		return nil
	}
	sigs := map[string]string{"boolean": "Z", "byte": "B", "short": "S", "char": "C", "int": "I", "long": "J",
		"float": "F", "double": "D", "java.lang.String": "Ljava/lang/String;"}
	for _, b := range libReceivers().Boxes {
		if b.Java == t.Name && sigs[b.Returns] != "" {
			return &body.Unboxing{Accessor: b.Accessor, Type: jtypeOf(sigs[b.Returns])}
		}
	}
	return nil
}

// ---- effects (oracle.json "library" effects) ----

// fieldPrimitive reports whether a compiled field's D type is one of Java's primitives as D spells it (R5's type map).
func fieldPrimitive(d string) bool {
	for _, java := range []string{"boolean", "byte", "short", "char", "int", "long", "float", "double"} {
		if tables.PrimD(java) == d {
			return true
		}
	}
	return false
}

// fieldProbes are the fields of an object of the class t that the oracle compares after a body returns: its
// instance fields whose D type holds Java's value plainly, or a volatile integral field's atomic word, the class's own
// first and then each superclass's, at most MaxFields. Depth is each declaring class's distance in the chain.
func (l *library) fieldProbes(t *ir.Node) []body.FieldProbe {
	out := l.ownFieldProbes(t)
	nested := libReceivers().NestedFields
	if nested <= 0 {
		return out
	}
	// one level down (oracle.json "library" nestedFields): the fields of the object each reference field holds, when
	// its declared type is a compiled non-generic class, read through the reference
	var deeper []body.FieldProbe
	for i := range out {
		p := out[i]
		if p.Kind != "ref" || p.Type.Kind != body.Ref {
			continue
		}
		ft := l.types[p.Type.Name]
		if ft == nil || ft.lang != "" || ft.refused != "" {
			continue
		}
		fn := l.calls.nodes[ft.id]
		if fn == nil || fn.DKind != "class" || len(fn.TypeParams) > 0 || l.genericOuter(ft) {
			continue
		}
		parent := p
		count := 0
		for _, sub := range l.ownFieldProbes(fn) {
			if sub.Kind == "ref" || count >= nested {
				continue
			}
			sub.Parent = &parent
			deeper = append(deeper, sub)
			count++
		}
	}
	return append(out, deeper...)
}

// ownFieldProbes are fieldProbes' fields of the object itself.
func (l *library) ownFieldProbes(t *ir.Node) []body.FieldProbe {
	limit := libReceivers().MaxFields
	var out []body.FieldProbe
	n := t
	for depth := 0; n != nil && depth < 32 && len(out) < limit; depth++ {
		lt := l.types[libCanonical(strings.TrimPrefix(n.Sym, "T:"))]
		if lt == nil || lt.id == "java.lang.Object" || n.DKind != "class" {
			break
		}
		scope := l.scopeOf(lt, nil)
		for _, f := range n.Members {
			if f.K != "Field" || hasWord(f.Mods, "static") || len(out) >= limit {
				continue
			}
			if f.Implicit && f.By == "compile-library" {
				continue // the compiler's own state (CL62's cause_ and suppressed_), which Temurin's object hasn't
			}
			jt := jtypeOf(erasedSig(f.Type, scope))
			kind := fieldKind(f, jt)
			if kind == "" {
				continue
			}
			out = append(out, body.FieldProbe{Owner: lt.id, Name: f.Name, DName: dNameOf(f), Depth: depth, Type: jt,
				Kind: kind})
		}
		sup := l.typeOfSig(erasedSig(n.Super, nil))
		if sup == nil {
			break
		}
		n = l.calls.nodes[sup.id]
	}
	return out
}

// resultClass is the name D's typeid gives the compiled class of a Java class Temurin's result has: its module and D
// spelling, ending with "!(" for a template instance; "" when the class isn't compiled (a lambda's or an anonymous
// class's included).
func (l *library) resultClass(java string) string {
	lt := l.types[libCanonical(java)]
	if lt == nil || lt.refused != "" || lt.lang != "" {
		return ""
	}
	n := l.calls.nodes[lt.id]
	if n == nil || n.DKind != "class" {
		return ""
	}
	spelled, _ := l.calls.spelled(lt)
	name := l.moduleOf(lt) + "." + spelled
	if len(n.TypeParams) > 0 {
		name += "!("
	}
	return name
}

// reachable reports whether a declaration of lt (the class itself, or one of its members) is visible from decl's
// module, where the replay runs: public, or private or protected within the same module, or package-private within
// the same Java package (D's package protection).
func (l *library) reachable(n *ir.Node, lt, decl *libType) bool {
	switch {
	case n == nil:
		return false
	case hasWord(n.Mods, "public"):
		return true
	case hasWord(n.Mods, "private"), hasWord(n.Mods, "protected"):
		// D's protected is the subclasses' and the module's, not the package's
		return l.moduleOf(lt) == l.moduleOf(decl)
	}
	return lt.unit != nil && decl.unit != nil && lt.unit.Package == decl.unit.Package
}

// ctorNode is a class's constructor member a receiver maker names (javac's default constructor has the class's
// access, JLS 8.8.9).
func (l *library) ctorNode(n *ir.Node, maker *classMember) *ir.Node {
	for _, m := range n.Members {
		if m.K == "Method" && m.Role == "ctor" && m.Element == maker.element {
			if m.Origin == "mandated" {
				return &ir.Node{Mods: n.Mods}
			}
			return m
		}
	}
	return nil
}

// minimalMaker is the constructor that makes an abstract class's minimal subclass (std.typecons.BlackHole in D,
// declared in another module, and a generated subclass on Temurin, which a sealed class refuses): a public one.
func (l *library) minimalMaker(t *ir.Node) *classMember {
	if hasWord(t.Mods, "sealed") {
		return nil
	}
	maker := l.receiverMaker(t)
	if maker == nil {
		return nil
	}
	if c := l.ctorNode(t, maker); c == nil || !hasWord(c.Mods, "public") {
		return nil
	}
	return maker
}

// limitedCommand is a runner compile limited to oracle.json "library" runnerMemoryBytes of address space (through
// util-linux's prlimit, when it is installed): a compile that runs away fails alone, as an unbuilt runner.
func limitedCommand(bin string, args ...string) *exec.Cmd {
	limit := libReceivers().RunnerMemoryBytes
	if limit > 0 {
		if prlimit, err := exec.LookPath("prlimit"); err == nil {
			return exec.Command(prlimit, append([]string{"--as=" + strconv.FormatInt(limit, 10), "--", bin}, args...)...)
		}
	}
	return exec.Command(bin, args...)
}

// forwarderPrefix names the forwarders the module copy declares for private static bodies (privateForwarders).
const forwarderPrefix = "oracleForward_"

// sharesName reports whether another method of t has m's D name.
func sharesName(t, m *ir.Node) bool {
	for _, o := range t.Members {
		if o != m && o.K == "Method" && o.Role != "ctor" && dNameOf(o) == dNameOf(m) {
			return true
		}
	}
	return false
}

// forwarded is the module's text with, for each body called through a forwarder (oracle.json "library"
// privateForwarders), a static member template that forwards its arguments to the body's overload set, declared in
// the body's class just before the body's declaration (found by its port:translated marker): inside the class, D
// resolves the set with its private members.
func forwarded(text string, obs []*oracleBody) (string, map[string]bool) {
	lines := strings.Split(text, "\n")
	insert := map[int][]string{}
	// one forwarder per class and name: it forwards to the whole overload set. Keyed by the replay's call, which
	// names the class
	placed, unplaced := map[string]bool{}, map[string]bool{}
	for _, ob := range obs {
		if ob.forward == "" || placed[ob.target.Call] {
			continue
		}
		at := declarationLine(lines, ob.info.element, strings.TrimPrefix(ob.forward, forwarderPrefix))
		if at < 0 {
			unplaced[ob.forward] = true
			continue
		}
		placed[ob.target.Call] = true
		indent := lines[at][:len(lines[at])-len(strings.TrimLeft(lines[at], " "))]
		insert[at] = append(insert[at], indent+"static auto "+ob.forward+"(A...)(auto ref A args) { return "+
			strings.TrimPrefix(ob.forward, forwarderPrefix)+"(args); } // port:oracle forwarder")
	}
	for f := range unplaced {
		for call := range placed {
			if strings.HasSuffix(call, "."+f) {
				delete(unplaced, f) // another body of the set placed the class's forwarder
			}
		}
	}
	if len(insert) == 0 {
		return text, unplaced
	}
	var out []string
	for i, l := range lines {
		out = append(out, insert[i]...)
		out = append(out, l)
	}
	return strings.Join(out, "\n"), unplaced
}

// declarationLine is the first line of the declaration of the body whose port:translated or compiler:stub marker
// names element
// (its UDAs included), or -1: the lines above the marker's opening brace at the brace's indentation, past the
// signature's continuation lines.
func declarationLine(lines []string, element, dname string) int {
	translated, stub := "// port:translated "+element+":", "// compiler:stub "+element
	for i, l := range lines {
		if !strings.Contains(l, translated) && strings.TrimSpace(l) != stub {
			continue
		}
		brace := -1
		for j := i - 1; j >= 0; j-- {
			l := strings.TrimSpace(lines[j])
			if l == "{" {
				brace = j
				break
			}
			if !strings.HasPrefix(l, "import ") && !strings.HasPrefix(l, "//") {
				break // the body's scoped imports and comments come between its brace and its marker
			}
		}
		if brace < 1 {
			return -1
		}
		indent := len(lines[brace]) - len(strings.TrimLeft(lines[brace], " "))
		at := -1
		for j := brace - 1; j >= 0; j-- {
			l := lines[j]
			own := len(l) - len(strings.TrimLeft(l, " "))
			if strings.TrimSpace(l) == "" || own < indent {
				break
			}
			if own == indent {
				if at >= 0 && !strings.HasPrefix(strings.TrimSpace(l), "@") {
					break
				}
				if at < 0 && !strings.Contains(l, dname+"(") {
					return -1
				}
				at = j
			}
		}
		return at
	}
	return -1
}

// oracleBase is the module's text as the replays and the records of obs need it: the forwarders inserted into its
// classes (privateForwarders) and the oracle's minimal subclass (ownMinimalSubclass) declared after it. unplaced are
// the forwarders no declaration took.
func oracleBase(text string, obs []*oracleBody) (string, map[string]bool) {
	text, unplaced := forwarded(text, obs)
	for _, ob := range obs {
		if ob.target.Abstract && ob.target.OwnMinimal || ob.alt != nil && ob.alt.target.Abstract && ob.alt.target.OwnMinimal {
			text += "\n" + body.MinimalSubclassD
			break
		}
	}
	return text, unplaced
}

// unforwarded is a replay or record of ob calling the body by its own name when no declaration took its forwarder.
func unforwarded(text string, ob *oracleBody, unplaced map[string]bool) string {
	if ob.forward == "" || !unplaced[ob.forward] {
		return text
	}
	return strings.ReplaceAll(text, "."+ob.forward+"(", "."+strings.TrimPrefix(ob.forward, forwarderPrefix)+"(")
}

// newImports are the imports the module doesn't already have as top-level lines.
func newImports(text string, imports []string) []string {
	var out []string
	for _, k := range imports {
		if !strings.Contains("\n"+text+"\n", "\n"+k+"\n") {
			out = append(out, k)
		}
	}
	return out
}

// fieldKind is how the oracle compares a field (body.FieldProbe's Kind), "" when it doesn't.
func fieldKind(f *ir.Node, jt body.JType) string {
	d := strings.TrimSpace(f.DType)
	switch {
	case d == "shared ProcessWord" && jt.Kind == body.Prim && !jt.Floating():
		return "word" // a volatile integral or boolean field (B46): its atomic word's value
	case hasWord(f.Mods, "volatile"):
	case strings.Contains(d, "shared") || strings.Contains(d, "Process") || d == "":
	case jt.Kind == body.Prim && fieldPrimitive(d):
		return "value"
	case jt.Kind == body.Str && d == "string":
		return "string"
	case jt.Kind == body.Array && strings.HasSuffix(d, "[]") && jt.Elem != nil && jt.Elem.Kind == body.Prim &&
		!jt.Elem.Floating() && fieldPrimitive(strings.TrimSuffix(d, "[]")):
		return "array"
	case jt.Kind == body.Array && strings.HasSuffix(d, "[]"):
		return "length"
	case jt.Kind == body.Ref && !strings.HasSuffix(d, "[]"):
		return "ref"
	}
	return ""
}

// staticWrites are the static fields of the body's own class that it writes, directly or through the methods of its
// class it calls (oracle.json "library" staticEffects): an assignment, a compound assignment or an increment whose
// target is the field. Read in D through the class's name, as the class's own code reads them.
func (l *library) staticWrites(t *ir.Node, lt *libType, m *ir.Node) []body.FieldProbe {
	written := map[string]bool{}
	methods := map[string]*ir.Node{}
	for _, o := range t.Members {
		if o.K == "Method" && o.Sym != "" {
			methods[o.Sym] = o
		}
	}
	visited := map[*ir.Node]bool{}
	var walk func(m *ir.Node)
	walk = func(m *ir.Node) {
		if m == nil || m.Body == nil || visited[m] {
			return
		}
		visited[m] = true
		ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
			target := n.Lhs
			if n.K == "Unary" && (strings.Contains(n.Op, "++") || strings.Contains(n.Op, "--")) {
				target = n.X
			}
			if target != nil && target.K == "GetStatic" && strings.HasPrefix(target.Sym, "F:") {
				written[target.Sym] = true
			}
			if callee := methods[n.Sym]; callee != nil && strings.HasPrefix(n.Sym, "M:") {
				walk(callee)
			}
			return true
		})
	}
	walk(m)
	if len(written) == 0 {
		return nil
	}
	spelled, _ := l.calls.spelled(lt)
	scope := l.scopeOf(lt, nil)
	var out []body.FieldProbe
	for _, f := range t.Members {
		if f.K != "Field" || !hasWord(f.Mods, "static") || hasWord(f.Mods, "final") || !written[f.Sym] {
			continue
		}
		jt := jtypeOf(erasedSig(f.Type, scope))
		if kind := fieldKind(f, jt); kind != "" {
			out = append(out, body.FieldProbe{Owner: lt.id, Name: f.Name, DName: dNameOf(f), Type: jt, Kind: kind,
				DClass: spelled})
		}
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Name < out[j].Name })
	return out
}

// javaParams are a method's parameters as the oracle samples them: R8's implicit file and line left out.
func javaParams(m *ir.Node) []*ir.Node {
	var out []*ir.Node
	for _, p := range m.Params {
		if p.Implicit && (p.Local == "F" || p.Local == "N") {
			continue
		}
		out = append(out, p)
	}
	return out
}

// validCases are a body's valid argument lists (oracle.json "library" validInputs, oracle_inputs.go): the
// receiver's constructor's own valid arguments first when a constructor makes it, then the body's.
func (ix *oracleIndex) validCases(ob *oracleBody, m *ir.Node) [][]body.Value {
	info := ob.info
	// an object sample stands for a parameter only where the replay spells the parameter's type as the object's
	// class (a type variable's erasure is spelled as its bound, not as Object_)
	objects := func(t body.JType) (body.Value, bool) {
		v, ok := ix.objectSample(t)
		if !ok {
			return "", false
		}
		spelled, _ := ix.l.calls.spelled(ix.l.types[t.Name])
		if info.names[t.Name] != spelled {
			return "", false
		}
		ix.sampleNames(v, ob) // a subtype's sample is spelled as the subtype
		return v, true
	}
	mine := [][]body.Value{{}}
	if len(info.params) > 0 {
		mine = validInputs(m, javaParams(m), info.params, 2, objects)
	}
	if info.ctor || info.maker == nil {
		if len(info.params) == 0 {
			return nil
		}
		return mine
	}
	makers := [][]body.Value{{}}
	if len(info.maker.params) > 0 {
		ctor := ix.elements[info.maker.element]
		if ctor == nil {
			return nil
		}
		makers = validInputs(ctor, javaParams(ctor), info.maker.params, 2, objects)
	}
	var out [][]body.Value
	for _, k := range makers {
		for _, a := range mine {
			out = append(out, append(append([]body.Value{}, k...), a...))
		}
	}
	return out
}

// advanceParams reports whether a method takes no argument, or one int or long (called with 1).
func advanceParams(m *ir.Node) bool {
	ps := javaParams(m)
	if len(ps) == 0 {
		return true
	}
	t := jtypeOf(ps[0].Type)
	return len(ps) == 1 && (t == body.TInt || t == body.TLong)
}

// advanceMethod is the receiver class's instance method (no argument, or one int or long) the oracle advances a receiver with
// (oracle.json "library" advanceWith, in its order): compiled, on the class or a superclass, and callable from the
// class's module copy.
func (l *library) advanceMethod(t *ir.Node, lt *libType, names []string) *ir.Node {
	for _, name := range names {
		n, owner := t, lt
		for depth := 0; n != nil && owner != nil && depth < 16; depth++ {
			for _, m := range n.Members {
				if m.K != "Method" || m.Role == "ctor" || m.Name != name || hasWord(m.Mods, "static") ||
					!advanceParams(m) || m.Body == nil || m.Body.K != "Block" || m.Body.Kind != "" {
					continue
				}
				if owner == lt || hasWord(m.Mods, "public") {
					return m
				}
			}
			owner = l.typeOfSig(erasedSig(n.Super, nil))
			if owner == nil {
				break
			}
			n = l.calls.nodes[owner.id]
		}
	}
	return nil
}

// objectSample is a reference parameter's object sample for valid inputs (oracle.json "library" validInputs): an
// object of the parameter's own compiled class, built by its public constructor whose parameters are primitives and
// Strings, with that constructor's valid arguments (`new:` values, which Temurin builds by reflection and the replay
// with new). An abstract, generic, inner or enum class has none.
func (ix *oracleIndex) objectSample(t body.JType) (body.Value, bool) {
	if v, ok := ix.objects[t.Name]; ok {
		return v, v != ""
	}
	ix.objects[t.Name] = ""
	// a declared value sample first (oracle.json "library" valueSamples): a valid value, where a flat sample may be
	// one the type's own checks refuse (ZoneOffset.of("abcdefgh"))
	if d := libReceivers().ObjectDepth; d > 0 {
		for _, row := range libReceivers().ValueSamples {
			if row.Type == t.Name {
				if v := ix.declaredSample(row); v != "" {
					ix.objects[t.Name] = v
					return v, true
				}
			}
		}
	}
	if v := ix.flatSample(t); v != "" {
		ix.objects[t.Name] = v
		return v, true
	}
	// built from its parts: declared value samples, enums, constructors and factories taking objects, inner classes
	if d := libReceivers().ObjectDepth; d > 0 {
		if v, ok := ix.exprSample(t, d); ok {
			ix.objects[t.Name] = v
			return v, true
		}
	}
	return "", false
}

// flatSample is objectSample's sample of primitives and Strings only (a `new:` or `call:` value), "" when none.
func (ix *oracleIndex) flatSample(t body.JType) body.Value {
	v, _ := ix.flatSampleOK(t)
	return v
}

func (ix *oracleIndex) flatSampleOK(t body.JType) (body.Value, bool) {
	if t.Name == "java.lang.Object" {
		return "", false // its identity (hashCode, toString) is all an Object has: no two runs agree
	}
	l := ix.l
	lt := l.types[t.Name]
	if lt == nil || lt.refused != "" || lt.lang != "" || lt.id != t.Name || lt.outer != nil && !lt.hoisted {
		return "", false
	}
	n := l.calls.nodes[lt.id]
	if n != nil && (n.DKind == "interface" || hasWord(n.DMods, "abstract")) && len(n.TypeParams) == 0 {
		// an abstract class or an interface: a compiled concrete subtype's sample (ZoneOffset for ZoneId), the
		// subtypes G2 marks instantiated first
		subs := append([]string{}, ix.subtypes[lt.id]...)
		sort.SliceStable(subs, func(i, j int) bool { return ix.instantiated[subs[i]] && !ix.instantiated[subs[j]] })
		for _, sub := range subs {
			if v, ok := ix.objectSample(body.JType{Kind: body.Ref, Name: sub}); ok {
				ix.objects[t.Name] = v
				return v, true
			}
		}
		return "", false
	}
	if n == nil || n.DKind != "class" || hasWord(n.DMods, "abstract") || len(n.TypeParams) > 0 ||
		l.genericOuter(lt) || !ix.clean[lt.module] {
		return "", false
	}
	if !hasWord(n.Mods, "public") {
		return "", false
	}
	maker := l.receiverMaker(n)
	var ctor *ir.Node
	if maker != nil {
		ctor = l.ctorNode(n, maker)
	}
	if ctor == nil || !hasWord(ctor.Mods, "public") {
		// no public constructor (Temurin builds the object with getConstructor): a public static factory instead
		if v := ix.factorySample(n, lt); v != "" {
			ix.objects[t.Name] = v
			return v, true
		}
		return "", false
	}
	for _, p := range maker.params {
		if p.Kind != body.Prim && p.Kind != body.Str {
			return "", false
		}
	}
	var args []body.Value
	if len(maker.params) > 0 {
		valid := validInputs(ix.elements[maker.element], javaParams(ix.elements[maker.element]), maker.params, 1, nil)
		if len(valid) == 0 {
			return "", false
		}
		args = valid[0]
	}
	v := body.NewValue{Type: lt.id, Params: maker.params, Args: args}.Value()
	ix.objects[t.Name] = v
	return v, true
}

// objectMaker is, for a class no constructor of primitives and Strings makes, a compiled constructor whose reference
// parameters all have object samples (objectSample): the one with the fewest parameters. The parameters' D spellings
// and imports go into ob's names and imports, as a typed null's do.
func (ix *oracleIndex) objectMaker(t *ir.Node, ob *oracleBody) *classMember {
	var best *classMember
	var bestNames map[string]string
	var bestImports []string
	for _, m := range t.Members {
		if m.K != "Method" || m.Role != "ctor" || m.Body == nil || m.Body.K != "Block" || m.Body.Kind != "" {
			continue
		}
		params, names, imports, ok := ix.makerParams(m)
		refs := 0
		for _, p := range params {
			if p.Kind == body.Ref {
				refs++
			}
		}
		if !ok || refs == 0 {
			continue
		}
		c := &classMember{element: m.Element, name: "<init>", private: hasWord(m.Mods, "private"), params: params}
		if best == nil || len(c.params) < len(best.params) {
			best, bestNames, bestImports = c, names, imports
		}
	}
	if best != nil {
		for k, v := range bestNames {
			ob.info.names[k] = v
		}
		ob.imports = append(ob.imports, bestImports...)
	}
	return best
}

// factoryRank is a static factory's rank by name (oracle.json "library" factoryNames, in order); any other comes after
// them.
func factoryRank(name string) int {
	names := libReceivers().FactoryNames
	for i, f := range names {
		if f == name {
			return i
		}
	}
	return len(names)
}

// factorySample is a class's object sample by a public static factory of its own (body.CallValue): compiled, returning
// the class, with int, long and String parameters only (the literals Java and D spell alike), called with its valid
// arguments; "" when the class has none.
func (ix *oracleIndex) factorySample(n *ir.Node, lt *libType) body.Value {
	self := "L" + strings.ReplaceAll(lt.id, ".", "/") + ";"
	rank := factoryRank
	var best *ir.Node
	for _, m := range n.Members {
		if m.K != "Method" || m.Role == "ctor" || !hasWord(m.Mods, "static") || !hasWord(m.Mods, "public") ||
			m.Body == nil || m.Body.K != "Block" || m.Body.Kind != "" || erasedSig(m.Returns, nil) != self ||
			dNameOf(m) != m.Name || len(m.TypeParams) > 0 || ix.l.stubs[m] != "" {
			continue
		}
		ok := true
		for _, p := range javaParams(m) {
			switch jtypeOf(p.Type) {
			case body.TInt, body.TLong, body.TString:
			default:
				ok = false
			}
		}
		if ok && (best == nil || rank(m.Name) < rank(best.Name) ||
			rank(m.Name) == rank(best.Name) && len(m.Params) < len(best.Params)) {
			best = m
		}
	}
	if best == nil {
		return ""
	}
	var types []body.JType
	for _, p := range javaParams(best) {
		types = append(types, jtypeOf(p.Type))
	}
	var args []body.Value
	if len(types) > 0 {
		valid := validInputs(best, javaParams(best), types, 1, nil)
		if len(valid) == 0 {
			return ""
		}
		args = valid[0]
	}
	literals := make([]string, len(args))
	for i, a := range args {
		switch {
		case types[i] == body.TString:
			literals[i] = strconv.Quote(asciiOf(a))
		case types[i] == body.TLong:
			literals[i] = a + "L"
		default:
			literals[i] = a
		}
	}
	return body.CallValue(lt.id, best.Name+"("+strings.Join(literals, ", ")+")")
}

// asciiOf is a canonical String value's text (the valid inputs' Strings are ASCII).
func asciiOf(v body.Value) string {
	var b strings.Builder
	for _, h := range strings.Fields(strings.TrimPrefix(v, "s:")) {
		n, _ := strconv.ParseUint(h, 16, 16)
		b.WriteRune(rune(n))
	}
	return b.String()
}

// makerParams checks a maker's parameters as objectMaker does: primitives and Strings, or references with object
// samples, whose D spellings and imports it returns; ok false when one can't be built.
func (ix *oracleIndex) makerParams(m *ir.Node) (params []body.JType, names map[string]string, imports []string, ok bool) {
	l := ix.l
	names = map[string]string{}
	for _, p := range javaParams(m) {
		pt := jtypeOf(p.Type)
		params = append(params, pt)
		switch {
		case simple(pt):
		case pt.Kind == body.Ref:
			pl := l.types[pt.Name]
			if _, has := ix.objectSample(pt); !has || pl == nil || strings.ContainsAny(p.DType, "!(") {
				return nil, nil, nil, false
			}
			sample, _ := ix.objectSample(pt)
			for _, id := range append([]string{pt.Name}, ix.sampleTypes(sample)...) {
				if sl := l.types[id]; sl != nil && names[id] == "" {
					spelled, imp := l.calls.spelled(sl)
					names[id] = spelled
					if name, symbol, found := strings.Cut(imp, "="); found && strings.Contains(symbol, ".") {
						imports = append(imports, "import "+headPart(symbol)+" : "+name+";")
					}
				}
			}
		default:
			return nil, nil, nil, false
		}
	}
	if params == nil {
		params = []body.JType{}
	}
	return params, names, imports, true
}

// factoryMaker is, for a class neither a constructor of primitives and Strings nor objectMaker's makes, a compiled
// static factory of the class that returns it (a public or package one: the replay calls it through the class's
// name, where a private head of its overload set would hide), its parameters built as objectMaker's are; the names
// factorySample prefers first, then the fewest parameters.
func (ix *oracleIndex) factoryMaker(t *ir.Node, lt *libType, ob *oracleBody) *classMember {
	self := "L" + strings.ReplaceAll(lt.id, ".", "/") + ";"
	rank := factoryRank
	var best *classMember
	var bestNames map[string]string
	var bestImports []string
	for _, m := range t.Members {
		if m.K != "Method" || m.Role == "ctor" || !hasWord(m.Mods, "static") || hasWord(m.Mods, "private") ||
			hasWord(m.Mods, "protected") || m.Body == nil || m.Body.K != "Block" || m.Body.Kind != "" ||
			erasedSig(m.Returns, nil) != self || len(m.TypeParams) > 0 || ix.l.stubs[m] != "" {
			continue
		}
		params, names, imports, ok := ix.makerParams(m)
		if !ok {
			continue
		}
		c := &classMember{element: m.Element, name: m.Name, dName: dNameOf(m), params: params}
		if best == nil || rank(c.name) < rank(best.name) || rank(c.name) == rank(best.name) && len(c.params) < len(best.params) {
			best, bestNames, bestImports = c, names, imports
		}
	}
	if best != nil {
		for k, v := range bestNames {
			ob.info.names[k] = v
		}
		ob.imports = append(ob.imports, bestImports...)
	}
	return best
}

// sampleType is the type an object sample builds (a `new:` or `call:` value's type id).
func sampleType(v body.Value) string {
	if n, ok := body.ParseNew(v); ok {
		return n.Type
	}
	if id, _, _, ok := body.ParseExpr(v); ok {
		return id
	}
	if !strings.HasPrefix(v, "call:") {
		return ""
	}
	rest := strings.TrimPrefix(v, "call:")
	id, _, _ := strings.Cut(rest, "#")
	return id
}

// sampleNames records the D spelling and import of the type an object sample builds, for the replay to spell it.
func (ix *oracleIndex) sampleNames(v body.Value, ob *oracleBody) {
	for _, id := range ix.sampleTypes(v) {
		lt := ix.l.types[id]
		if lt == nil {
			continue
		}
		spelled, imp := ix.l.calls.spelled(lt)
		if ob.info.names[id] == "" {
			ob.info.names[id] = spelled
		}
		if name, symbol, found := strings.Cut(imp, "="); found && strings.Contains(symbol, ".") {
			ob.imports = append(ob.imports, "import "+headPart(symbol)+" : "+name+";")
		}
	}
}

// sampleTypes are the types an object sample's D text names: an expression's recorded ones, else its own type.
func (ix *oracleIndex) sampleTypes(v body.Value) []string {
	if types := ix.exprTypes[v]; len(types) > 0 {
		return types
	}
	if id := sampleType(v); id != "" {
		return []string{id}
	}
	return nil
}
