// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"fmt"
	"regexp"
	"sort"
	"strconv"
	"strings"

	"flint/tools/porter/internal/ir"
)

// The whole-library compile's pre-emit analysis (ADR-038, analysis-first): rules that check the declared library
// against what D accepts before any D is written. Each rule either corrects a declaration to the rulebook's D form or
// refuses a construct (a pending member, a stub), and every finding is counted under its rule ID in the census. A D
// compile error the analysis passed is a hole in it: it is closed by a new rule here, with a test, never by patching
// the output.
//
//	CL1  R13: a member type of a generic type is printed at module level beside it (hoisted as <Outer><Name>).
//	CL2  override: a function overrides exactly when a base class of its D chain declares a virtual function of the
//	     same name and parameter types (after the base's template arguments); `override` is added or dropped to match.
//	CL3  D's package functions are never virtual: a Java package-private instance method is public in D.
//	CL4  R11: `mixin JavaObject` belongs to classes; an interface's equals and hashCode are plain declarations.
//	CL5  R8: a Java parameter named file or line takes R19's underscore beside R8's file and line.
//	CL6  R8: a Throwable's no-argument constructor takes no file and line when another constructor takes a String
//	     first (D would find `new X("m")` ambiguous); its super(...) passes __FILE__ and __LINE__.
//	CL7  decision 4: a volatile field's ProcessWord or ProcessSlot is imported from flint:conc.
//	CL8  an engine binding's D function is public in its module (libCalls.bound).
//	CL9  attrs: a constructor without an explicit this(...) or super(...) calls its base's no-argument constructor
//	     (D's implicit super()), whose attributes it meets (inferAttrs).
//	CL10 B23: an explicit super() to java.lang.Object is dropped (Object's constructor does nothing; D has no base).
//	CL11 build-time initialization (hook): a static initializer block is not emitted as a D static constructor (which
//	     runs per thread, and aborts on a module cycle); the build-time initialization workstream evaluates it.

// AnalysisFinding is one rule's count with examples.
type AnalysisFinding struct {
	Rule     string   `json:"rule"`
	Title    string   `json:"title"`
	Count    int      `json:"count"`
	Examples []string `json:"examples,omitempty"`
}

var analysisTitles = map[string]string{
	"CL1":  "R13 member type of a generic type hoisted to module level",
	"CL2+": "override added (a base class declares the function)",
	"CL2-": "override dropped (no base class declares the function)",
	"CL3":  "package-private instance method public in D (D package functions are not virtual)",
	"CL4":  "R11 JavaObject mixin dropped from an interface",
	"CL5":  "R8 Java parameter named file or line renamed",
	"CL6":  "R8 Throwable constructor without file and line (another one's String would bind to file)",
	"CL7":  "decision 4 ProcessWord/ProcessSlot import",
	"CL8":  "engine binding to a function that isn't public",
	"CL9":  "constructor meets its base's implicit super() attributes",
	"CL10": "explicit super() to java.lang.Object dropped",
	"CL11": "static initializer block left to build-time initialization",
}

type analysis struct {
	l        *library
	findings map[string]*AnalysisFinding
	all      []Finding // every finding, in order (flint.findings/1)
}

func (a *analysis) note(rule, example string) {
	a.all = append(a.all, Finding{Rule: rule, Element: example})
	f := a.findings[rule]
	if f == nil {
		f = &AnalysisFinding{Rule: rule, Title: analysisTitles[rule]}
		a.findings[rule] = f
	}
	f.Count++
	if len(f.Examples) < 5 {
		f.Examples = append(f.Examples, example)
	}
}

// list is the findings by rule.
func (a *analysis) list() []*AnalysisFinding {
	var out []*AnalysisFinding
	for _, f := range a.findings {
		out = append(out, f)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Rule < out[j].Rule })
	return out
}

// eachType visits every declared type of a corpus.
func eachType(st *ir.State, visit func(u *ir.Unit, t *ir.Node)) {
	var walk func(u *ir.Unit, t *ir.Node)
	walk = func(u *ir.Unit, t *ir.Node) {
		if t.DKind == "" {
			return
		}
		visit(u, t)
		for _, m := range t.Members {
			if m.K == "Type" {
				walk(u, m)
			}
		}
	}
	for _, u := range st.Corpus.Units {
		for _, d := range u.Decls {
			if d.K == "Type" {
				walk(u, d)
			}
		}
	}
}

func removeWord(list []string, w string) []string {
	var out []string
	for _, x := range list {
		if x != w {
			out = append(out, x)
		}
	}
	return out
}

// analyzeDecls runs the declaration rules on the final declared corpus, before any body is lowered.
func (l *library) analyzeDecls() {
	a := l.analysis
	st := l.final
	l.fillInStackTraceRoots()
	l.throwableRoots = map[*ir.Node]bool{}
	l.throwableMembersRoots()
	eachType(st, func(u *ir.Unit, t *ir.Node) {
		lt := l.types[libCanonical(strings.TrimPrefix(t.Sym, "T:"))]
		// CL4
		if t.DKind == "interface" && hasWord(t.Mixins, "JavaObject") {
			t.Mixins = removeWord(t.Mixins, "JavaObject")
			a.note("CL4", t.Element)
		}
		// CL11
		var kept []*ir.Node
		for _, m := range t.Members {
			if m.K == "Init" && m.Static {
				a.note("CL11", t.Element)
				continue
			}
			kept = append(kept, m)
		}
		t.Members = kept
		throwable := lt != nil && l.throwable(lt)
		stringFirst := false
		for _, m := range t.Members {
			if m.K == "Method" && m.Role == "ctor" && len(m.Params) > 0 && m.Params[0].Type == "Ljava/lang/String;" {
				stringFirst = true
			}
		}
		for _, m := range t.Members {
			switch m.K {
			case "Field":
				// CL7
				if m.Storage == ir.StorageAtomic {
					switch {
					case strings.Contains(m.DType, "ProcessWord"):
						addImportEntry(t, "ProcessWord=flint.conc.word.ProcessWord")
					case strings.Contains(m.DType, "ProcessSlot"):
						addImportEntry(t, "ProcessSlot=flint.conc.slot.ProcessSlot")
					}
					a.note("CL7", m.Element)
				}
			case "Method":
				if m.Origin == "mandated" || m.Origin == "implicit" {
					continue
				}
				// CL3
				if m.Role == "method" && !hasWord(m.Mods, "static") && hasWord(m.DMods, "package") {
					m.DMods = removeWord(m.DMods, "package")
					a.note("CL3", m.Element)
				}
				if !throwable || m.Role != "ctor" {
					continue
				}
				r8 := false
				for _, p := range m.Params {
					if p.Implicit && (p.Local == "F" || p.Local == "N") {
						r8 = true
					}
				}
				if !r8 {
					continue
				}
				// CL6: a constructor whose Java parameters another constructor's continue with a String would take
				// that String as R8's file (`new X("a", "b")` matches both): it keeps no file and line
				javaParams := 0
				for _, p := range m.Params {
					if !(p.Implicit && (p.Local == "F" || p.Local == "N")) {
						javaParams++
					}
				}
				// C3: the no-argument constructor keeps them, printed as R8's two declarations (a template, which
				// `new X("a")` never prefers over the (String) constructor, and protected this(size_t line, string file))
				if len(m.Params) == 2 && stringFirst && javaParams > 0 {
					var java []*ir.Node
					for _, p := range m.Params {
						if !(p.Implicit && (p.Local == "F" || p.Local == "N")) {
							java = append(java, p)
						}
					}
					m.Params = java
					a.note("CL6", m.Element)
					continue
				}
				// CL5
				for _, p := range m.Params {
					if !p.Implicit && (dNameOf(p) == "file" || dNameOf(p) == "line") {
						p.DName = dNameOf(p) + "_"
						a.note("CL5", m.Element)
					}
				}
			}
		}
	})
	l.checkJavaObject()
	l.throwableAmbiguity()
	l.rootOverlay()
	l.enumOverlays()
	l.checkAtomics()
	l.checkScopes()
	l.checkMixins()
	l.implementAbstracts()
	l.checkOverrides()
	l.checkForwarders()
	l.overloadAliases()
	l.interfaceOverloadAliases()
	l.checkInstanceCollisions()
}

// ---- CL2: overrides ----

// dfunc is a virtual D function a base declares.
type dfunc struct {
	params []string
	final  bool
	ret    string
	node   *ir.Node
}

var libWordRe = regexp.MustCompile(`[A-Za-z_][A-Za-z0-9_]*`)

// templateArgsOf splits a D base spelling's template arguments: "AbstractMap!(K, V)" -> [K V], "List!E" -> [E].
func templateArgsOf(base string) (string, []string) {
	name, rest, ok := strings.Cut(base, "!")
	if !ok {
		return base, nil
	}
	if !strings.HasPrefix(rest, "(") {
		return name, []string{rest}
	}
	rest = strings.TrimSuffix(strings.TrimPrefix(rest, "("), ")")
	return name, splitTop(rest)
}

// splitTop splits at commas outside parentheses and brackets.
func splitTop(s string) []string {
	var out []string
	depth, start := 0, 0
	for i, c := range s {
		switch c {
		case '(', '[':
			depth++
		case ')', ']':
			depth--
		case ',':
			if depth == 0 {
				out = append(out, strings.TrimSpace(s[start:i]))
				start = i + 1
			}
		}
	}
	if strings.TrimSpace(s[start:]) != "" {
		out = append(out, strings.TrimSpace(s[start:]))
	}
	return out
}

// substitute replaces a template's parameters by their arguments in a D type.
func substitute(t string, subst map[string]string) string {
	if len(subst) == 0 {
		return t
	}
	idx := libWordRe.FindAllStringIndex(t, -1)
	var b strings.Builder
	last := 0
	for _, ix := range idx {
		w := t[ix[0]:ix[1]]
		r, ok := subst[w]
		if !ok || ix[0] > 0 && t[ix[0]-1] == '.' {
			continue
		}
		b.WriteString(t[last:ix[0]])
		if ix[0] > 0 && t[ix[0]-1] == '!' && !singleWord(r) {
			r = "(" + r + ")" // a template argument that isn't one token takes parentheses
		}
		b.WriteString(r)
		last = ix[1]
	}
	b.WriteString(t[last:])
	return b.String()
}

func paramTypes(m *ir.Node) []string {
	var out []string
	for _, p := range m.Params {
		out = append(out, normType(p.DType))
	}
	return out
}

var qualifiedRe = regexp.MustCompile(`\b(?:[a-z_][a-z0-9_]*\.)+([A-Z])`)

// normType is a D type as the analysis compares it: one space after commas, no module qualification (CL18).
func normType(t string) string {
	t = qualifiedRe.ReplaceAllString(t, "$1")
	t = strings.Join(strings.Fields(t), " ")
	return strings.ReplaceAll(strings.ReplaceAll(t, ", ", ","), ",", ", ")
}

// druntimeVirtuals are druntime's Object's virtual functions (and Throwable's toString).
var druntimeVirtuals = map[string][]string{"toString": nil, "toHash": nil, "opEquals": {"Object"}, "opCmp": {"Object"}}

// baseFunctions are the virtual functions a class's D base chain declares, by name, in the class's own spelling.
func (l *library) baseFunctions(t *ir.Node) map[string][]dfunc {
	out := map[string][]dfunc{}
	for name, ps := range druntimeVirtuals {
		out[name] = append(out[name], dfunc{params: ps})
	}
	cur := t
	subst := map[string]string{}
	for depth := 0; depth < 32; depth++ {
		if cur.DKind != "class" || len(cur.Bases) == 0 || cur.Super == "" {
			return out // ADR-038 decision 2: a class's chain runs through the compiled root class Object_
		}
		sup := l.typeOfSig(cur.Super)
		if sup == nil {
			return out
		}
		bn := l.calls.nodes[sup.id]
		if bn == nil || bn.DKind != "class" {
			return out
		}
		_, args := templateArgsOf(cur.Bases[0])
		next := map[string]string{}
		for i, tp := range bn.TypeParams {
			if i < len(args) {
				next[dNameOf(tp)] = substitute(args[i], subst)
			}
		}
		subst = next
		add := func(m *ir.Node) {
			if m.K != "Method" || m.Role != "method" || hasWord(m.Mods, "static") || hasWord(m.DMods, "private") ||
				hasWord(m.DMods, "package") || len(m.TypeParams) > 0 {
				return
			}
			var ps []string
			for _, p := range paramTypes(m) {
				ps = append(ps, substitute(p, subst))
			}
			out[dNameOf(m)] = append(out[dNameOf(m)], dfunc{params: ps, final: hasWord(m.DMods, "final"),
				ret: normType(substitute(m.DType, subst)), node: m})
		}
		for _, m := range bn.Members {
			add(m)
		}
		// R3: the interfaces' default methods a base mixes in are its own virtual functions
		for _, mixin := range bn.Mixins {
			mbase, ok := mixinBase(mixin)
			if !ok {
				continue
			}
			iname, iargs := templateArgsOf(mbase)
			for _, it := range bn.Interfaces {
				il := l.typeOfSig(it)
				if il == nil || lastPart(il.dname) != lastPart(iname) {
					continue
				}
				in := l.calls.nodes[il.id]
				if in == nil {
					continue
				}
				isub := map[string]string{}
				for i, tp := range in.TypeParams {
					if i < len(iargs) {
						isub[dNameOf(tp)] = substitute(substitute(iargs[i], next), nil)
					}
				}
				for _, m := range in.Members {
					if m.K == "Method" && hasWord(m.Mods, "default") && !hasWord(m.Mods, "static") {
						var ps []string
						for _, p := range paramTypes(m) {
							ps = append(ps, substitute(substitute(p, isub), subst))
						}
						out[dNameOf(m)] = append(out[dNameOf(m)], dfunc{params: ps,
							ret: normType(substitute(substitute(m.DType, isub), subst)), node: m})
					}
				}
			}
		}
		cur = bn
	}
	return out
}

func sameParams(a, b []string) bool {
	if len(a) != len(b) {
		return false
	}
	for i := range a {
		if normType(a[i]) != normType(b[i]) {
			return false
		}
	}
	return true
}

// checkOverrides is CL2 over every class.
func (l *library) checkOverrides() {
	a := l.analysis
	defer func() { l.bounds = nil }()
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		if t.DKind != "class" {
			return
		}
		l.bounds = l.typeParamBounds(t)
		bases := l.baseFunctions(t)
		var ifaces []dsig
		l.interfaceFunctions(t, map[string]string{}, map[string]bool{}, &ifaces, map[string]bool{})
		for _, m := range t.Members {
			if m.K != "Method" || m.Role != "method" || m.Origin == "mandated" || hasWord(m.Mods, "static") ||
				len(m.TypeParams) > 0 {
				continue
			}
			found := false
			var match *dfunc
			for i, f := range bases[dNameOf(m)] {
				if sameParams(f.params, paramTypes(m)) {
					found = true
					match = &bases[dNameOf(m)][i]
				}
			}
			// CL2c: D's return covariance is a class's to its bases: the function returns the most specific of the
			// return types its bases and re-listed interfaces require, else theirs
			rets := []string{normType(m.DType)}
			for _, f := range bases[dNameOf(m)] {
				if f.ret != "" && sameParams(f.params, paramTypes(m)) {
					rets = append(rets, f.ret)
				}
			}
			for _, f := range ifaces {
				if f.name == dNameOf(m) && sameParams(f.params, paramTypes(m)) && f.ret != "" {
					rets = append(rets, normType(f.ret))
				}
			}
			best := l.mostSpecific(rets)
			if best == "" && len(rets) > 1 {
				best = rets[1] // no return type is covariant to all: the base class's (else the interface's) wins
			}
			if best != "" && best != rets[0] {
				a.note("CL2c", m.Element)
				if l.widened == nil {
					l.widened = map[string]bool{}
				}
				l.widened[m.Sym] = true
				m.DType = best
				l.importWords(t, best)
				if m.Body != nil && m.Body.Kind == "" {
					l.stubLater = append(l.stubLater, [2]*ir.Node{t, m})
				}
			}
			_ = match
			has := hasWord(m.DMods, "override")
			switch {
			case found && !has && !hasWord(m.DMods, "private"):
				m.DMods = insertOverride(m.DMods)
				a.note("CL2+", m.Element)
			case !found && has:
				m.DMods = removeWord(m.DMods, "override")
				a.note("CL2-", m.Element)
			}
		}
	})
}

// insertOverride puts override where the members pass writes it: after the visibility and static words.
func insertOverride(mods []string) []string {
	var out []string
	placed := false
	for _, w := range mods {
		if !placed && (w == "abstract" || w == "final") {
			out = append(out, "override")
			placed = true
		}
		out = append(out, w)
	}
	if !placed {
		out = append(out, "override")
	}
	return out
}

// ---- CL1: hoisting ----

// hoist moves every hoisted member type to module level, after its unit's top-level type.
func (l *library) hoist() {
	for _, u := range l.final.Corpus.Units {
		if len(u.Decls) == 0 || u.Decls[0].K != "Type" || u.Decls[0].DKind == "" {
			continue
		}
		var moved []*ir.Node
		var walk func(t *ir.Node)
		walk = func(t *ir.Node) {
			var kept []*ir.Node
			for _, m := range t.Members {
				if m.K == "Type" {
					walk(m)
					if lt := l.types[libCanonical(strings.TrimPrefix(m.Sym, "T:"))]; lt != nil && lt.hoisted &&
						m.DKind != "" {
						moved = append(moved, m)
						l.analysis.note("CL1", lt.id)
						continue
					}
				}
				kept = append(kept, m)
			}
			t.Members = kept
		}
		walk(u.Decls[0])
		u.Decls = append(u.Decls, moved...)
	}
}

// ---- CL10 and CL6's bodies ----

// dropObjectSuper is CL10, before a constructor is lowered.
func (l *library) dropObjectSuper(t, m *ir.Node) {
	if m.Body == nil || m.Body.K != "Block" || t.Super != "" && t.Super != "Ljava/lang/Object;" {
		return
	}
	var kept []*ir.Node
	for _, s := range m.Body.Stmts {
		if s.K == "CtorCall" && s.Kind == "super" && strings.HasPrefix(s.Sym, "M:java.lang.Object.<init>(") {
			if !s.Implicit {
				l.analysis.note("CL10", m.Element)
			}
			continue
		}
		kept = append(kept, s)
	}
	m.Body.Stmts = kept
}

// fileLineWords is CL6 after lowering: a constructor without R8's own file and line passes D's.
func fileLineWords(m *ir.Node) {
	for _, p := range m.Params {
		if p.Implicit && (p.Local == "F" || p.Local == "N") {
			return
		}
	}
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		if n.K == "CtorCall" {
			for _, a := range n.Args {
				if a.K == "DSym" && a.Callee == "file" {
					a.Callee = "__FILE__"
				}
				if a.K == "DSym" && a.Callee == "line" {
					a.Callee = "__LINE__"
				}
			}
		}
		return true
	})
}

// ---- CL12–CL16 ----

func init() {
	analysisTitles["CL29"] = "a synthesized function declared under static if: it collides with another in an instance"
	analysisTitles["CL29?"] = "two Java functions collide in an instance (no rule yet)"
	analysisTitles["CL21a"] = "no forwarder: the base declares the function abstract (stub or abstract instead)"
	analysisTitles["CL30"] = "a protected member another module reaches from a non-subclass is public in D"
	analysisTitles["CL31"] = "body stubbed: it uses the value of a call whose D result CL2c widened"
	analysisTitles["CL32"] = "engine binding unusable: its D function speaks a hand-written type the tree compiles"
	analysisTitles["CL21r"] = "no forwarder: the base's result is wider than the interface's (stub instead)"
	analysisTitles["CL33"] = "stub of a function the D base chain leaves abstract in a concrete class"
	analysisTitles["CL34"] = "body stubbed: this(...) would resolve to the calling constructor (Java's upcast dropped)"
	analysisTitles["CL35"] = "body stubbed: R23's Any compared with is, cast to a class, or an Any[] from another array"
	analysisTitles["CL36"] = "body stubbed: `new` of a template without arguments (a Java raw type)"
	analysisTitles["CL37"] = "body stubbed: an instance of a template passed or returned where another instance is expected"
	analysisTitles["CL38"] = "a constant of a generic type spelled through its Object instance"
	analysisTitles["CL39"] = "no Object probe: Object breaks a type parameter's Java bound (only the tree's own instances check the template)"
	analysisTitles["CL40"] = "R8: a Throwable constructor without file and line (its (String) would match another's (String, String))"
	analysisTitles["CL41"] = "body stubbed: a body helper's name is shadowed by the class's own member"
	analysisTitles["CL42"] = "body stubbed: null compared with or returned for a type parameter an instance binds to a value type"
	analysisTitles["CL26p"] = "copied default method stubbed: it calls the interface's private member"
	analysisTitles["CL43"] = "body stubbed: it names its outer instance from a type D declares at module level (R13 hoisted)"
	analysisTitles["CL44"] = "a local class's function says @safe (D infers nothing for it)"
	analysisTitles["CL45"] = "a local class implements its interfaces: Defaults mixins, Object's equals and hashCode, stubs"
	analysisTitles["CL46"] = "body stubbed: an argument converts to two overloads' parameters (D finds the call ambiguous)"
	analysisTitles["CL47"] = "body stubbed: its local class would implement one function with two incompatible results"
	analysisTitles["CL48"] = "an import only function bodies need is declared in those bodies"
	analysisTitles["CL49"] = "body stubbed by the IR's library-mode conversion check (an array, null or string where Any or a class is expected)"
	analysisTitles["CL28"] = "R11 JavaObject mixin dropped: no equals(Object) in the class or its D chain"
	analysisTitles["CL27"] = "body stubbed: it calls a member template D can't infer a template argument of"
	analysisTitles["CL26"] = "a default method copied into a class that overrides another default of the same interface"
	analysisTitles["CL26m"] = "R3 Defaults mixin split: the class declares one of its functions itself"
	analysisTitles["CL25"] = "a default method's body names the class's members through this, " +
		"the interface's statics through it"
	analysisTitles["CL22"] = "a final base function a forwarder overrides is virtual in D"
	analysisTitles["CL2c"] = "override's return type isn't D-covariant: it takes the base's"
	analysisTitles["CL73"] = "a throwable's constructor or non-virtual member converting a float or double to a String is a ()-template (C13b)"
	analysisTitles["CL75"] = "a class whose statics need its initializer at run time gets Java's <clinit> (JLS 12.4): once, in order, recursion-safe, failures as ExceptionInInitializerError then NoClassDefFoundError"
	analysisTitles["CL76"] = "a lambda's capture is named by its declaration in the function, not by a lowered class's parameter"
	analysisTitles["CL77"] = "M6: a static final the library's call facts fold to compile-time-evaluated bindings is a manifest constant"
	analysisTitles["CL78"] = "an enum's own constants are build-time snapshot objects (Enum's name and ordinal set by its snapshot constructor)"
	analysisTitles["CL79"] = "new float, double or char arrays are zeroed as Java's (the tree's runtime zeroed)"
	analysisTitles["CL80"] = "an integral constant Java widens to float or double is cast (D's implicit conversion needs an exact value)"
	analysisTitles["CL74"] = "an enum constructor takes javac's synthetic name and ordinal and passes them to Enum's; each constant's new passes its own"
	analysisTitles["CL72"] = "a B45 lazy static whose pure constructor may throw has a getter that isn't nothrow (round 8)"
	analysisTitles["CL71"] = "a binding reads or stores the receiver's field path (engines-6's file natives: fd.fd), a private field of another module printed package"
	analysisTitles["CL70"] = "each compiled class answers getClass().getName() with javac's binary name (javaClassName_)"
	analysisTitles["CL69"] = "java.lang.Thread registers the engine's thread factory at startup and attaches threads as HotSpot does (M4)"
	analysisTitles["CL68"] = "an engine binding's result cast to a compiled class (M4: Thread.currentThread)"
	analysisTitles["CL67"] = "an engine binding whose D result isn't an array where Java returns one is refused"
	analysisTitles["CL66"] = "a throwable's static or private member spells a non-throwable class in its signature lazily (imported!)"
	analysisTitles["CL65"] = "a call through the type's name targets a displaced overload head, which D would have skipped (CL64)"
	analysisTitles["CL64"] = "a mixed-visibility overload set is printed with a most visible member first: C.f(args) skips a less visible head"
	analysisTitles["CL63"] = "a throwable's (string, typeof(null)) constructor: new X(\"msg\", null) picks the cause form (R8)"
	analysisTitles["CL62"] = "a Throwable class over druntime's declares Java's Throwable members (C2: ThrowableMembers)"
	analysisTitles["CL61"] = "the topmost class declaring fillInStackTrace calls it in its constructors, as Java's Throwable does (R8)"
	analysisTitles["CL60"] = "an engine binding that throws is called through the tree's boundary (M2: compiled exceptions)"
	analysisTitles["CL59"] = "body stubbed: it catches a subclass of java.lang.Error, which D's @safe code can't"
	analysisTitles["CL58"] = "a Java element library.json lists as an intrinsic calls the compiled tree's runtime"
	analysisTitles["CL57"] = "instance initializers run in each constructor that doesn't start with this(...), after super(...)"
	analysisTitles["CL56"] = "an interface with default methods gets an adapter class its lambdas and local classes extend"
	analysisTitles["CL55"] = "a body converting a type variable to Object_ is a stub in instances with no D conversion"
	analysisTitles["CL54"] = "a class given a snapshot constructor keeps an explicit default constructor"
	analysisTitles["CL53"] = "a Java enum is a class: values() and valueOf(String) overlays, constants built at build time"
	analysisTitles["CL50"] = "the compiled root class carries R11 (opEquals, toHash) and its native hashCode and toString"
	analysisTitles["CL21"] = "forwarder to the base's implementation of a re-listed interface's function"
	analysisTitles["CL15a"] = "abstract declaration of an interface function an abstract class leaves unimplemented"
	analysisTitles["CL18"] = "a simple name the module binds to another symbol is spelled through its module"
	analysisTitles["CL19"] = "a declaration that names a type parameter out of its scope is pending"
	analysisTitles["CL20"] = "overload alias for the base overloads a declaration would hide"
	analysisTitles["CL17"] = "B45 lazy static pending: its constructor isn't pure nothrow"
	analysisTitles["CL12"] = "javac's mandated member not printed (D's implicit default constructor stands in)"
	analysisTitles["CL13"] = "stub constructor delegates to a base constructor (the base has no no-argument D constructor)"
	analysisTitles["CL14"] = "R3 Defaults mixin dropped (no Defaults, a base class mixes it, or a base declares the name)"
	analysisTitles["CL14i"] = "R3 Defaults mixin's imports given to the class that mixes it in"
	analysisTitles["CL15"] = "stub implementation of an interface function nothing implements (pending in a base)"
	analysisTitles["CL16"] = "volatile field whose D type ProcessSlot can't hold is pending (decision 4)"
}

// dsig is a D function signature in a class's own spelling.
type dsig struct {
	name    string
	ret     string
	params  []string
	element string
	from    string // the interface it comes from (D spelling)
}

// libTypeOfBase finds the corpus type a D base spelling of t names, among t's Java supertypes.
func (l *library) libTypeOfBase(t *ir.Node, base string) *libType {
	name, _ := templateArgsOf(base)
	name = lastPart(name)
	for _, s := range append([]string{t.Super}, t.Interfaces...) {
		if lt := l.typeOfSig(s); lt != nil && lt.dname == name {
			return lt
		}
	}
	return nil
}

// substFor is the template substitution of a base node from its D spelling, under an outer substitution.
func substFor(node *ir.Node, base string, outer map[string]string) map[string]string {
	_, args := templateArgsOf(base)
	out := map[string]string{}
	for i, tp := range node.TypeParams {
		if i < len(args) {
			out[dNameOf(tp)] = substitute(args[i], outer)
		}
	}
	return out
}

// interfaceFunctions are the abstract and default functions of every interface a type implements, transitively, in
// the type's own spelling.
func (l *library) interfaceFunctions(t *ir.Node, subst map[string]string, seen map[string]bool, out *[]dsig,
	defaults map[string]bool) {
	for _, b := range t.Bases {
		lt := l.libTypeOfBase(t, b)
		if lt == nil {
			continue
		}
		n := l.calls.nodes[lt.id]
		if n == nil || n.DKind != "interface" {
			continue
		}
		sub := substFor(n, b, subst)
		key := lt.id + "!" + strings.Join(sortedVals(sub), ",")
		if seen[key] {
			continue
		}
		seen[key] = true
		for _, m := range n.Members {
			if m.K != "Method" || m.Role != "method" || hasWord(m.Mods, "static") || len(m.TypeParams) > 0 ||
				hasWord(m.Mods, "private") {
				continue
			}
			s := dsig{name: dNameOf(m), ret: substitute(m.DType, sub), element: m.Element, from: lt.id}
			for _, p := range paramTypes(m) {
				s.params = append(s.params, normType(substitute(p, sub)))
			}
			*out = append(*out, s)
			if hasWord(m.Mods, "default") && m.Body != nil {
				defaults[s.name+"("+strings.Join(s.params, ",")+")"] = true
			}
		}
		l.interfaceFunctions(n, sub, seen, out, defaults)
	}
}

func sortedVals(m map[string]string) []string {
	var keys []string
	for k := range m {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	var out []string
	for _, k := range keys {
		out = append(out, k+"="+m[k])
	}
	return out
}

// classFunctions are the functions a class has: its own, its base classes', and the defaults its mixins and its
// bases' mixins bring, by name(params).
func (l *library) classFunctions(t *ir.Node) map[string]bool {
	out := map[string]bool{}
	cur, subst := t, map[string]string{}
	for depth := 0; cur != nil && depth < 32; depth++ {
		for _, m := range cur.Members {
			if m.K == "Method" && m.Role == "method" && !hasWord(m.Mods, "static") {
				var ps []string
				for _, p := range paramTypes(m) {
					ps = append(ps, substitute(p, subst))
				}
				out[dNameOf(m)+"("+normType(strings.Join(ps, ","))+")"] = true
			}
		}
		for _, mixin := range cur.Mixins {
			base, ok := mixinBase(mixin)
			if !ok {
				continue
			}
			lt := l.libTypeOfBase(cur, base)
			if lt == nil {
				continue
			}
			n := l.calls.nodes[lt.id]
			if n == nil {
				continue
			}
			sub := substFor(n, base, subst)
			for _, m := range n.Members {
				if m.K == "Method" && hasWord(m.Mods, "default") && m.Body != nil {
					var ps []string
					for _, p := range paramTypes(m) {
						ps = append(ps, substitute(p, sub))
					}
					out[dNameOf(m)+"("+normType(strings.Join(ps, ","))+")"] = true
				}
			}
		}
		if cur.DKind != "class" || len(cur.Bases) == 0 {
			break
		}
		sup := l.typeOfSig(cur.Super)
		if sup == nil {
			break
		}
		n := l.calls.nodes[sup.id]
		if n == nil || n.DKind != "class" {
			break
		}
		subst = substFor(n, cur.Bases[0], subst)
		cur = n
	}
	return out
}

// hasDefaults reports whether an interface's D declaration prints `mixin template Defaults` (a default method with a
// body).
func hasDefaults(n *ir.Node) bool {
	for _, m := range n.Members {
		if m.K == "Method" && hasWord(m.Mods, "default") && m.Body != nil {
			return true
		}
	}
	return false
}

// baseMixes reports whether a base class of t mixes an interface's Defaults in, or declares a function of a name the
// interface's defaults declare.
func (l *library) baseConflict(t *ir.Node, iface *ir.Node, ilt *libType) bool {
	names := map[string]bool{}
	for _, m := range iface.Members {
		if m.K == "Method" && hasWord(m.Mods, "default") && m.Body != nil {
			names[dNameOf(m)] = true
		}
	}
	cur := t
	for depth := 0; depth < 32; depth++ {
		sup := l.typeOfSig(cur.Super)
		if sup == nil || cur.DKind != "class" {
			return false
		}
		n := l.calls.nodes[sup.id]
		if n == nil || n.DKind != "class" {
			return false
		}
		for _, mixin := range n.Mixins {
			if base, ok := mixinBase(mixin); ok && l.libTypeOfBase(n, base) == ilt {
				return true
			}
		}
		for _, m := range n.Members {
			if m.K == "Method" && names[dNameOf(m)] && !hasWord(m.Mods, "static") {
				return true
			}
		}
		// a default a base mixes in from another interface: mixing this one in would override it implicitly
		for _, mixin := range n.Mixins {
			base, ok := mixinBase(mixin)
			if !ok {
				continue
			}
			if blt := l.libTypeOfBase(n, base); blt != nil {
				if bn := l.calls.nodes[blt.id]; bn != nil {
					for _, m := range bn.Members {
						if m.K == "Method" && hasWord(m.Mods, "default") && m.Body != nil && names[dNameOf(m)] {
							return true
						}
					}
				}
			}
		}
		cur = n
	}
	return false
}

// checkMixins is CL14 on every class, then CL15.
func (l *library) checkMixins() {
	for round := 0; round < 6; round++ {
		before := l.census.synthesized
		if !l.checkMixinsOnce() && l.census.synthesized == before {
			return
		}
	}
}

// checkMixinsOnce is one round of CL14 and CL15; it reports whether CL14 dropped a mixin a generated member of a
// base now conflicts with.
func (l *library) checkMixinsOnce() bool {
	a := l.analysis
	dropped := false
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		if t.DKind != "class" {
			return
		}
		var kept []string
		for _, mixin := range t.Mixins {
			// a generic interface's Defaults is rewritten to `I!(args).Defaults!(args)` below: later rounds check it
			// again, since a base may have gained a conflicting member meanwhile (G9: V2 on the mixin's instance)
			ibase, isDefaults := mixinBase(mixin)
			if !isDefaults {
				kept = append(kept, mixin)
				continue
			}
			lt := l.libTypeOfBase(t, ibase)
			var n *ir.Node
			if lt != nil {
				n = l.calls.nodes[lt.id]
			}
			if n == nil || !hasDefaults(n) || l.baseConflict(t, n, lt) {
				a.note("CL14", t.Element+": "+mixin)
				dropped = true
				continue
			}
			if l.splitDefaults(t, mixin, n) {
				for _, imp := range n.Imports {
					addForcedImport(t, imp)
				}
				dropped = true
				continue
			}
			// the generic Defaults takes the interface's arguments (Printer.DefaultsParams)
			if len(n.TypeParams) > 0 && !strings.Contains(mixin, ".Defaults!(") {
				base := ibase
				name, args := templateArgsOf(base)
				mixin = name + "!(" + strings.Join(args, ", ") + ").Defaults!(" + strings.Join(args, ", ") + ")"
			}
			kept = append(kept, mixin)
			for _, imp := range n.Imports {
				addForcedImport(t, imp)
			}
			a.note("CL14i", t.Element+": "+mixin)
		}
		t.Mixins = kept
	})
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		if t.DKind != "class" {
			return
		}
		var want []dsig
		l.interfaceFunctions(t, map[string]string{}, map[string]bool{}, &want, map[string]bool{})
		have := l.ownFunctions(t)
		inherited := l.classFunctions(t)
		finalIn := l.finalFunctions(t)
		abstract := hasWord(t.DMods, "abstract")
		for _, s := range want {
			key := s.name + "(" + normType(strings.Join(s.params, ",")) + ")"
			if have[key] {
				continue
			}
			have[key] = true
			m := &ir.Node{K: "Method", Role: "method", Name: s.name, DName: s.name, DType: s.ret,
				Element: s.element + "@" + strings.TrimPrefix(t.Sym, "T:"), Implicit: true, By: "compile-library"}
			var names []string
			for i, p := range s.params {
				m.Params = append(m.Params, &ir.Node{K: "Param", Name: "p" + fmt.Sprint(i), DName: "p" + fmt.Sprint(i),
					DType: p, Implicit: true})
				names = append(names, "p"+fmt.Sprint(i))
			}
			if from := l.types[s.from]; from != nil {
				if fn := l.calls.nodes[from.id]; fn != nil {
					for _, imp := range fn.Imports {
						addForcedImport(t, imp) // the interface's spellings of the signature
					}
				}
			}
			if inherited[key] && l.validating() && !l.forwardable(t, s) {
				// G9 (V11): the base's result is wider than the interface's, so `return super.f(...)` can't convert
				inherited[key] = false
				a.note("CL21r", m.Element)
			}
			if inherited[key] && l.validating() && l.abstractInBase(t, key) {
				// G9 (V3): the base declares it abstract, so there is no implementation to forward to
				inherited[key] = false
				a.note("CL21a", m.Element)
			}
			if inherited[key] && finalIn[key] {
				// CL22: the forwarder overrides it, so D's declaration of the base's final function is virtual
				for _, f := range l.baseFunctions(t)[s.name] {
					if f.final && sameParams(f.params, s.params) && f.node != nil {
						f.node.DMods = removeWord(f.node.DMods, "final")
						a.note("CL22", f.node.Element)
					}
				}
			}
			if inherited[key] {
				// CL21: D wants a re-listed interface's functions in the class itself; the base's implementation
				// is Java's, so the class forwards to it
				call := "super." + s.name + "(" + strings.Join(names, ", ") + ");"
				if s.ret != "void" {
					call = "return " + call
				}
				m.Body = &ir.Node{K: "Block", Kind: "lines", Names: []string{call}, Implicit: true}
				t.Members = append(t.Members, m)
				l.census.synthesized++
				a.note("CL21", m.Element)
				continue
			}
			if abstract {
				m.DMods = []string{"abstract"}
				t.Members = append(t.Members, m)
				a.note("CL15a", m.Element)
				continue
			}
			m.Body = stubBody("CL15: " + s.element + " is pending where " + t.Element + " would inherit it")
			if from := l.types[s.from]; from != nil {
				if fn := l.calls.nodes[from.id]; fn != nil {
					for _, imp := range fn.Imports {
						addForcedImport(t, imp) // the interface's spellings of the signature
					}
				}
			}
			addImportEntry(t, "compilerStub="+l.stubHelper()+".compilerStub")
			t.Members = append(t.Members, m)
			l.census.synthesized++
			a.note("CL15", m.Element)
		}
	})
	return dropped
}

// addForcedImport records an import a mixin's body needs: kept even though the class's own text doesn't name it.
func addForcedImport(t *ir.Node, entry string) {
	addImportEntry(t, "!"+entry)
}

// checkAtomics is CL16: ProcessSlot holds a class reference only.
func (l *library) checkAtomics() {
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		for i, m := range t.Members {
			if m.K != "Field" || m.Storage != ir.StorageAtomic || !strings.Contains(m.DType, "ProcessSlot") {
				continue
			}
			inner := strings.TrimSuffix(strings.TrimPrefix(strings.TrimPrefix(m.DType, "shared "), "ProcessSlot!"), ")")
			inner = strings.TrimPrefix(inner, "(")
			if strings.HasSuffix(inner, "]") || inner == "string" || strings.HasPrefix(inner, "Nullable") ||
				inner == "Any" {
				t.Members[i] = &ir.Node{K: "Refused", Form: "member", Element: m.Element,
					Why: "volatile field of type " + inner + ": ProcessSlot holds a class reference (decision 4, CL16)",
					Sym: m.Sym, By: "compile-library", Implicit: true}
				l.analysis.note("CL16", m.Element)
			}
		}
	})
}

// ctorDelegation is CL13: in a class whose base has no D constructor callable without arguments, a stub constructor
// first calls a base constructor with default values, and a class without a declared constructor gets one.
func (l *library) ctorDelegation() {
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		if t.DKind != "class" || t.Super == "" || t.Super == "Ljava/lang/Object;" {
			return
		}
		sup := l.typeOfSig(t.Super)
		if sup == nil {
			return
		}
		if sup.lang != "" && l.throwable(sup) {
			// druntime's Throwable and Exception have no constructor without arguments either (R8)
			l.delegateStubs(t, "super(defaultOf!(string)());", sup.id)
			return
		}
		bn := l.calls.nodes[sup.id]
		if bn == nil || bn.DKind != "class" {
			return
		}
		var choice, private *ir.Node
		noArg, declared := false, false
		// D's private is the module's: a base declared in the same module (Java's nested sibling) is callable
		self := l.types[libCanonical(strings.TrimPrefix(t.Sym, "T:"))]
		sameModule := self != nil && self.top() == sup.top()
		for _, m := range bn.Members {
			if m.K != "Method" || m.Role != "ctor" || m.Origin == "mandated" {
				continue
			}
			declared = true
			callable := true
			for _, p := range m.Params {
				if p.Init == nil {
					callable = false
				}
			}
			if callable || m.Origin == "implicit" {
				noArg = true
			}
			// a private base constructor is D-visible in its own module, where a nested subclass sits (R13)
			if choice == nil && (!hasWord(m.DMods, "private") || sup.top() == l.types[libCanonical(strings.TrimPrefix(
				t.Sym, "T:"))].top()) {
				choice = m
			}
			if private == nil && hasWord(m.DMods, "private") && sameModule {
				private = m
			}
		}
		if choice == nil {
			choice = private
		}
		if noArg || !declared || choice == nil {
			return
		}
		// the base's parameter types in the class's spelling: its template arguments substituted (G9: a base
		// instance such as UniCompletion!(T, T) has no V)
		sub := map[string]string{}
		if len(t.Bases) > 0 {
			sub = substFor(bn, t.Bases[0], nil)
		}
		var args []string
		for _, p := range choice.Params {
			if p.Init != nil {
				break
			}
			args = append(args, "defaultOf!("+substitute(p.DType, sub)+")()")
			l.importAs(t, bn, substitute(p.DType, sub)) // G9 (V1): the base's parameter types are named here too
		}
		call := "super(" + strings.Join(args, ", ") + ");"
		hasCtor := false
		for _, m := range t.Members {
			if m.K == "Method" && m.Role == "ctor" && m.Origin != "mandated" {
				hasCtor = true
				if m.Body != nil && m.Body.Kind == "stub" {
					m.Body.Names = []string{call}
					l.analysis.note("CL13", m.Element)
				}
			}
		}
		if !hasCtor {
			m := &ir.Node{K: "Method", Role: "ctor", Element: t.Element + "#<init>()", Implicit: true,
				By: "compile-library", Body: stubBody("CL13: " + sup.id + " has no no-argument D constructor")}
			m.Body.Names = []string{call}
			t.Members = append(t.Members, m)
			l.census.synthesized++
			l.analysis.note("CL13", m.Element)
		}
		addImportEntry(t, "compilerStub="+l.stubHelper()+".compilerStub")
		addImportEntry(t, "defaultOf="+l.stubHelper()+".defaultOf")
	})
}

// dropMandated is CL12.
func (l *library) dropMandated() {
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		var kept []*ir.Node
		for _, m := range t.Members {
			if m.K == "Method" && m.Origin == "mandated" {
				l.analysis.note("CL12", m.Element)
				continue
			}
			kept = append(kept, m)
		}
		t.Members = kept
	})
}

func singleWord(s string) bool { return libWordRe.FindString(s) == s }

// mixinBase is the interface a `X.Defaults` or `X.Defaults!(args)` mixin names.
func mixinBase(mixin string) (string, bool) {
	if i := strings.LastIndex(mixin, ".Defaults"); i > 0 && (strings.HasSuffix(mixin, ".Defaults") ||
		strings.HasPrefix(mixin[i:], ".Defaults!(")) {
		return mixin[:i], true
	}
	return "", false
}

// ---- CL19, CL20 ----

// checkScopes is CL19: a declaration whose D types name a type parameter that isn't in its scope (a base's parameter
// the base facts carried unsubstituted) is pending.
func (l *library) checkScopes() {
	params := map[string]bool{}
	declared := map[string]bool{}
	for _, id := range l.order {
		lt := l.types[id]
		declared[lt.dname] = true
		for _, tp := range lt.node.TypeParams {
			params[DName(tp.Name)] = true
		}
		var visit func(n *ir.Node)
		visit = func(n *ir.Node) {
			for _, m := range n.Members {
				if m.K == "Method" {
					for _, tp := range m.TypeParams {
						params[DName(tp.Name)] = true
					}
				}
			}
		}
		visit(lt.node)
	}
	for name := range declared {
		delete(params, name)
	}
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		scope := map[string]bool{}
		for _, tp := range t.TypeParams {
			scope[dNameOf(tp)] = true
		}
		for i, m := range t.Members {
			if m.K != "Method" && m.K != "Field" {
				continue
			}
			local := map[string]bool{}
			for _, tp := range m.TypeParams {
				local[dNameOf(tp)] = true
			}
			if hasWord(m.DMods, "static") || hasWord(m.Mods, "static") {
				// a static member of a template still sees its parameters in D, as Java's does not: no narrowing
			}
			types := []string{m.DType}
			for _, p := range m.Params {
				types = append(types, p.DType)
			}
			bad := ""
			for _, ty := range types {
				for _, w := range libWordRe.FindAllString(ty, -1) {
					if params[w] && !scope[w] && !local[w] && bad == "" {
						bad = w
					}
				}
			}
			if bad == "" {
				continue
			}
			t.Members[i] = &ir.Node{K: "Refused", Form: "member", Element: m.Element,
				Why: "type parameter " + bad + " out of scope in its D signature (CL19)", Sym: m.Sym,
				By: "compile-library", Implicit: true}
			l.analysis.note("CL19", m.Element)
		}
	})
}

// overloadAliases is CL20: a class that declares a function name its base classes also declare with other
// parameters gets `alias name = Base.name;`, so D doesn't hide the base overloads (an interface implemented through
// them included).
func (l *library) overloadAliases() {
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		if t.DKind != "class" || len(t.Bases) == 0 || l.typeOfSig(t.Super) == nil {
			return
		}
		own := map[string][][]string{}
		aliased := map[string]bool{}
		for _, m := range t.Members {
			switch {
			case m.K == "Method" && m.Role == "method" && !hasWord(m.Mods, "static"):
				own[dNameOf(m)] = append(own[dNameOf(m)], paramTypes(m))
			case m.K == "Alias":
				aliased[m.Name] = true
			}
		}
		bases := l.baseFunctions(t)
		for _, name := range sortedKeysOf(func() map[string][]string {
			out := map[string][]string{}
			for k := range own {
				out[k] = nil
			}
			return out
		}()) {
			if aliased[name] || druntimeVirtuals[name] != nil || name == "toString" || name == "toHash" {
				continue
			}
			hidden := false
			for _, f := range bases[name] {
				match := false
				for _, ps := range own[name] {
					if sameParams(ps, f.params) {
						match = true
					}
				}
				if !match {
					hidden = true
				}
			}
			if hidden {
				t.Members = append(t.Members, &ir.Node{K: "Alias", Name: name, Target: t.Bases[0] + "." + name,
					By: "compile-library", Implicit: true})
				l.analysis.note("CL20", t.Element+"."+name)
			}
		}
	})
}

// interfaceOverloadAliases is CL20 for an interface: one that declares a function name a base interface also
// declares with other parameters gets `alias name = Base.name;` for that base, since D's lookup stops at the
// interface declaring the name (BlockingQueue's poll(long, TimeUnit) hid Queue's poll()).
func (l *library) interfaceOverloadAliases() {
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		if t.DKind != "interface" || len(t.Bases) == 0 {
			return
		}
		own := map[string][][]string{}
		aliased := map[string]bool{}
		for _, m := range t.Members {
			switch {
			case m.K == "Method" && m.Role == "method" && !hasWord(m.Mods, "static"):
				own[dNameOf(m)] = append(own[dNameOf(m)], paramTypes(m))
			case m.K == "Alias":
				aliased[m.Name] = true
			}
		}
		for _, b := range t.Bases {
			lt := l.libTypeOfBase(t, b)
			if lt == nil || l.calls.nodes[lt.id] == nil {
				continue
			}
			inherited := l.inheritedOverloads(l.calls.nodes[lt.id], substFor(l.calls.nodes[lt.id], b, nil),
				map[string]bool{})
			names := make([]string, 0, len(inherited))
			for name := range inherited {
				names = append(names, name)
			}
			sort.Strings(names)
			for _, name := range names {
				if own[name] == nil || aliased[name+"="+b] {
					continue
				}
				hidden := false
				for _, ps := range inherited[name] {
					match := false
					for _, mine := range own[name] {
						if sameParams(mine, ps) {
							match = true
						}
					}
					hidden = hidden || !match
				}
				if hidden {
					t.Members = append(t.Members, &ir.Node{K: "Alias", Name: name, Target: b + "." + name,
						By: "compile-library", Implicit: true})
					aliased[name+"="+b] = true
					l.analysis.note("CL20", t.Element+"."+name)
				}
			}
		}
	})
}

// inheritedOverloads are an interface's non-static functions' parameter lists by D name, its base interfaces'
// included, under the substitution of its type parameters.
func (l *library) inheritedOverloads(t *ir.Node, sub map[string]string, seen map[string]bool) map[string][][]string {
	out := map[string][][]string{}
	if t == nil || seen[t.Sym] || t.DKind != "interface" {
		return out
	}
	seen[t.Sym] = true
	for _, m := range t.Members {
		if m.K != "Method" || m.Role != "method" || hasWord(m.Mods, "static") {
			continue
		}
		var ps []string
		for _, p := range paramTypes(m) {
			ps = append(ps, substitute(p, sub))
		}
		out[dNameOf(m)] = append(out[dNameOf(m)], ps)
	}
	for _, b := range t.Bases {
		lt := l.libTypeOfBase(t, b)
		if lt == nil {
			continue
		}
		n := l.calls.nodes[lt.id]
		for name, pss := range l.inheritedOverloads(n, substFor(n, b, sub), seen) {
			out[name] = append(out[name], pss...)
		}
	}
	return out
}

// ownFunctions are the functions a class declares itself or mixes in itself (D's re-implemented interface rule), by
// name(params).
func (l *library) ownFunctions(t *ir.Node) map[string]bool {
	out := map[string]bool{}
	for _, m := range t.Members {
		if m.K == "Method" && m.Role == "method" && !hasWord(m.Mods, "static") {
			out[dNameOf(m)+"("+normType(strings.Join(paramTypes(m), ","))+")"] = true
		}
	}
	for _, mixin := range t.Mixins {
		base, ok := mixinBase(mixin)
		if !ok {
			continue
		}
		lt := l.libTypeOfBase(t, base)
		if lt == nil {
			continue
		}
		n := l.calls.nodes[lt.id]
		if n == nil {
			continue
		}
		sub := substFor(n, base, nil)
		for _, m := range n.Members {
			if m.K == "Method" && hasWord(m.Mods, "default") && m.Body != nil {
				var ps []string
				for _, p := range paramTypes(m) {
					ps = append(ps, substitute(p, sub))
				}
				out[dNameOf(m)+"("+normType(strings.Join(ps, ","))+")"] = true
			}
		}
	}
	return out
}

// finalFunctions are the final functions of a class's base chain, by name(params).
func (l *library) finalFunctions(t *ir.Node) map[string]bool {
	out := map[string]bool{}
	for name, fs := range l.baseFunctions(t) {
		for _, f := range fs {
			if f.final {
				out[name+"("+normType(strings.Join(f.params, ","))+")"] = true
			}
		}
	}
	return out
}

// covariant reports whether a D return type converts to a base's as D's covariance allows: a library class or
// interface whose ancestors include the base's type, the template arguments substituted through the chain (G9: an
// instance such as PrimitiveIteratorOfInt is an Iterator!int through PrimitiveIterator!(int, IntConsumer)).
func (l *library) covariant(derived, base string) bool {
	d, b := normType(derived), normType(base)
	if bound, ok := l.bounds[d]; ok && d != b {
		d = bound // a type parameter is covariant through its Java bound (G9: T_SPLITR extends Spliterator.OfPrimitive)
	}
	if d == b || sameSpelling(d, b) {
		return true
	}
	if b == "Object" {
		return !strings.Contains(d, "[") && d != "string" && d != "Any" && !strings.HasPrefix(d, "Nullable") &&
			!dPrimitive(d)
	}
	if b == "Any" || d == "Any" {
		return false // R23's Any is a struct: nothing converts to it covariantly
	}
	if b == "Throwable" || b == "Exception" {
		// R8: every compiled throwable extends druntime's Exception (cutover-2 item 2), so UncheckedIOException's
		// IOException getCause() overrides the Throwable one (C11)
		if lt := l.libTypeNamed(d); lt != nil && l.throwable(lt) {
			return true
		}
	}
	for s := range l.supertypes(d) {
		if sameSpelling(s, b) {
			return true
		}
	}
	return false
}

// mostSpecific is the return type every other one is D-covariant from ("" when none is, or all agree).
func (l *library) mostSpecific(rets []string) string {
	for _, c := range rets {
		ok := true
		for _, o := range rets {
			if !l.covariant(c, o) {
				ok = false
				break
			}
		}
		if ok {
			return c
		}
	}
	return ""
}

// qualifyDefaults is CL25: an interface's default method body is mixed into the implementing class, where D looks
// names up in the mixin first: an instance call goes through `this` (so the class's overloads take part), and a static
// of the interface is spelled through the interface.
func (l *library) qualifyDefaults(t, m *ir.Node) {
	if t.DKind != "interface" || !hasWord(m.Mods, "default") || m.Body == nil {
		return
	}
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		switch {
		case n.K == "DCall" && n.Recv == nil && n.Sym != "" && strings.HasPrefix(n.Sym, "M:") &&
			!strings.Contains(n.Callee, ".") && n.Callee != "":
			_, _, x := l.calls.member(libCanonical(strings.TrimPrefix(t.Sym, "T:")), n.Sym)
			if x == nil {
				return true
			}
			if hasWord(x.Mods, "static") {
				n.Callee = instanceSpelling(t) + "." + n.Callee
			} else {
				n.Recv = &ir.Node{K: "This", T: "L" + strings.ReplaceAll(strings.TrimPrefix(t.Sym, "T:"), ".", "/") + ";",
					Implicit: true}
			}
			l.analysis.note("CL25", m.Element)
		case n.K == "GetStatic" && n.Callee == "" && n.DName != "" && strings.HasPrefix(n.Sym, "F:") &&
			strings.HasPrefix(strings.TrimPrefix(n.Sym, "F:"), strings.TrimPrefix(t.Sym, "T:")+"."):
			n.Callee = instanceSpelling(t) + "." + n.DName
			l.analysis.note("CL25", m.Element)
		}
		return true
	})
}

// importWords gives a type the imports of the library types a D spelling the analysis wrote names (by D name, the
// first declared of that name), unless the type already binds the name.
func (l *library) importWords(t *ir.Node, spelling string) {
	bound := map[string]bool{}
	for _, imp := range t.Imports {
		name, _, _ := strings.Cut(strings.TrimPrefix(imp, "!"), "=")
		bound[name] = true
	}
	for _, w := range libWordRe.FindAllString(spelling, -1) {
		if bound[w] {
			continue
		}
		for _, id := range l.order {
			if lt := l.types[id]; lt.dname == w && (lt.outer == nil || lt.hoisted) && lt.refused == "" && lt.lang == "" {
				addForcedImport(t, w+"="+lt.d)
				bound[w] = true
				break
			}
		}
	}
}

// delegateStubs is CL13 for a base outside the library: every stub constructor calls it first.
func (l *library) delegateStubs(t *ir.Node, call, base string) {
	stubbed := false
	for _, m := range t.Members {
		if m.K == "Method" && m.Role == "ctor" && m.Body != nil && m.Body.Kind == "stub" {
			m.Body.Names = []string{call}
			l.analysis.note("CL13", m.Element)
			stubbed = true
		}
	}
	if stubbed {
		addImportEntry(t, "defaultOf="+l.stubHelper()+".defaultOf")
	}
}

// rootOverlay is CL50, the compiled root class's reasoned overlay (ADR-038 decision 2, R11 for compiled code):
// java.lang.Object is Object_, which every compiled class extends; D's `==`, associative arrays and toString reach
// Java's equals, hashCode and toString through it once, instead of a JavaObject mixin per class. Its native hashCode
// is the identity hash (druntime's), and its toString, which Java spells through getClass() (R4), is the D class name
// with the same `@<hex hash>` suffix.
func (l *library) rootOverlay() {
	n := l.calls.nodes["java.lang.Object"]
	if n == nil || n.DKind == "" {
		return
	}
	lines := func(ls ...string) *ir.Node { return &ir.Node{K: "Block", Kind: "lines", Names: ls, Implicit: true} }
	keep := n.Members[:0]
	for _, m := range n.Members {
		if (m.K == "Refused" || m.K == "Method") && (m.Element == "java.lang.Object#hashCode()" ||
			m.Element == "java.lang.Object#toString()") {
			continue
		}
		keep = append(keep, m)
	}
	n.Members = keep
	add := func(m *ir.Node) {
		m.K, m.Role, m.Implicit, m.By = "Method", "method", true, "compile-library"
		n.Members = append(n.Members, m)
		l.analysis.note("CL50", m.Element)
	}
	add(&ir.Node{Name: "hashCode", DName: "hashCode", DType: "int", Element: "java.lang.Object#hashCode()",
		Sym: "M:java.lang.Object.hashCode()I", Body: lines("return cast(int) super.toHash();")})
	add(&ir.Node{Name: "toString", DName: "toString", DType: "string", Element: "java.lang.Object#toString()",
		Sym:  "M:java.lang.Object.toString()Ljava/lang/String;",
		Body: lines("return javaNameOf(this) ~ \"@\" ~ javaHex(hashCode());")}) // C14: the dynamic class's name
	add(&ir.Node{Name: "opEquals", DName: "opEquals", DType: "bool", Element: "java.lang.Object#opEquals(Object)",
		Params: []*ir.Node{{K: "Param", Name: "o", DName: "o", DType: "Object", Implicit: true}},
		Body:   lines("auto other = cast(Object_) o;", "return other is this || other !is null && equals(other);")})
	add(&ir.Node{Name: "toHash", DName: "toHash", DType: "size_t", Element: "java.lang.Object#toHash()",
		Attrs: []string{"nothrow"}, Body: lines("try", "    return cast(size_t) cast(uint) hashCode();",
			"catch (Exception)", "    return 0;")})
	// C1: the root class's own imports are the runtime names module only (no std.format, no compiled class)
	addForcedImport(n, "javaHex="+l.runtimePrefix()+".names.javaHex") // Integer.toHexString
	addForcedImport(n, "javaNameOf="+l.runtimePrefix()+".names.javaNameOf")
}

// fillInStackTraceRoots is CL61 (R8): Java's Throwable constructors call the overridable fillInStackTrace()
// (NullPointerException's override sets extendedMessageState), and druntime's don't. The topmost compiled class that
// declares fillInStackTrace() calls it in its constructors after the super call (lower: fillInStackTraceCall), so it
// runs once, dispatched, before the class's own constructor body, as in Java. Only that class's constructors lose
// their attributes (NullPointerException's override is synchronized).
func (l *library) fillInStackTraceRoots() {
	l.fillRoots = map[*ir.Node]bool{}
	declares := func(n *ir.Node) bool {
		for _, m := range n.Members {
			if m.K == "Method" && m.Name == "fillInStackTrace" && len(m.Params) == 0 && !hasWord(m.Mods, "static") {
				return true
			}
		}
		return false
	}
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		lt := l.types[libCanonical(strings.TrimPrefix(t.Sym, "T:"))]
		if t.DKind != "class" || lt == nil || !l.throwable(lt) || !declares(t) {
			return
		}
		for s, n := l.typeOfSig(t.Super), 0; s != nil && s.lang == "" && n < 32; s, n = l.typeOfSig(s.node.Super), n+1 {
			if declares(s.node) {
				return
			}
		}
		l.fillRoots[t] = true
		l.analysis.note("CL61", t.Element)
	})
}

// fillInStackTraceCalls puts CL61's call in the constructors of each class whose fillInStackTrace compiled (a stub
// would throw from every constructor: it waits).
func (l *library) fillInStackTraceCalls() {
	for t := range l.fillRoots {
		var fill *ir.Node
		for _, m := range t.Members {
			if m.K == "Method" && m.Name == "fillInStackTrace" && len(m.Params) == 0 && m.Body != nil &&
				m.Body.Kind == "" {
				fill = m
			}
		}
		if fill == nil {
			continue
		}
		callee := "fillInStackTrace"
		if unlocked := l.unlockedFill(t, fill); unlocked != nil {
			t.Members = append(t.Members, unlocked)
			callee = unlocked.DName
		}
		for _, m := range t.Members {
			if m.K == "Method" && m.Role == "ctor" && m.Body != nil && m.Body.Kind == "" {
				l.fillInStackTraceCall(t, m, callee)
			}
		}
	}
}

// unlockedFill is a synchronized fillInStackTrace's body without its monitor, for the constructors: Java calls it
// while the object is being constructed, before anything else can see it, so the monitor can't be contended, and
// the monitor engine's calls would take the constructor's attributes (NullPointerException's, which the tree's
// pure runtime helpers construct). Only when no class of the corpus overrides it below (the constructor's call
// dispatches in Java).
func (l *library) unlockedFill(t, fill *ir.Node) *ir.Node {
	if len(fill.Body.Stmts) == 0 {
		return nil
	}
	for _, other := range l.types {
		if other.node == t || !l.throwable(other) {
			continue
		}
		for s, n := l.typeOfSig(other.node.Super), 0; s != nil && n < 32; s, n = l.typeOfSig(s.node.Super), n+1 {
			if s.node == t {
				for _, m := range other.node.Members {
					if m.K == "Method" && m.Name == "fillInStackTrace" && len(m.Params) == 0 {
						return nil
					}
				}
			}
		}
	}
	// a private final copy, whose attributes the compile infers (a virtual function's it doesn't), without B27's
	// monitor when the body holds one (its first two statements: the enter and the scope (exit); Q11a lowers a
	// throwable's synchronized members without it already)
	stmts := fill.Body.Stmts
	if len(stmts) >= 2 && (hasWord(stmts[0].Rules, "B27") || stmts[0].X != nil && hasWord(stmts[0].X.Rules, "B27")) {
		stmts = stmts[2:]
	}
	body := &ir.Node{K: "Block", Implicit: true}
	for _, st := range stmts {
		body.Stmts = append(body.Stmts, ir.CopyNode(st))
	}
	owner := strings.TrimPrefix(t.Sym, "T:")
	return &ir.Node{K: "Method", Role: "method", Name: "fillInStackTraceUnlocked", DName: "fillInStackTraceUnlocked",
		DType: fill.DType, Returns: fill.Returns, DMods: []string{"private", "final"}, Implicit: true,
		By: "compile-library", Sym: "M:" + owner + ".fillInStackTraceUnlocked()Ljava/lang/Throwable;",
		Element: fill.Element + "@unlocked", Body: body}
}

// fillInStackTraceCall puts CL61's fillInStackTrace() call in a lowered constructor of a root throwable class: after
// its super(...), first when D calls super() implicitly; a this(...) constructor leaves it to the one it calls.
func (l *library) fillInStackTraceCall(t, m *ir.Node, callee string) {
	if !l.fillRoots[t] || m.Role != "ctor" || m.Body == nil || m.Body.K != "Block" {
		return
	}
	at := 0
	if len(m.Body.Stmts) > 0 && m.Body.Stmts[0].K == "CtorCall" {
		if m.Body.Stmts[0].Kind != "super" {
			return
		}
		at = 1
	}
	call := &ir.Node{K: "ExprStmt", Implicit: true, X: &ir.Node{K: "DCall", Callee: callee,
		T: "Ljava/lang/Throwable;", Implicit: true}}
	if callee != "fillInStackTrace" {
		call.X.Sym = "M:" + strings.TrimPrefix(t.Sym, "T:") + "." + callee + "()Ljava/lang/Throwable;" // attrs: its own
	}
	m.Body.Stmts = append(m.Body.Stmts[:at], append([]*ir.Node{call}, m.Body.Stmts[at:]...)...)
}

// throwableMembersRoots is CL62 (C2, R8): a compiled throwable class whose superclass is druntime's implements the
// runtime's ThrowableMembers, Java's overridable Throwable members (getMessage, getLocalizedMessage, getCause,
// initCause), declaring the ones it doesn't: the message is druntime's msg, the cause its next in chain. A subclass's
// own declaration then overrides them (CL2), and a call javac resolved to Throwable's goes through the runtime's
// dispatch (library.json's receiver intrinsics), which a druntime throwable answers too.
func (l *library) throwableMembersRoots() {
	prefix := l.runtimePrefix() + ".throwables."
	eachType(l.final, func(u *ir.Unit, t *ir.Node) {
		lt := l.types[libCanonical(strings.TrimPrefix(t.Sym, "T:"))]
		if t.DKind != "class" || lt == nil || !l.throwable(lt) {
			return
		}
		sup := l.typeOfSig(t.Super)
		if sup == nil || sup.lang == "" {
			return
		}
		if t.Super == "Ljava/lang/Throwable;" && len(t.Bases) > 0 && lastPart(t.Bases[0]) == "Throwable" {
			// R8 (cutover-2 item 2): a Java Error users catch is a D Exception, so a hand catch (Exception) keeps
			// catching Error, AssertionError and InternalError
			t.Bases[0] = "Exception"
		}
		l.throwableRoots[t] = true
		declared := map[string]bool{}
		for _, m := range t.Members {
			if m.K == "Method" || m.K == "Refused" {
				declared[m.Name+"/"+strconv.Itoa(len(m.Params))] = true
			}
		}
		owner := strings.TrimPrefix(t.Sym, "T:")
		param := func(name, dtype, sig string) *ir.Node {
			return &ir.Node{K: "Param", Name: name, DName: name, DType: dtype, Type: sig, Implicit: true}
		}
		add := func(name, dtype, sig, javaParams string, mods []string, body []string, params ...*ir.Node) *ir.Node {
			if declared[name+"/"+strconv.Itoa(len(params))] {
				return nil
			}
			m := &ir.Node{K: "Method", Role: "method", Name: name, DName: name, DType: dtype,
				Params: params, DMods: mods, Implicit: true, By: "compile-library", Sym: "M:" + owner + "." + name + sig,
				Element: t.Element + "#" + name + "(" + javaParams + ")",
				Body:    &ir.Node{K: "Block", Kind: "lines", Names: body, Implicit: true}}
			t.Members = append(t.Members, m)
			return m
		}
		field := func(name, dtype, sig string) {
			t.Members = append(t.Members, &ir.Node{K: "Field", Name: name, DName: name, DType: dtype, Type: sig,
				DMods: []string{"private"}, Implicit: true, By: "compile-library", Sym: "F:" + owner + "." + name + ":" + sig,
				Element: t.Element + "#" + name})
		}
		spell := func(java string) string {
			x := l.types[java]
			if x == nil {
				return ""
			}
			d, imp := l.calls.spelledFor(t, x)
			addForcedImport(t, imp)
			return d
		}
		ise, iae, npe := spell("java.lang.IllegalStateException"), spell("java.lang.IllegalArgumentException"),
			spell("java.lang.NullPointerException")
		// cutover-2 item 3: the cause, the suppressed list and D's next (druntime's collateral chain) are apart
		field("cause_", "Throwable", "Ljava/lang/Throwable;")
		field("causeSet_", "bool", "Z")
		field("suppressed_", "Throwable[]", "[Ljava/lang/Throwable;")
		field("suppressionDisabled_", "bool", "Z")
		add("getMessage", "string", "()Ljava/lang/String;", "", nil,
			[]string{"return (cast(Throwable) this).msg;"}) // druntime's, whatever the class declares
		add("getLocalizedMessage", "string", "()Ljava/lang/String;", "", nil, []string{"return getMessage();"})
		add("getCause", "Throwable", "()Ljava/lang/Throwable;", "", nil, []string{"return cause_;"})
		add("initCause", "Throwable", "(Ljava/lang/Throwable;)Ljava/lang/Throwable;", "Throwable", nil, []string{
			"if (causeSet_)",
			"    throw new " + ise + "(\"Can't overwrite cause with \" ~ (cause is null ? \"a null\" : javaToString(cause)), this);",
			"if (cause is this)",
			"    throw new " + iae + "(\"Self-causation not permitted\", this);",
			"cause_ = cause;", "causeSet_ = true;", "return this;"},
			param("cause", "Throwable", "Ljava/lang/Throwable;"))
		add("addSuppressed", "void", "(Ljava/lang/Throwable;)V", "Throwable", []string{"final"}, []string{
			"if (exception is this)",
			"    throw new " + iae + "(\"Self-suppression not permitted\", exception);",
			"if (exception is null)",
			"    throw new " + npe + "(\"Cannot suppress a null exception.\");",
			"if (!suppressionDisabled_)", "    suppressed_ ~= exception;"},
			param("exception", "Throwable", "Ljava/lang/Throwable;"))
		add("getSuppressed", "Throwable[]", "()[Ljava/lang/Throwable;", "", []string{"final"},
			[]string{"return suppressed_.dup;"})
		// cutover-2 item 5: Java's Throwable.toString, the class's Java name and its localized message: the dynamic
		// class's (C14), so a hand subclass that doesn't override javaClassName_ prints its own
		addForcedImport(t, "javaNameOf="+l.runtimePrefix()+".names.javaNameOf")
		add("toString", "string", "()Ljava/lang/String;", "", []string{"override"}, []string{
			"auto message = getLocalizedMessage();", "auto name = javaNameOf(this);",
			"return message is null ? name : name ~ \": \" ~ message;"})
		// R8: a druntime super(..., cause) put the cause in D's next; the constructor moves it to cause_
		take := add("takeCause_", "void", "()V", "", []string{"private", "final"}, []string{
			"cause_ = (cast(Throwable) this).next;", "causeSet_ = true;", "(cast(Throwable) this).next = null;"})
		// C10: writableStackTrace false captures no trace (ADR-030's control-flow exceptions): druntime captures one
		// only while info is null (rt.deh._d_createTrace)
		suppression := add("setSuppression_", "void", "(ZZ)V", "boolean,boolean", []string{"private", "final"},
			[]string{"suppressionDisabled_ = !enableSuppression;", "if (!writableStackTrace)",
				"    (cast(Throwable) this).info = javaNoTrace();"},
			param("enableSuppression", "bool", "Z"), param("writableStackTrace", "bool", "Z"))
		if take != nil {
			take.Attrs = []string{"pure", "nothrow", "@nogc"} // the constructors call it: only this object's fields
		}
		if suppression != nil {
			suppression.Attrs = []string{"pure", "nothrow"} // the no-trace marker is allocated
		}
		addForcedImport(t, "javaNoTrace="+prefix+"javaNoTrace")
		t.Bases = append(t.Bases, "ThrowableMembers")
		addForcedImport(t, "ThrowableMembers="+prefix+"ThrowableMembers")
		addForcedImport(t, "javaToString="+prefix+"javaToString")
		l.analysis.note("CL62", t.Element)
	})
}
