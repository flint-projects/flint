// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"fmt"
	"regexp"
	"sort"
	"strconv"
	"strings"
)

// Problem is one broken invariant (compiler-ir.md 1.4): the invariant's ID, where, and what.
type Problem struct {
	Inv  string // schema, pos, I1, I3, I4, I6, I7, I9, I12
	Unit string
	Path string
	Msg  string
}

func (p Problem) String() string { return fmt.Sprintf("%s %s%s: %s", p.Inv, p.Unit, p.Path, p.Msg) }

// Problems is a list of problems, one per line.
type Problems []Problem

func (ps Problems) String() string {
	var b strings.Builder
	for _, p := range ps {
		b.WriteString(p.String())
		b.WriteByte('\n')
	}
	return b.String()
}

// Has reports whether a problem of the invariant is present.
func (ps Problems) Has(inv string) bool {
	for _, p := range ps {
		if p.Inv == inv {
			return true
		}
	}
	return false
}

// The invariants B0 checks:
//   - schema: every node's kind is known, its fields are ones its kind allows, and its required fields are set;
//     each unit holds one top-level Type named after it;
//   - pos: every node carries its source position (p), unless javac made it or an ancestor up (implicit); every
//     declaration carries its line;
//   - I1 typed: every expression has a type; every call, field access and method reference names a resolved
//     M: or F: symbol;
//   - I3 closed: every T:/F:/M: symbol, and every class a type names, is declared in the corpus or the world; every
//     local is declared in its method, and a K<n> is one of its class's captures; after world (B1), every
//     declaration outside a local or anonymous class has its element ID, and every world symbol its element ID and
//     a status (mapped, excluded or unmapped);
//   - I4 stage purity: every kind, and every J-only form, appears only in the stages that admit it;
//   - I6 provenance: every unit's declaration names the pass that produced it, and every by names a pass that ran;
//   - I7 refusals (B8): after lowering, a Refused node is a pending member or nested type, in a Type's members and
//     with its element; a refusal anywhere else makes its whole member pending, so the lowering replaces the member;
//   - I9 determinism: units, world symbols and inferred type arguments are sorted and unique; no declaration
//     symbol is declared twice;
//   - I12 analysis facts (G0): a fact an analysis pass wrote (hierarchy, pta) equals, on every later node, the fact
//     of the stage-J node it was built from (facts.go); checked when the analysis ran in this process.
//
// Not checked yet: I2 (needs the context types, B4), I5 (effect summaries, B5), I8 (hand blocks arrive with B3),
// I10 (optimizer facts, Phase C), I11 (adapted rows, B3).

// Verify checks the corpus's invariants.
func Verify(c *Corpus) Problems {
	v := &verifier{c: c, declared: map[string]bool{}, world: map[string]bool{}, ran: map[string]bool{}}
	v.header()
	for _, u := range c.Units {
		for _, d := range u.Decls {
			Walk(d, "", func(_ string, n *Node) bool {
				switch n.K {
				case "Type", "Field", "EnumConstant", "Method", "TypeParam", "Refused":
					if n.Sym != "" {
						if v.declared[n.Sym] {
							v.add("I9", u.Name, "", "%s is declared twice", n.Sym)
						}
						v.declared[n.Sym] = true
					}
				}
				return true
			})
		}
	}
	for _, u := range c.Units {
		v.unit = u.Name
		if len(u.Decls) == 0 || u.Decls[0] == nil || u.Decls[0].K != "Type" || u.Decls[0].Sym != "T:"+u.Name {
			v.add("schema", u.Name, "", "a unit holds exactly one top-level Type, T:%s", u.Name)
		}
		for i, d := range u.Decls {
			// stage L adds module-level functions after the type (R28's forwarders); stage J has the type alone; stage O
			// adds O4's engine right after it
			engine := i == 1 && d != nil && d.K == "Type" && d.By == O4Name && c.Header.Stage == StageO
			if i > 0 && !engine && (d == nil || d.K != "Method" || c.Header.Stage == StageJ) {
				v.add("schema", u.Name, fmt.Sprintf("/decls[%d]", i), "a unit holds exactly one top-level Type, T:%s, "+
					"in stage L module-level Methods after it, and in stage O O4's engine right after the Type", u.Name)
			}
		}
		for i, d := range u.Decls {
			if d == nil {
				continue
			}
			if d.By == "" {
				v.add("I6", u.Name, fmt.Sprintf("/decls[%d]", i), "a unit's declaration names the pass that made it")
			}
			v.node(d, fmt.Sprintf("/decls[%d]", i), ctx{})
		}
	}
	return v.problems
}

type verifier struct {
	c        *Corpus
	declared map[string]bool // corpus declaration symbols
	world    map[string]bool
	ran      map[string]bool
	unit     string
	problems Problems
}

func (v *verifier) add(inv, unit, path, format string, args ...any) {
	v.problems = append(v.problems, Problem{inv, unit, path, fmt.Sprintf(format, args...)})
}

func (v *verifier) header() {
	h := &v.c.Header
	if h.Schema != Schema {
		v.add("schema", "", "corpus.json", "schema %q, want %q", h.Schema, Schema)
	}
	if h.Stage != StageJ && h.Stage != StageJL && h.Stage != StageL && h.Stage != StageO {
		v.add("schema", "", "corpus.json", "stage %q", h.Stage)
	}
	for _, p := range h.Passes {
		v.ran[p.Name] = true
	}
	var names []string
	for _, u := range v.c.Units {
		names = append(names, u.Name)
		if u.Schema != Schema {
			v.add("schema", u.Name, "", "schema %q", u.Schema)
		}
	}
	if !sortedUnique(names) {
		v.add("I9", "", "corpus.json", "units are not sorted and unique")
	}
	if strings.Join(names, "\n") != strings.Join(h.Units, "\n") {
		v.add("I9", "", "corpus.json", "the header's units differ from the corpus's")
	}
	var syms []string
	for _, s := range v.c.World.Symbols {
		syms = append(syms, s.Sym)
		v.world[s.Sym] = true
		if !sort.StringsAreSorted(s.Mods) {
			v.add("I9", "", "world.json", "%s: mods are not sorted", s.Sym)
		}
		if v.ran[WorldName] {
			switch {
			case s.Element == "":
				v.add("I3", "", "world.json", "%s without its element ID after world", s.Sym)
			case s.Status != StatusMapped && s.Status != StatusExcluded && s.Status != StatusUnmapped:
				v.add("I3", "", "world.json", "%s: status %q after world", s.Sym, s.Status)
			}
		}
	}
	if !sortedUnique(syms) {
		v.add("I9", "", "world.json", "symbols are not sorted and unique")
	}
}

func sortedUnique(list []string) bool {
	for i := 1; i < len(list); i++ {
		if list[i-1] >= list[i] {
			return false
		}
	}
	return true
}

// memberPath is the path of a node in a Type's members.
var memberPath = regexp.MustCompile(`/members\[\d+\]$`)

// ctx is what a node's checks need from its ancestors.
type ctx struct {
	implicit bool            // the node or an ancestor is implicit
	locals   map[string]bool // the locals declared in the enclosing method, nil outside one
	captures int             // the innermost class's capture count
	local    bool            // inside a local or anonymous class (no element IDs)
	// partial is a member a body pass has partly refused, in stage JL: the refused forms took the locals and local
	// classes they declared with them, so references to those are not dangling (pending replaces the member)
	partial bool
}

// scopeOwners own a local scope.
var scopeOwners = map[string]bool{"Method": true, "Init": true, "Field": true, "EnumConstant": true}

// references are the kinds whose sym names something declared elsewhere, by the symbol prefix they take.
var references = map[string]string{"Call": "M:", "New": "M:", "CtorCall": "M:", "MethodRef": "M:",
	"GetField": "F:", "GetStatic": "F:", "Access": ""}

// sigFields hold one type signature; sigLists hold a list of them.
var sigFields = []string{"t", "type", "super", "returns", "iface", "opType"}

func (v *verifier) node(n *Node, path string, c ctx) {
	spec := Spec(n.K)
	c.implicit = c.implicit || n.Implicit
	if spec == nil {
		v.add("schema", v.unit, path, "unknown kind %q", n.K)
		return
	}
	set := n.SetFields()
	for _, f := range set {
		if !spec.Allows(f) {
			v.add("schema", v.unit, path, "%s has no field %s", n.K, f)
		}
	}
	for _, f := range spec.Required {
		if !contains(set, f) {
			inv := "schema"
			if f == "t" || f == "sym" || f == "method" {
				inv = "I1"
			}
			v.add(inv, v.unit, path, "%s without %s", n.K, f)
		}
	}
	if !spec.InStage(v.c.Header.Stage) {
		v.add("I4", v.unit, path, "%s in stage %s", n.K, v.c.Header.Stage)
	}
	v.stageForms(n, path)
	for _, msg := range v.c.factProblems(n) {
		v.add("I12", v.unit, path, "%s", msg)
	}
	if n.K == "Refused" && v.c.Header.Stage != StageJ && v.c.Header.Stage != StageJL {
		if !memberPath.MatchString(path) {
			v.add("I7", v.unit, path, "a refusal outside a type's members in stage %s (its member is pending)",
				v.c.Header.Stage)
		} else if n.Element == "" {
			v.add("I7", v.unit, path, "a pending member without its element")
		}
	}
	if len(n.P) != 2 && !c.implicit {
		v.add("pos", v.unit, path, "%s without a source position", n.K)
	}
	if spec.Category == Decl && n.K != "Param" && n.K != "TypeParam" && n.Line <= 0 && !c.implicit {
		v.add("pos", v.unit, path, "%s without a line", n.K)
	}
	if n.By != "" && !v.ran[n.By] {
		v.add("I6", v.unit, path, "made by %s, which did not run", n.By)
	}
	if scopeOwners[n.K] && v.c.Header.Stage == StageJL && holdsRefusal(n) {
		c.partial = true
	}
	v.symbols(n, path, c)
	if n.K == "Type" && (n.Nesting == "local" || n.Nesting == "anonymous") {
		c.local = true
	}
	switch n.K {
	case "Type", "Method", "Field", "EnumConstant":
		// O4's engine is no Java element (no row; its members keep theirs)
		if v.ran[WorldName] && !c.local && n.Element == "" && !(n.K == "Type" && n.By == O4Name) {
			v.add("I3", v.unit, path, "%s %s without its element ID after world", n.K, n.Sym)
		}
	}
	if !sort.StringsAreSorted(n.Inferred) {
		v.add("I9", v.unit, path, "inferred type arguments are not sorted")
	}

	// locals
	switch {
	case n.K == "Type":
		for _, l := range n.Captures {
			v.local(l, path+"/captures", c)
		}
		c.locals, c.captures = nil, len(n.Captures)
	case scopeOwners[n.K]:
		c.locals = v.declaredLocals(n, path)
	}
	if n.K == "Local" {
		v.local(n.Local, path, c)
	}
	if n.K == "Lambda" {
		for _, l := range n.Captures {
			v.local(l, path+"/captures", c)
		}
	}
	for _, ch := range n.Children() {
		p := path + "/" + ch.Field
		if ch.Index >= 0 {
			p += "[" + strconv.Itoa(ch.Index) + "]"
		}
		v.node(ch.Node, p, c)
	}
}

// stageForms checks the J-only forms of kinds that stage L keeps (compiler-ir.md 1.2).
func (v *verifier) stageForms(n *Node, path string) {
	if v.c.Header.Stage == StageJ || v.c.Header.Stage == StageJL {
		return
	}
	bad := ""
	switch {
	case n.K == "Conv" && (n.Kind == "box" || n.Kind == "unbox" || n.Kind == "string"):
		bad = "a " + n.Kind + " Conv"
	case n.K == "Try" && len(n.Resources) > 0:
		bad = "a Try with resources"
	case (n.K == "Switch" || n.K == "SwitchExpr") && stageOnlyJ(n):
		bad = "a " + n.Kind + " " + n.K // a String or D enum switch control lowered (B40, B42) is stage L's
	case n.K == "CompoundAssign":
		for _, c := range n.Conv {
			if strings.HasPrefix(c, "narrow:") {
				bad = "a narrowing CompoundAssign"
			}
		}
	}
	if bad != "" {
		v.add("I4", v.unit, path, "%s in stage %s", bad, v.c.Header.Stage)
	}
}

// known reports whether a symbol is declared in the corpus or the world.
func (v *verifier) known(sym string) bool { return v.declared[sym] || v.world[sym] }

func (v *verifier) symbols(n *Node, path string, c ctx) {
	if prefix, ok := references[n.K]; ok && n.Sym != "" {
		switch {
		case prefix != "" && !strings.HasPrefix(n.Sym, prefix):
			v.add("I1", v.unit, path, "%s names %q, not a %s symbol", n.K, n.Sym, prefix)
		case !v.known(n.Sym):
			v.add("I3", v.unit, path, "%s names %s, which nothing declares", n.K, n.Sym)
		}
	}
	if n.Method != "" {
		if !strings.HasPrefix(n.Method, "M:") {
			v.add("I1", v.unit, path, "%s's method %q is not an M: symbol", n.K, n.Method)
		} else if !v.known(n.Method) {
			v.add("I3", v.unit, path, "%s's method %s: nothing declares it", n.K, n.Method)
		}
	}
	var sigs []string
	for _, f := range sigFields {
		switch f {
		case "t":
			sigs = append(sigs, n.T)
		case "type":
			sigs = append(sigs, n.Type)
		case "super":
			sigs = append(sigs, n.Super)
		case "returns":
			sigs = append(sigs, n.Returns)
		case "iface":
			sigs = append(sigs, n.Iface)
		case "opType":
			sigs = append(sigs, n.OpType)
		}
	}
	sigs = append(append(append(append(sigs, n.Interfaces...), n.Throws...), n.Bounds...), n.TypeArgs...)
	sigs = append(sigs, n.Types...)
	for _, s := range n.Inferred {
		_, t, _ := strings.Cut(s, "=")
		sigs = append(sigs, t)
	}
	for _, s := range n.Conv {
		_, t, _ := strings.Cut(s, ":")
		sigs = append(sigs, t)
	}
	for _, s := range sigs {
		for _, cls := range Classes(s) {
			if !v.known("T:"+cls) && !c.partial {
				v.add("I3", v.unit, path, "%s names class %s, which nothing declares", n.K, cls)
			}
		}
	}
}

// declaredLocals are the locals a scope owner declares (its parameters, variables, catch, foreach and pattern
// variables, and its lambdas' parameters), not those of the classes nested in it.
func (v *verifier) declaredLocals(owner *Node, path string) map[string]bool {
	out := map[string]bool{}
	var walk func(n *Node)
	walk = func(n *Node) {
		if n != owner && (n.K == "Type" || scopeOwners[n.K]) {
			return
		}
		if (n.K == "Param" || n.K == "Var" || n.K == "Hoist") && n.Local != "" {
			if out[n.Local] {
				v.add("I3", v.unit, path, "local %s is declared twice", n.Local)
			}
			out[n.Local] = true
		}
		for _, c := range n.Children() {
			walk(c.Node)
		}
	}
	walk(owner)
	return out
}

func (v *verifier) local(sym, path string, c ctx) {
	switch {
	case strings.HasPrefix(sym, "K"):
		i, err := strconv.Atoi(sym[1:])
		if err != nil || i < 0 || i >= c.captures {
			v.add("I3", v.unit, path, "%s is not a capture of its class", sym)
		}
	case strings.HasPrefix(sym, "L"):
		if (c.locals == nil || !c.locals[sym]) && !c.partial {
			v.add("I3", v.unit, path, "local %s is not declared in its method", sym)
		}
	default:
		v.add("I1", v.unit, path, "%q is not a local symbol", sym)
	}
}

// holdsRefusal reports whether a member's subtree holds a Refused node.
func holdsRefusal(n *Node) bool {
	found := false
	Walk(n, "", func(_ string, c *Node) bool {
		found = found || c.K == "Refused"
		return !found
	})
	return found
}
