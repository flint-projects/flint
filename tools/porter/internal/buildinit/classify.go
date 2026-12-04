// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package buildinit

import (
	"fmt"
	"sort"
	"strings"

	"flint/tools/porter/internal/ir"
)

// PlanSchema is init-plan.json's schema id.
const PlanSchema = "flint.init-plan/1"

// The class decisions (G3: graalvm-design.md 7.1 and 7.3).
const (
	InitBuild   = "build"   // initialized at build time: its fields take S0-S3
	InitRuntime = "runtime" // initialized at run time under O13's guard: its fields are S4
)

// The field forms (graalvm-design.md 7.1), and the other rules a static may go to.
const (
	FormS0 = "S0" // a javac constant: D enum (B33)
	FormS1 = "S1" // immutable data: enum or static immutable
	FormS2 = "S2" // a static object graph built at compile time
	FormS3 = "S3" // a lazy field (B45's getter)
	FormS4 = "S4" // a guarded class (O13)
	// FormHandle is a VarHandle or MethodHandle static: R29 removes it (not build-time initialization).
	FormHandle = "handle"
	// FormMutable is a static written after initialization: it needs shared storage, not static data.
	FormMutable = "mutable"
	// FormPending is a build class's field before evaluation gives its value.
	FormPending = "pending"
)

// Plan is init-plan.json (flint.init-plan/1): one entry per class with a static initializer, sorted by symbol.
type Plan struct {
	Schema  string       `json:"schema"`
	Corpus  string       `json:"corpus,omitempty"` // the corpus's digest (I10)
	Classes []*ClassPlan `json:"classes"`
}

// ClassPlan is one class's decision.
type ClassPlan struct {
	Class    string       `json:"class"`
	Init     string       `json:"init"`
	Reasons  []string     `json:"reasons,omitempty"`  // why runtime (or what a build class relies on)
	Triggers []string     `json:"triggers,omitempty"` // the corpus classes its initializer initializes first
	Order    []string     `json:"order,omitempty"`    // S8: the other members of its initialization cycle
	Tier     string       `json:"tier,omitempty"`     // how its values were evaluated: simulator, temurin
	Fields   []*FieldPlan `json:"fields,omitempty"`
}

// FieldPlan is one static field's form.
type FieldPlan struct {
	Field  string `json:"field"`
	Form   string `json:"form"`
	Reason string `json:"reason,omitempty"`
	Bytes  int    `json:"bytes,omitempty"` // S1/S2: estimated D static data
}

// Plan finds a class's plan.
func (p *Plan) Class(sym string) *ClassPlan {
	i := sort.Search(len(p.Classes), func(i int) bool { return p.Classes[i].Class >= sym })
	if i < len(p.Classes) && p.Classes[i].Class == sym {
		return p.Classes[i]
	}
	return nil
}

// Field finds a field's plan.
func (c *ClassPlan) Field(sym string) *FieldPlan {
	for _, f := range c.Fields {
		if f.Field == sym {
			return f
		}
	}
	return nil
}

// Classifier holds what classification reads.
type Classifier struct {
	X       *Index
	Policy  *Policy
	Uses    Uses
	A       *Analyzer
	Effects map[string]*Effects // T: -> its initializer's summary
	immut   map[string]int      // immutableType memo: 0 unknown, 1 yes, 2 no, 3 in progress
}

// HasClinit reports whether a type has a static initializer to run: a non-constant static field initializer, a
// static block, or enum constants.
func HasClinit(t *Type) bool {
	for _, m := range t.Node.Members {
		switch {
		case m.K == "Field" && m.Init != nil && (hasMod(m, "static") || t.Interface()) && m.C == "":
			return true
		case m.K == "Init" && m.Static, m.K == "EnumConstant":
			return true
		}
	}
	return false
}

// Classify decides every class with a static initializer (G3's rules S1-S10 on the CHA summaries).
func Classify(x *Index, p *Policy) (*Plan, *Classifier) {
	p.NoteBlockHandles(x)
	c := &Classifier{X: x, Policy: p, Uses: ScanUses(x), A: NewAnalyzer(x, p), immut: map[string]int{}}
	c.A.uses = c.Uses
	var types []*Type
	for _, s := range x.Sorted() {
		if t := x.Types[s]; HasClinit(t) {
			types = append(types, t)
		}
	}
	c.Effects = c.A.ClinitAll(types)
	plan := &Plan{Schema: PlanSchema}
	byClass := map[string]*ClassPlan{}
	for _, t := range types {
		cp := &ClassPlan{Class: t.Sym, Init: InitBuild}
		e := c.Effects[t.Sym]
		cp.Reasons = append(cp.Reasons, c.local(t, e)...)
		for _, tr := range sortedKeys(e.Triggers) {
			if tt := x.Types[tr]; tt != nil && tr != t.Sym && HasClinit(tt) {
				cp.Triggers = append(cp.Triggers, tr)
			}
		}
		if len(cp.Reasons) > 0 {
			cp.Init = InitRuntime
		}
		plan.Classes = append(plan.Classes, cp)
		byClass[t.Sym] = cp
	}
	// S1 and dependencies: a class is build only if its relevant supertypes and every class its initializer
	// triggers are build (or have nothing to initialize)
	for changed := true; changed; {
		changed = false
		for _, cp := range plan.Classes {
			if cp.Init != InitBuild {
				continue
			}
			t := x.Types[cp.Class]
			for _, s := range c.relevantSupers(t) {
				if sp := byClass[s]; sp != nil && sp.Init != InitBuild {
					cp.Init = InitRuntime
					cp.Reasons = append(cp.Reasons, "S1: its supertype "+strings.TrimPrefix(s, "T:")+
						" initializes at run time")
					changed = true
					break
				}
			}
			if cp.Init != InitBuild {
				continue
			}
			for _, tr := range cp.Triggers {
				if tp := byClass[tr]; tp != nil && tp.Init != InitBuild {
					cp.Init = InitRuntime
					cp.Reasons = append(cp.Reasons, "its initializer initializes "+strings.TrimPrefix(tr, "T:")+
						", which initializes at run time")
					changed = true
					break
				}
			}
		}
	}
	// S8: initialization cycles among build classes
	for _, scc := range c.cycles(plan, byClass) {
		for _, s := range scc {
			cp := byClass[s]
			for _, o := range scc {
				if o != s {
					cp.Order = append(cp.Order, o)
				}
			}
		}
	}
	for _, cp := range plan.Classes {
		c.fieldForms(cp)
	}
	return plan, c
}

// relevantSupers are the supertypes JLS 12.4.2 initializes first: the superclass chain, and the superinterfaces that
// declare default methods (S1).
func (c *Classifier) relevantSupers(t *Type) []string {
	var out []string
	if !t.Interface() {
		for s := c.X.Types[t.Super]; s != nil; s = c.X.Types[s.Super] {
			out = append(out, s.Sym)
			if s.Super == "" {
				break
			}
		}
	}
	seen := map[string]bool{}
	var ifaces func(*Type)
	ifaces = func(t *Type) {
		for _, i := range t.Ifaces {
			it := c.X.Types[i]
			if it == nil || seen[i] {
				continue
			}
			seen[i] = true
			for _, m := range it.Node.Members {
				if m.K == "Method" && m.Body != nil && !hasMod(m, "static") {
					out = append(out, i)
					break
				}
			}
			ifaces(it)
		}
	}
	if !t.Interface() {
		ifaces(t)
		for s := c.X.Types[t.Super]; s != nil; s = c.X.Types[s.Super] {
			ifaces(s)
			if s.Super == "" {
				break
			}
		}
	}
	sort.Strings(out)
	return out
}

// local are the reasons a class's own initializer can't run at build time (S2, S3, S5, S10).
func (c *Classifier) local(t *Type, e *Effects) []string {
	var out []string
	for _, u := range e.Unsafe {
		out = append(out, "S3: "+u)
	}
	foreignMutable := ""
	for _, f := range sortedKeys(e.Writes) {
		if owner, _, _ := SplitField(f); owner != t.Sym {
			out = append(out, "S2: writes "+f+", a static of another class")
		}
	}
	for _, f := range sortedKeys(e.Reads) {
		owner, _, _ := SplitField(f)
		if owner == t.Sym {
			continue
		}
		fd := c.X.Fields[f]
		if fd == nil {
			continue
		}
		if !c.final(fd) {
			out = append(out, "S10: reads "+f+", a static another class may change")
			continue
		}
		if foreignMutable == "" && c.mutableRef(fd) {
			foreignMutable = f
		}
	}
	for _, m := range sortedKeys(e.Mutates) {
		switch {
		case m == "*":
			if foreignMutable != "" {
				out = append(out, "S2: may change an object it didn't allocate, and reads "+foreignMutable+
					", another class's mutable object")
			}
		default:
			if owner, _, _ := SplitField(m); owner != t.Sym {
				out = append(out, "S2: changes the object "+m+" holds, a static of another class")
			}
		}
	}
	return out
}

// final reports whether a static is final for build-time initialization: Java final, or effectively final (S10:
// private or package-private, and never assigned outside its owner's initializer).
func (c *Classifier) final(f *ir.Node) bool {
	t := c.X.Owner[f]
	if hasMod(f, "final") || t != nil && t.Interface() {
		return true
	}
	if hasMod(f, "public") || hasMod(f, "protected") {
		return false
	}
	return !c.Uses.WrittenOutsideInit(f.Sym)
}

// mutableRef reports whether a final static holds an object some code may change: a reference other than a deeply
// immutable value (String, a box, a final class of final immutable fields), unless it is an array only read by
// element and length outside its initializer, of immutable elements.
func (c *Classifier) mutableRef(f *ir.Node) bool {
	sig := ir.Erase(f.Type, nil)
	switch {
	case !strings.HasPrefix(sig, "L") && !strings.HasPrefix(sig, "["):
		return false
	case strings.HasPrefix(sig, "["):
		return !(c.immutableSig(sig[1:]) && c.Uses.ReadOnlyOutsideInit(f.Sym, true))
	}
	return !c.immutableSig(sig)
}

var immutableBoxes = map[string]bool{"T:java.lang.String": true, "T:java.lang.Integer": true, "T:java.lang.Long": true,
	"T:java.lang.Short": true, "T:java.lang.Byte": true, "T:java.lang.Character": true, "T:java.lang.Boolean": true,
	"T:java.lang.Float": true, "T:java.lang.Double": true}

// immutableSig reports whether a descriptor's values are deeply immutable.
func (c *Classifier) immutableSig(sig string) bool {
	if !strings.HasPrefix(sig, "L") {
		return !strings.HasPrefix(sig, "[")
	}
	t := TypeOfSig(sig)
	if immutableBoxes[t] {
		return true
	}
	switch c.immut[t] {
	case 1:
		return true
	case 2, 3:
		return false
	}
	c.immut[t] = 3
	ok := c.immutableClass(t)
	c.immut[t] = 2
	if ok {
		c.immut[t] = 1
	}
	return ok
}

func (c *Classifier) immutableClass(sym string) bool {
	t := c.X.Types[sym]
	if t == nil || t.Interface() || !c.X.Closed(t) || len(t.Subs) > 0 {
		return false
	}
	for s := t; s != nil; s = c.X.Types[s.Super] {
		for _, f := range s.Fields {
			if hasMod(f, "static") {
				continue
			}
			if !hasMod(f, "final") || !c.immutableSig(ir.Erase(f.Type, nil)) {
				return false
			}
		}
		if s.Super == "" {
			break
		}
	}
	return true
}

// cycles are the strongly connected components of size > 1 of the trigger graph among build classes (S8).
func (c *Classifier) cycles(plan *Plan, byClass map[string]*ClassPlan) [][]string {
	index, low := map[string]int{}, map[string]int{}
	onStack := map[string]bool{}
	var stack []string
	var out [][]string
	n := 0
	var visit func(string)
	visit = func(v string) {
		index[v], low[v] = n, n
		n++
		stack = append(stack, v)
		onStack[v] = true
		for _, w := range byClass[v].Triggers {
			if wp := byClass[w]; wp == nil || wp.Init != InitBuild {
				continue
			}
			if _, seen := index[w]; !seen {
				visit(w)
				low[v] = min(low[v], low[w])
			} else if onStack[w] {
				low[v] = min(low[v], index[w])
			}
		}
		if low[v] == index[v] {
			var scc []string
			for {
				w := stack[len(stack)-1]
				stack = stack[:len(stack)-1]
				onStack[w] = false
				scc = append(scc, w)
				if w == v {
					break
				}
			}
			if len(scc) > 1 {
				sort.Strings(scc)
				out = append(out, scc)
			}
		}
	}
	for _, cp := range plan.Classes {
		if _, seen := index[cp.Class]; !seen && cp.Init == InitBuild {
			visit(cp.Class)
		}
	}
	sort.Slice(out, func(i, j int) bool { return out[i][0] < out[j][0] })
	return out
}

// fieldForms gives each static field its form before evaluation: S0 for a constant, handle and mutable by rule,
// S4 in a run-time class, pending in a build class (evaluation decides S1-S3).
func (c *Classifier) fieldForms(cp *ClassPlan) {
	t := c.X.Types[cp.Class]
	for _, m := range t.Node.Members {
		if m.K != "Field" && m.K != "EnumConstant" {
			continue
		}
		if m.K == "Field" && !hasMod(m, "static") && !t.Interface() {
			continue
		}
		fp := &FieldPlan{Field: m.Sym}
		switch {
		case m.C != "":
			fp.Form = FormS0
		case m.K == "Field" && c.Policy.HandleField(m):
			fp.Form, fp.Reason = FormHandle, "R29 removes the handle (unsafe-varhandle)"
		case m.K == "Field" && !c.final(m):
			fp.Form, fp.Reason = FormMutable, "written after initialization (S10): shared static storage, not data"
		case cp.Init == InitRuntime:
			fp.Form = FormS4
		default:
			fp.Form = FormPending
		}
		cp.Fields = append(cp.Fields, fp)
	}
}

// Summary counts the plan's decisions.
func (p *Plan) Summary() string {
	classes := map[string]int{}
	forms := map[string]int{}
	for _, c := range p.Classes {
		classes[c.Init]++
		for _, f := range c.Fields {
			forms[f.Form]++
		}
	}
	var parts []string
	for _, k := range []string{InitBuild, InitRuntime} {
		parts = append(parts, fmt.Sprintf("%s %d", k, classes[k]))
	}
	var fs []string
	for k := range forms {
		fs = append(fs, k)
	}
	sort.Strings(fs)
	for _, k := range fs {
		parts = append(parts, fmt.Sprintf("%s %d", k, forms[k]))
	}
	return fmt.Sprintf("%d classes: %s", len(p.Classes), strings.Join(parts, ", "))
}
