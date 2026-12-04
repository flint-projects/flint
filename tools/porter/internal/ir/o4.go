// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"fmt"
	"sort"
	"strconv"
	"strings"
)

// O4 is the optimizer pass "generic types become an erased engine under a thin template façade" (compiler-ir.md 4.2
// and 4.4, ADR-030 design rule 2). It runs on stage L and leaves stage O. For each top-level generic Type:
//
//   - F1, the façade rule: a non-virtual member with a body (static, final or private) becomes a `()`-template, so
//     naming the type analyses no bodies. It applies unless the plan opts out (`"optimize": {"O4": false}`).
//   - E1, the engine split: when the plan opts in (`"optimize": {"O4": true}`), the members that use none of the
//     type's type parameters move to a non-template class `Erased<Name>` beside it, which the façade extends. They are
//     then compiled once for every instance.
//
// The select pass records the plan's choice as the Type's fact O4 ("on" or "off"; absent: F1 only); the pass
// replaces it with what it decided, and marks each member it changed with fact O4 ("engine" or "lazy").
const O4Name = "O4"

// firArtifact is the corpus as a pipeline artifact (Pass.Needs, Gives).
const firArtifact = "fir"

// O4Pass is the pass. It needs the lowered, attributed corpus: attrs has decided every attribute suffix.
var O4Pass = &Pass{Name: O4Name, Version: 1, Stage: StageO, Needs: []string{firArtifact},
	Gives: []string{firArtifact, O4Name},
	After: []string{AttrsName}, Run: func(s *State) error {
		refs := addressTaken(s.Corpus)
		ifaces := interfaceFunctions(s.Corpus)
		sets := s.Instances
		if sets == nil {
			sets = CorpusInstances(s.Corpus)
		}
		for _, u := range s.Corpus.Units {
			if len(u.Decls) == 0 || u.Decls[0].K != "Type" {
				continue
			}
			if engine := o4Type(u.Decls[0], refs, sets, ifaces); engine != nil {
				u.Decls = append([]*Node{u.Decls[0], engine}, u.Decls[1:]...)
			}
		}
		return nil
	}}

// O4 plan facts, as select records them on a Type.
const (
	O4PlanOn  = "on"  // "optimize": {"O4": true}: F1 and E1
	O4PlanOff = "off" // "optimize": {"O4": false}: neither
)

// O4Lazy is a member's fact when F1 made it a `()`-template; the printer writes its empty template parameter list.
const O4Lazy = "lazy"

// O4LazyUnlessScalar prefixes the fact of a member F1 made a `()`-template only for non-scalar instances: an argument
// of a parameter typed by a type variable (or an array of one) may need D's literal narrowing (value range
// propagation), which IFTI doesn't apply, so for a scalar instance the member stays a function. The printer writes
// both under `static if (__traits(isScalar, V))`, as the hand-written façades do (facades.json).
const O4LazyUnlessScalar = "lazy unless scalar: "

// IsLazy reports whether F1 made a method a `()`-template (for every instance, or for non-scalar ones).
func IsLazy(m *Node) bool {
	return m.Facts[O4Name] == O4Lazy || strings.HasPrefix(m.Facts[O4Name], O4LazyUnlessScalar)
}

// LazyUnlessScalar is the type variables whose scalar instances keep a member a function (nil: none).
func LazyUnlessScalar(m *Node) []string {
	if rest, ok := strings.CutPrefix(m.Facts[O4Name], O4LazyUnlessScalar); ok {
		return strings.Split(rest, ",")
	}
	return nil
}

// O4EnginePrefix names the engine: Erased<Name>, as the hand-written engines (ErasedList, ErasedForkJoinTask).
const O4EnginePrefix = "Erased"

// o4Type applies F1 and E1 to one top-level type; it returns the engine E1 made, or nil.
func o4Type(t *Node, addressed map[string]bool, sets InstanceSets, ifaces map[string]bool) *Node {
	if len(t.TypeParams) == 0 || t.DKind == "" {
		return nil
	}
	plan := t.Facts[O4Name]
	if plan == O4PlanOff {
		setFact(t, O4Name, "off: the plan opts out")
		return nil
	}
	vars := map[string]bool{}
	for _, tp := range t.TypeParams {
		vars[tp.Name] = true
	}
	var engine *Node
	args, open := sets.Instances(t.Sym)
	evidence := fmt.Sprintf("instances: %d", len(args))
	if open {
		evidence += " (open: code outside the corpus may instantiate it)"
	}
	decision := "F1 only: neither the plan nor the instances call for the engine split; " + evidence
	// E1 by plan, or by evidence (graalvm-design.md 6.3): a type instantiated with two or more distinct arguments
	// inside a closed set is a candidate; an open type splits only when its plan opts in
	if plan == O4PlanOn || !open && len(args) >= 2 {
		var why string
		engine, why = o4Split(t, vars, ifaces)
		decision = why + "; " + evidence
	}
	lazy := o4Lazy(t, vars, addressed, ifaces)
	if lazy > 0 {
		decision += fmt.Sprintf("; F1: %d members are ()-templates", lazy)
	}
	setFact(t, O4Name, decision)
	return engine
}

func setFact(n *Node, key, value string) {
	if n.Facts == nil {
		n.Facts = map[string]string{}
	}
	n.Facts[key] = value
}

// ---- instantiation sets ----

// InstanceSets gives each generic type's instantiations: the distinct type-argument lists (JVM signatures) and whether
// the set is open (code outside the corpus may add more). It is the seam for the points-to analysis (graalvm-design.md
// G2), whose sets replace CorpusInstances' over-approximation.
type InstanceSets interface {
	Instances(typeSym string) (args [][]string, open bool)
}

// corpusInstances is the over-approximation until G2: every parameterized use of the type anywhere in the corpus
// (declared types, signatures and expression types), and open for a public or protected type (library mode: an
// application may instantiate it) or one the corpus names raw or through its own type variables.
type corpusInstances struct {
	args map[string][][]string
	open map[string]bool
}

func (c *corpusInstances) Instances(sym string) ([][]string, bool) { return c.args[sym], c.open[sym] }

// CorpusInstances scans a corpus for its generic types' instantiations.
func CorpusInstances(c *Corpus) InstanceSets { return ReachableInstances(c, nil) }

// ReachableInstances is G2's instantiation sets (graalvm-design.md 6.3): CorpusInstances' scan over the code the
// points-to analysis reaches only, a method it proves unreachable (in unreachable, by symbol) contributing nothing,
// its signature included. A nil set is CorpusInstances. Openness is unchanged: a public or protected type stays open in
// library mode, whatever the analysis saw.
func ReachableInstances(c *Corpus, unreachable map[string]bool) InstanceSets {
	out := &corpusInstances{args: map[string][][]string{}, open: map[string]bool{}}
	generic := map[string]*Node{} // binary name with slashes -> Type
	for _, u := range c.Units {
		for _, d := range u.Decls {
			if d.K == "Type" && len(d.TypeParams) > 0 {
				generic[strings.ReplaceAll(strings.TrimPrefix(d.Sym, "T:"), ".", "/")] = d
				out.open[d.Sym] = contains(d.Mods, "public") || contains(d.Mods, "protected")
			}
		}
	}
	seen := map[string]bool{}
	note := func(sig string) {
		for name, t := range generic {
			for i := strings.Index(sig, "L"+name+"<"); i >= 0; {
				start := i + len(name) + 2
				end, depth := start, 1
				for end < len(sig) && depth > 0 {
					switch sig[end] {
					case '<':
						depth++
					case '>':
						depth--
					}
					end++
				}
				args := sig[start : end-1]
				self := ""
				for _, tp := range t.TypeParams {
					self += "T" + tp.Name + ";"
				}
				own := false
				for _, tp := range t.TypeParams {
					own = own || strings.Contains(args, "T"+tp.Name+";")
				}
				if args == self {
					// the type itself (its `this`, its own members' signatures): no instantiation
				} else if own || strings.ContainsAny(args, "*+-") {
					out.open[t.Sym] = true // through a type variable or a wildcard: any argument may arrive
				} else if key := t.Sym + "<" + args; !seen[key] {
					seen[key] = true
					out.args[t.Sym] = append(out.args[t.Sym], []string{args})
				}
				next := strings.Index(sig[end:], "L"+name+"<")
				if next < 0 {
					break
				}
				i = end + next
			}
		}
	}
	for _, u := range c.Units {
		for _, d := range u.Decls {
			Walk(d, "", func(_ string, n *Node) bool {
				if n.K == "Method" && unreachable[n.Sym] {
					return false
				}
				for _, s := range []string{n.T, n.Type, n.Returns, n.Super} {
					if strings.Contains(s, "<") {
						note(s)
					}
				}
				for _, s := range n.Interfaces {
					note(s)
				}
				return true
			})
		}
	}
	return out
}

// ---- analysis ----

// o4Uses is what one member of a generic type uses: whether it names one of the type's type variables (in its
// signature, its bounds or any node of its body, except `this` as a member access's receiver, whose own type is the
// generic one) and the type's own members it references.
type o4Uses struct {
	vars bool
	refs map[string]bool // own member symbols
}

func o4Analyse(t, m *Node, vars map[string]bool) o4Uses {
	u := o4Uses{refs: map[string]bool{}}
	own := strings.TrimPrefix(t.Sym, "T:") + "."
	sigs := []string{m.Type, m.Returns}
	sigs = append(sigs, m.Throws...)
	for _, tp := range m.TypeParams {
		sigs = append(sigs, tp.Bounds...)
	}
	for _, p := range m.Params {
		sigs = append(sigs, p.Type)
	}
	for _, s := range sigs {
		u.vars = u.vars || MentionsTypeVar(s, vars)
	}
	if m.K == "HandBlock" || m.K == "Init" {
		u.vars = true // a port:hand block's text and a static initializer aren't analysed: they stay in the façade
	}
	receivers := map[*Node]bool{}
	visit := func(_ string, n *Node) bool {
		switch n.K {
		case "GetField", "Call", "MethodRef", "Access":
			if n.Recv != nil && n.Recv.K == "This" && n.Recv.Depth == 0 {
				receivers[n.Recv] = true
			}
		}
		if n.K == "This" && receivers[n] {
			return true
		}
		for _, s := range []string{n.T, n.Type, n.Returns, n.Iface, n.OpType} {
			u.vars = u.vars || MentionsTypeVar(s, vars)
		}
		for _, s := range append(append([]string(nil), n.Types...), n.TypeArgs...) {
			u.vars = u.vars || MentionsTypeVar(s, vars)
		}
		if n.Sym != "" && n != m {
			if _, rest, ok := strings.Cut(n.Sym, ":"); ok && strings.HasPrefix(rest, own) {
				u.refs[n.Sym] = true
			}
		}
		return true
	}
	for _, part := range []*Node{m.Body, m.Init} {
		Walk(part, "", visit)
	}
	for _, p := range m.Params {
		Walk(p.Init, "", visit)
	}
	return u
}

// MentionsTypeVar reports whether a JVM generic signature (with FIR's additions) names one of the type variables.
func MentionsTypeVar(sig string, vars map[string]bool) bool {
	found := false
	var typ func(i int) int
	typ = func(i int) int {
		if i >= len(sig) {
			return i
		}
		switch sig[i] {
		case 'T':
			end := strings.IndexByte(sig[i:], ';')
			if end < 0 {
				return len(sig)
			}
			found = found || vars[sig[i+1:i+end]]
			return i + end + 1
		case 'L':
			i++
			for i < len(sig) && sig[i] != ';' {
				if sig[i] == '<' {
					i++
					for i < len(sig) && sig[i] != '>' {
						i = typ(i)
					}
				}
				i++
			}
			return i + 1
		case '[', '+', '-', '!', '&', '|':
			return typ(i + 1)
		}
		return i + 1 // a primitive, V, *, N
	}
	for i := 0; i < len(sig); {
		i = typ(i)
	}
	return found
}

// ---- E1: the engine split ----

// o4Split moves the members free of the type variables to an engine; it returns the engine (nil when nothing moves
// or the type isn't eligible) and the decision.
func o4Split(t *Node, vars, ifaces map[string]bool) (*Node, string) {
	switch {
	case t.DKind != "class":
		return nil, "not split: a " + t.DKind + " (an interface's members are signatures, cheap to instantiate)"
	case t.Super != "" && MentionsTypeVar(t.Super, vars):
		return nil, "not split: the superclass is generic over the type's parameters"
	}
	// ADR-038 decision 2: in the whole-library compile a class of Object extends the compiled root class Object_,
	// a class base the engine takes over as a superclass's (the façade can't extend both)
	rootBase := len(t.Bases) > 0 && (t.Bases[0] == "Object_" || strings.HasSuffix(t.Bases[0], ".Object_"))
	hasSuper := t.Super != "" && (t.Super != "Ljava/lang/Object;" || rootBase) && len(t.Bases) > 0
	uses := map[*Node]o4Uses{}
	bySym := map[string]*Node{}
	for _, m := range t.Members {
		switch m.K {
		case "HandBlock":
			return nil, "not split: a port:hand block, whose text isn't analysed"
		case "Init":
			return nil, "not split: a static initializer"
		case "Method", "Field":
			uses[m] = o4Analyse(t, m, vars)
			bySym[m.Sym] = m
			if m.Role == "ctor" && superArgs(m) {
				return nil, "not split: a constructor passes arguments to the superclass, which the engine would need"
			}
		}
	}
	moves := map[*Node]bool{}
	for m, u := range uses {
		moves[m] = !u.vars && m.Role != "ctor" && m.Origin == "" && m.Element != ""
		if m.K == "Method" && !contains(m.DMods, "static") && ifaces[o4FunctionKey(m)] {
			// D takes an interface's implementation from the class declaring the interface, never from a base class:
			// a function an interface of the corpus declares (CL15a's abstract declarations included) stays
			moves[m] = false
		}
		if m.Body != nil && callsInterfaceOnThis(m.Body, ifaces) {
			moves[m] = false // the engine can't see an interface function the façade inherits or implements
		}
	}
	// a member stays when it references one that stays: the engine can't see the façade's members
	for changed := true; changed; {
		changed = false
		for m, u := range uses {
			if !moves[m] {
				continue
			}
			for ref := range u.refs {
				if r := bySym[ref]; r != nil && r.Role != "ctor" && !moves[r] {
					moves[m], changed = false, true
					break
				}
			}
		}
	}
	var moved, kept []*Node
	for _, m := range t.Members {
		if moves[m] {
			moved = append(moved, m)
		} else {
			kept = append(kept, m)
		}
	}
	if len(moved) == 0 {
		return nil, "not split: no declared member is free of the type parameters"
	}
	name := O4EnginePrefix + t.DName
	engine := &Node{K: "Type", By: O4Name, Rules: []string{"O4"}, Implicit: true, Sym: t.Sym + "$" + name,
		Name: name, JavaKind: "class", Nesting: "top", DName: name, DKind: "class", DMods: []string{"abstract"},
		Doc: "The erased engine of `" + t.DName + "` (O4): the members that use none of its type parameters, compiled " +
			"once for every instance."}
	for _, m := range moved {
		setFact(m, O4Name, "engine")
	}
	engine.Members = moved
	t.Members = kept
	if hasSuper {
		engine.Bases = []string{t.Bases[0]}
		t.Bases = append([]string{name}, t.Bases[1:]...)
	} else {
		t.Bases = append([]string{name}, t.Bases...)
	}
	names := make([]string, len(moved))
	for i, m := range moved {
		names[i] = dNameOrName(m)
	}
	sort.Strings(names)
	return engine, fmt.Sprintf("split: %d members to %s (%s)", len(moved), name, strings.Join(names, ", "))
}

func dNameOrName(m *Node) string {
	if m.DName != "" {
		return m.DName
	}
	return m.Name
}

// superArgs reports whether a constructor calls its superclass's constructor with arguments.
func superArgs(ctor *Node) bool {
	found := false
	Walk(ctor.Body, "", func(_ string, n *Node) bool {
		if n.K == "CtorCall" && n.Kind == "super" && (len(n.Args) > 0 || n.Outer != nil) {
			found = true
		}
		return !found
	})
	return found
}

// ---- F1: the façade rule ----

// o4Lazy makes the façade's eligible members ()-templates and returns how many it changed. A member is eligible when
// it has a body, isn't virtual (static, final or private), isn't already a template,
// isn't a constructor, its address isn't taken anywhere in the corpus, and no argument may need a conversion IFTI
// doesn't make: a variadic parameter or a delegate (D's literal narrowing and contextual lambda typing). A parameter
// typed by a type variable makes it a template for non-scalar instances only (O4LazyUnlessScalar). An overload
// set changes together or not at all, so overload resolution between a template and a function never starts.
func o4Lazy(t *Node, vars map[string]bool, addressed, ifaces map[string]bool) int {
	eligible := map[*Node]bool{}
	byName := map[string][]*Node{}
	for _, m := range t.Members {
		if m.K != "Method" {
			continue
		}
		byName[dNameOrName(m)] = append(byName[dNameOrName(m)], m)
		eligible[m] = o4LazyEligible(t, m, addressed, ifaces)
	}
	n := 0
	for _, m := range t.Members {
		if m.K != "Method" || !eligible[m] {
			continue
		}
		all := true
		for _, o := range byName[dNameOrName(m)] {
			all = all && eligible[o]
		}
		if !all {
			continue
		}
		if t.DKind == "interface" { // a template in an interface is never virtual: D-Scanner calls final useless
			m.DMods = without(m.DMods, "final")
		}
		if scalar := scalarArgs(m, vars); len(scalar) > 0 {
			setFact(m, O4Name, O4LazyUnlessScalar+strings.Join(scalar, ","))
		} else {
			setFact(m, O4Name, O4Lazy)
		}
		n++
	}
	return n
}

func o4LazyEligible(t, m *Node, addressed, ifaces map[string]bool) bool {
	switch {
	case m.Role == "ctor" || m.Body == nil || m.Origin != "" || IsLazy(m) || len(m.TypeParams) > 0:
		return false
	case contains(m.DMods, "override") || contains(m.DMods, "abstract") || addressed[m.Sym]:
		return false
	case !contains(m.DMods, "static") && !contains(m.DMods, "final") && !contains(m.DMods, "private"):
		return false // virtual (an interface's default method is R3's Defaults mixin): a template can't be
	case !contains(m.DMods, "static") && !contains(m.DMods, "private") && ifaces[o4FunctionKey(m)]:
		// a final function may implement an interface's (Enum's compareTo, Comparable's), which a template can't:
		// any interface of the corpus declaring the name with that arity keeps it a function
		return false
	case m.Varargs:
		return false
	}
	for _, p := range m.Params {
		if p.Varargs || strings.Contains(p.DType, " delegate(") || strings.Contains(p.DType, " function(") {
			return false
		}
	}
	return true
}

// scalarArgs is the type's type variables a parameter is typed by, directly or as an array's element, in order.
func scalarArgs(m *Node, vars map[string]bool) []string {
	var out []string
	for _, p := range m.Params {
		sig := strings.TrimLeft(p.Type, "[")
		if strings.HasPrefix(sig, "T") && strings.HasSuffix(sig, ";") && vars[sig[1:len(sig)-1]] {
			if name := sig[1 : len(sig)-1]; !contains(out, name) {
				out = append(out, name)
			}
		}
	}
	return out
}

// addressTaken is every method symbol a method reference names (R9): a template's address needs its instance.
func addressTaken(c *Corpus) map[string]bool {
	out := map[string]bool{}
	for _, u := range c.Units {
		for _, d := range u.Decls {
			Walk(d, "", func(_ string, n *Node) bool {
				if n.K == "MethodRef" && n.Sym != "" {
					out[n.Sym] = true
				}
				return true
			})
		}
	}
	return out
}

// interfaceFunctions are the name/arity keys of every function the corpus's interfaces declare (o4FunctionKey).
func interfaceFunctions(c *Corpus) map[string]bool {
	out := map[string]bool{}
	for _, u := range c.Units {
		for _, d := range u.Decls {
			Walk(d, "", func(_ string, n *Node) bool {
				if n.K == "Type" && (n.JavaKind == "interface" || n.DKind == "interface") {
					for _, m := range n.Members {
						if m.K == "Method" && !contains(m.Mods, "static") {
							out[o4FunctionKey(m)] = true
						}
					}
				}
				return true
			})
		}
	}
	return out
}

// o4FunctionKey is a method's D name and arity.
func o4FunctionKey(m *Node) string { return dNameOrName(m) + "/" + strconv.Itoa(len(m.Params)) }

// callsInterfaceOnThis reports whether a body calls, unqualified or through `this`, a function an interface of the
// corpus declares (ChronoLocalDateImpl#daysUntil's toEpochDay()).
func callsInterfaceOnThis(body *Node, ifaces map[string]bool) bool {
	found := false
	Walk(body, "", func(_ string, n *Node) bool {
		if found || n.K == "Type" || n.K == "Lambda" {
			return false
		}
		if (n.K == "Call" || n.K == "DCall") && n.Sym != "" && (n.Recv == nil || n.Recv.K == "This" && n.Recv.Depth == 0) {
			name := symName(n.Sym)
			found = ifaces[name+"/"+strconv.Itoa(len(n.Args))]
		}
		return !found
	})
	return found
}
