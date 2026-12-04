// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package buildinit

import (
	"fmt"
	"math"
	"sort"
	"strconv"
	"strings"

	"flint/tools/porter/internal/ir"
)

// buildOrder is the build classes in an initialization order: relevant supertypes and triggered classes first,
// ties by symbol (reverse when alt is set: the perturbation run's other valid order).
func (r *Result) buildOrder(alt bool) []string {
	var build []string
	for _, c := range r.Plan.Classes {
		if c.Init == InitBuild {
			build = append(build, c.Class)
		}
	}
	if alt {
		sort.Sort(sort.Reverse(sort.StringSlice(build)))
	}
	done := map[string]bool{}
	var out []string
	var visit func(string)
	visit = func(s string) {
		if done[s] {
			return
		}
		done[s] = true
		cp := r.Plan.Class(s)
		if cp == nil || cp.Init != InitBuild {
			return
		}
		deps := append(r.Classifier.relevantSupers(r.Index.Types[s]), cp.Triggers...)
		if alt {
			sort.Sort(sort.Reverse(sort.StringSlice(deps)))
		}
		for _, d := range deps {
			visit(d)
		}
		out = append(out, s)
	}
	for _, s := range build {
		visit(s)
	}
	return out
}

// evaluate runs tier 1 and, when asked, tier 2 with its perturbation and order runs, then decides every field.
func (r *Result) evaluate(o Options) error {
	log := o.Log
	if log == nil {
		log = func(string) {}
	}
	order := r.buildOrder(false)
	sim := NewSimulator(r.Index, r.Plan, r.Classifier.Policy)
	r.Simulated, r.SimAborts = map[string]*ClassSnap{}, map[string]string{}
	for _, c := range order {
		snap, why := sim.SimulateClass(c)
		if snap != nil {
			r.Simulated[c] = snap
		} else {
			r.SimAborts[c] = why
		}
	}
	log(fmt.Sprintf("init-plan: %d build classes, %d simulated, %d left to Temurin", len(order),
		len(r.Simulated), len(r.SimAborts)))
	final := map[string]*ClassSnap{}
	tier := map[string]string{}
	if !o.Temurin {
		for c, s := range r.Simulated {
			final[c] = s
			tier[c] = "simulator"
		}
		for c, why := range r.SimAborts {
			final[c] = &ClassSnap{Class: c, Status: SnapMissing, Reason: "no Temurin run, and the simulator: " + why}
		}
	} else {
		if o.Scratch == "" {
			return fmt.Errorf("tier 2 needs a scratch directory (--out)")
		}
		pol := r.Classifier.Policy
		base, err := r.runTemurin(o, Variant{Name: "base", Order: order})
		if err != nil {
			return err
		}
		pert, err := r.runTemurin(o, Variant{Name: "perturbed", Order: r.buildOrder(true),
			Env: pol.Perturbation.Env, Props: pol.Perturbation.Properties, VM: pol.Perturbation.VM})
		if err != nil {
			return err
		}
		if base.Note != "" {
			log("init-plan: driver: " + strings.TrimSpace(base.Note))
		}
		orderRuns, err := r.orderRuns(o, order)
		if err != nil {
			return err
		}
		for _, c := range order {
			cs := base.Classes[c]
			if cs == nil {
				final[c] = &ClassSnap{Class: c, Status: SnapMissing, Reason: "Temurin didn't report the class"}
				continue
			}
			final[c] = cs
			tier[c] = "temurin"
			if cs.Status != SnapOK {
				continue
			}
			if why := orderRuns[c]; why != "" {
				cs.Status, cs.Reason = SnapOrder, why
				continue
			}
			if p := pert.Classes[c]; p == nil || p.Status != SnapOK || p.Canonical() != cs.Canonical() {
				cs.Status, cs.Reason = SnapEnv, "the perturbation run differs: "+firstDiff(cs, p)
				continue
			}
			if s := r.Simulated[c]; s != nil {
				if s.Canonical() != cs.Canonical() {
					cs.Status, cs.Reason = SnapDisagree, "the simulator disagrees with Temurin: "+firstDiff(cs, s)
					continue
				}
				tier[c] = "simulator+temurin"
			}
		}
		r.applySharing(final, base.Sharing)
	}
	r.Snapshot = &Snapshot{Schema: SnapshotSchema}
	if o.Temurin {
		r.Snapshot.Java = TemurinJava
	}
	for _, c := range order {
		cs := final[c]
		if cs.Status != SnapOK {
			// a demoted class's values aren't static data, and may be the build machine's
			cs.Fields, cs.Objects = nil, nil
		}
		r.Snapshot.Classes = append(r.Snapshot.Classes, cs)
	}
	sort.Slice(r.Snapshot.Classes, func(i, j int) bool { return r.Snapshot.Classes[i].Class < r.Snapshot.Classes[j].Class })
	for _, cp := range r.Plan.Classes {
		if cp.Init != InitBuild {
			continue
		}
		cp.Tier = tier[cp.Class]
		r.decide(cp, final[cp.Class])
	}
	r.propagateRuntime()
	return nil
}

// propagateRuntime keeps S1 and the trigger rule after evaluation demoted classes: a build class whose relevant
// supertype or triggered class now initializes at run time does too.
func (r *Result) propagateRuntime() {
	for changed := true; changed; {
		changed = false
		for _, cp := range r.Plan.Classes {
			if cp.Init != InitBuild {
				continue
			}
			deps := append(r.Classifier.relevantSupers(r.Index.Types[cp.Class]), cp.Triggers...)
			for _, d := range deps {
				if dp := r.Plan.Class(d); dp != nil && dp.Init != InitBuild {
					cp.Init = InitRuntime
					cp.Reasons = append(cp.Reasons, "after evaluation: it needs "+strings.TrimPrefix(d, "T:")+
						", which initializes at run time")
					for _, f := range cp.Fields {
						switch f.Form {
						case FormS1, FormS2, FormS3, FormPending:
							f.Form, f.Reason, f.Bytes = FormS4, "", 0
						}
					}
					changed = true
					break
				}
			}
		}
	}
}

// firstDiff is the first line where two class snapshots differ.
func firstDiff(a, b *ClassSnap) string {
	if b == nil {
		return "the class is missing"
	}
	if b.Status != SnapOK {
		return "status " + b.Status + " " + b.Reason
	}
	al, bl := strings.Split(a.Canonical(), "\n"), strings.Split(b.Canonical(), "\n")
	for i := 0; i < len(al) || i < len(bl); i++ {
		var x, y string
		if i < len(al) {
			x = al[i]
		}
		if i < len(bl) {
			y = bl[i]
		}
		if x != y {
			// the place only: the values may be the build machine's (a path, a user name)
			return "at " + diffKey(x, y)
		}
	}
	return "no line differs"
}

// diffKey is what two differing canonical lines describe: a field, or an object id.
func diffKey(x, y string) string {
	line := x
	if line == "" {
		line = y
	}
	if k, _, ok := strings.Cut(line, "="); ok && strings.HasPrefix(line, "F:") {
		return k
	}
	if k, _, ok := strings.Cut(line, " "); ok {
		return "object " + k
	}
	return "the end of the snapshot"
}

// orderRuns runs S8: each initialization cycle of at most budgets.orderMembers classes once per member as the
// first trigger; a member whose snapshot changes with the order gets a reason.
func (r *Result) orderRuns(o Options, order []string) (map[string]string, error) {
	out := map[string]string{}
	seen := map[string]bool{}
	limit := r.Classifier.Policy.Budgets.OrderMembers
	for _, cp := range r.Plan.Classes {
		if cp.Init != InitBuild || len(cp.Order) == 0 || seen[cp.Class] {
			continue
		}
		scc := append([]string{cp.Class}, cp.Order...)
		sort.Strings(scc)
		for _, s := range scc {
			seen[s] = true
		}
		if len(scc) > limit {
			for _, s := range scc {
				out[s] = fmt.Sprintf("S8: an initialization cycle of %d classes (cap %d)", len(scc), limit)
			}
			continue
		}
		var first map[string]string
		for i, lead := range scc {
			ord := []string{lead}
			for _, s := range order {
				if s != lead {
					ord = append(ord, s)
				}
			}
			run, err := r.runTemurin(o, Variant{Name: fmt.Sprintf("order-%s-%d", strings.TrimPrefix(scc[0], "T:"), i),
				Order: ord})
			if err != nil {
				return nil, err
			}
			got := map[string]string{}
			for _, s := range scc {
				if c := run.Classes[s]; c != nil {
					got[s] = c.Status + "\n" + c.Canonical()
				}
			}
			if first == nil {
				first = got
				continue
			}
			for _, s := range scc {
				if got[s] != first[s] {
					out[s] = "S8: the snapshot depends on which class of its cycle initializes first (" +
						strings.TrimPrefix(lead, "T:") + ")"
				}
			}
		}
	}
	return out, nil
}

// applySharing turns V16's sharing into aliases and refusals: a build class's static that holds the root object of
// another build class's graph becomes an alias of that static; one that reaches an object inside it can't be D
// static data. Sharing with a run-time class's static needs nothing: that class reads the build class's static at
// run time and finds the same object.
func (r *Result) applySharing(final map[string]*ClassSnap, shares []Share) {
	for _, sh := range shares {
		other, _, _ := SplitField(sh.Other)
		cp := r.Plan.Class(other)
		cs := final[other]
		if cp == nil || cp.Init != InitBuild || cs == nil || cs.Status != SnapOK {
			continue
		}
		f := cs.Field(sh.Other)
		if f == nil || f.Refused != "" {
			continue
		}
		if sh.Kind == "root" && RefID(f.Value) > 0 {
			f.Value = "r:" + sh.Field
			continue
		}
		f.Refused = "V16: shares an object with the graph of " + sh.Field + ", another module's static data"
	}
	for _, cs := range final {
		cs.prune()
	}
}

// prune drops the objects no field reaches any more (after aliasing), renumbering the rest in order.
func (c *ClassSnap) prune() {
	if len(c.Objects) == 0 {
		return
	}
	reach := map[int]bool{}
	var mark func(string)
	mark = func(v string) {
		id := RefID(v)
		if id == 0 || reach[id] {
			return
		}
		reach[id] = true
		o := c.Object(id)
		if o == nil {
			return
		}
		for _, f := range o.Fields {
			mark(f[1])
		}
		for _, e := range o.Values {
			mark(e)
		}
	}
	for _, f := range c.Fields {
		mark(f.Value)
	}
	if len(reach) == len(c.Objects) {
		return
	}
	renum := map[int]int{}
	var kept []*SnapObj
	for _, o := range c.Objects {
		if reach[o.ID] {
			renum[o.ID] = len(kept) + 1
			kept = append(kept, o)
		}
	}
	re := func(v string) string {
		if id := RefID(v); id > 0 {
			return "@" + strconv.Itoa(renum[id])
		}
		return v
	}
	for i := range c.Fields {
		c.Fields[i].Value = re(c.Fields[i].Value)
	}
	for _, o := range kept {
		o.ID = renum[o.ID]
		for j := range o.Fields {
			o.Fields[j][1] = re(o.Fields[j][1])
		}
		for j := range o.Values {
			o.Values[j] = re(o.Values[j])
		}
	}
	c.Objects = kept
	c.countRefs()
}

// decide gives each pending field of a build class its form from its evaluated value (graalvm-design.md 7.4).
func (r *Result) decide(cp *ClassPlan, cs *ClassSnap) {
	if cs == nil || cs.Status != SnapOK {
		reason := "no snapshot"
		if cs != nil {
			reason = cs.Status + ": " + cs.Reason
		}
		cp.Init = InitRuntime
		cp.Reasons = append(cp.Reasons, "evaluation: "+reason)
		for _, f := range cp.Fields {
			if f.Form == FormPending {
				f.Form = FormS4
			}
		}
		return
	}
	budget := r.Classifier.Policy.Budgets.SnapshotBytes
	for _, f := range cp.Fields {
		if f.Form != FormPending {
			continue
		}
		sf := cs.Field(f.Field)
		fd := r.Index.Fields[f.Field]
		switch {
		case sf == nil:
			f.Form, f.Reason = FormS3, "the snapshot has no value for it"
		case sf.Refused != "":
			f.Form, f.Reason = FormS3, sf.Refused
		default:
			f.Form, f.Reason, f.Bytes = r.formOf(fd, sf.Value, cs)
			if f.Bytes > budget && f.Form == FormS2 {
				f.Form, f.Reason = FormS3, fmt.Sprintf("%d bytes of static data, over the %d-byte budget",
					f.Bytes, budget)
			}
		}
	}
}

// formOf is the form of an evaluated value (fd is nil for an enum constant).
func (r *Result) formOf(fd *ir.Node, v string, cs *ClassSnap) (form, reason string, bytes int) {
	switch {
	case v == "null":
		return FormS1, "null", 0
	case strings.HasPrefix(v, "s:"):
		units, _ := ir.StringUnits(v)
		if lone(units) {
			return FormS1, "a String with a lone surrogate (R14: U+FFFD in D)", 16 + 3*len(units)
		}
		return FormS1, "", 16 + 3*len(units)
	case strings.HasPrefix(v, "e:"):
		return FormS2, "the enum constant " + v[2:], 8
	case strings.HasPrefix(v, "r:"):
		return FormS2, "an alias of " + v[2:] + " (V16)", 0
	case strings.HasPrefix(v, "f:") || strings.HasPrefix(v, "d:"):
		if !canonicalFloat(v) {
			return FormS3, "a NaN with a payload (G8: D CTFE quiets signalling NaNs)", 0
		}
		return FormS1, "", 0
	case RefID(v) == 0:
		return FormS1, "", 0
	}
	// an object graph: arrays two references share can't be D static data (G8), floats must be canonical
	bytes = 8
	seen := map[int]bool{}
	var walk func(string) string
	walk = func(x string) string {
		if strings.HasPrefix(x, "f:") || strings.HasPrefix(x, "d:") {
			if !canonicalFloat(x) {
				return "a NaN with a payload (G8: D CTFE quiets signalling NaNs)"
			}
		}
		if strings.HasPrefix(x, "s:") {
			units, _ := ir.StringUnits(x)
			bytes += 16 + 3*len(units)
			return ""
		}
		id := RefID(x)
		if id == 0 || seen[id] {
			return ""
		}
		seen[id] = true
		o := cs.Object(id)
		if o == nil {
			return "a dangling object id"
		}
		if o.Array != "" {
			if o.Refs > 1 {
				return "an array two references share (G8: D duplicates array literals in static data)"
			}
			bytes += 16 + len(o.Values)*elemSize(o.Array[1:])
			for _, e := range o.Values {
				if why := walk(e); why != "" {
					return why
				}
			}
			return ""
		}
		bytes += 16 + 8*len(o.Fields)
		for _, f := range o.Fields {
			if why := walk(f[1]); why != "" {
				return why
			}
		}
		return ""
	}
	if why := walk(v); why != "" {
		return FormS3, why, bytes
	}
	root := cs.Object(RefID(v))
	if root != nil && root.Array != "" && fd != nil && len(root.Array) == 2 && hasMod(fd, "final") &&
		r.Classifier.Uses.ReadOnlyOutsideInit(fd.Sym, true) {
		return FormS1, "a primitive array only read by element and length (static immutable)", bytes
	}
	return FormS2, "", bytes
}

func elemSize(desc string) int {
	switch desc {
	case "Z", "B":
		return 1
	case "S", "C":
		return 2
	case "I", "F":
		return 4
	}
	return 8
}

// canonicalFloat reports whether a float or double value is not a NaN, or is Java's canonical NaN.
func canonicalFloat(v string) bool {
	n, err := strconv.ParseInt(v[2:], 10, 64)
	if err != nil {
		return false
	}
	if v[0] == 'f' {
		f := math.Float32frombits(uint32(int32(n)))
		return f == f || uint32(int32(n)) == 0x7fc00000
	}
	d := math.Float64frombits(uint64(n))
	return d == d || uint64(n) == 0x7ff8000000000000
}

// lone reports whether UTF-16 units hold an unpaired surrogate.
func lone(u []uint16) bool {
	for i := 0; i < len(u); i++ {
		switch {
		case u[i] >= 0xd800 && u[i] < 0xdc00:
			if i+1 >= len(u) || u[i+1] < 0xdc00 || u[i+1] >= 0xe000 {
				return true
			}
			i++
		case u[i] >= 0xdc00 && u[i] < 0xe000:
			return true
		}
	}
	return false
}
