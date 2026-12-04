// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package analysis

import (
	"fmt"
	"strings"

	"flint/tools/porter/internal/tables"
)

// The extension policy (G1, graalvm-design.md section 4.1): api/compiler/extension-policy.json lists, per element
// kind and mode, conditions in order with the policy the first one that holds gives. The conditions are this
// vocabulary: each is a Java guarantee or an enforced restriction read off the declaration, the plan or the
// hierarchy. A table naming a condition outside it fails the load.

type policyTable struct {
	internal                          []string
	types, entries, targets, fieldsWr []*tables.PolicyRow
}

// The conditions each element kind's rows may name.
func knownCondition(kind, when string) bool {
	switch kind {
	case "type":
		switch when {
		case "plan-extensible", "plan-not-extensible", "plan-final-class", "final", "external", "enum", "record",
			"sealed", "local", "inaccessible", "internal-package", "no-outside-constructor", "always":
			return true
		}
	case "methodEntry":
		switch when {
		case "private", "package-private", "inaccessible-override", "inaccessible-type", "always":
			return true
		}
	case "methodTargets":
		switch when {
		case "static", "constructor", "private", "final", "package-private", "closed-cone", "always":
			return true
		}
	case "fieldWrites":
		switch when {
		case "final", "private", "package-private", "inaccessible-type", "always":
			return true
		}
	}
	return false
}

func loadPolicy(mode string) (*policyTable, error) {
	ext := tables.Extension()
	m := &ext.Library
	if mode == "app" {
		m = &ext.App
	}
	for _, kind := range m.Kinds() {
		for _, r := range kind[1].([]*tables.PolicyRow) {
			if !knownCondition(kind[0].(string), r.When) {
				return nil, fmt.Errorf("analysis: extension-policy.json: %s.%s: no condition %q in the analysis",
					mode, kind[0], r.When)
			}
		}
	}
	return &policyTable{internal: ext.InternalPackages.Names, types: m.Type, entries: m.MethodEntry,
		targets: m.MethodTargets, fieldsWr: m.FieldWrites}, nil
}

// first is the first row whose condition holds.
func first(rows []*tables.PolicyRow, holds func(string) bool) (string, string) {
	for _, r := range rows {
		if r.When == "always" || holds(r.When) {
			return r.Policy, r.When
		}
	}
	return "open", "always" // unreachable: the table's lists end with always (tables.checkExtension)
}

func hasMod(mods []string, m string) bool {
	for _, x := range mods {
		if x == m {
			return true
		}
	}
	return false
}

func (u *Universe) applyPolicy(p *policyTable) error {
	for _, t := range u.Types {
		if t.is(tArray) {
			continue
		}
		t.Policy, t.When = first(p.types, func(when string) bool { return u.typeCondition(t, when) })
	}
	// cones: a type's cone is open when it, or a subtype in the universe, is open; arrays follow their element
	done := make([]int8, len(u.Types))
	var cone func(t *Type, depth int) bool
	cone = func(t *Type, depth int) bool {
		if done[t.ID] != 0 || depth > 64 {
			return t.ConeOpen
		}
		done[t.ID] = 1
		if t.is(tArray) {
			if t.Elem != none {
				t.ConeOpen = cone(u.Types[t.Elem], depth+1)
				t.ConeVia = u.Types[t.Elem].ConeVia
			}
			return t.ConeOpen
		}
		if t.Policy == "open" {
			t.ConeOpen, t.ConeVia = true, t.ID
		}
		for _, s := range t.Subs {
			st := u.Types[s]
			if cone(st, depth+1) && !t.ConeOpen {
				t.ConeOpen, t.ConeVia = true, st.ConeVia
			}
		}
		return t.ConeOpen
	}
	for _, t := range u.Types {
		cone(t, 0)
	}
	for _, m := range u.Methods {
		if m.Owner == none || m.kind == mExternal {
			continue
		}
		m.Entry, m.EntryWhen = first(p.entries, func(when string) bool { return u.entryCondition(m, when) })
		m.Targets, m.TargetsWhen = first(p.targets, func(when string) bool { return u.targetCondition(m, when) })
	}
	for _, f := range u.Fields {
		if f.external || f.Owner == none {
			continue
		}
		f.Writes, f.WritesWhen = first(p.fieldsWr, func(when string) bool { return u.fieldCondition(f, when) })
	}
	return nil
}

func (u *Universe) canonical(t *Type) string {
	return strings.ReplaceAll(strings.TrimPrefix(t.Sym, "T:"), "$", ".")
}

func (u *Universe) typeCondition(t *Type, when string) bool {
	switch when {
	case "plan-extensible", "plan-not-extensible":
		pl, ok := u.plans[u.canonical(t)]
		return ok && pl.Extensible != nil && *pl.Extensible == (when == "plan-extensible")
	case "plan-final-class":
		pl, ok := u.plans[u.canonical(t)]
		return ok && pl.Kind == "final class"
	case "final":
		return t.is(tFinal)
	case "external":
		return t.is(tExternal)
	case "enum":
		return t.is(tEnum)
	case "record":
		return t.is(tRecord)
	case "sealed":
		return t.is(tSealed)
	case "local":
		return t.is(tLocal)
	case "inaccessible":
		return t.access < accProtected
	case "internal-package":
		return u.internalPkg(t.Pkg)
	case "no-outside-constructor":
		if t.is(tInterface) {
			return false
		}
		for _, ms := range t.byName {
			for _, id := range ms {
				if m := u.Methods[id]; m.kind == mCtor && m.access >= accProtected {
					return false
				}
			}
		}
		return true
	}
	return false
}

func (u *Universe) entryCondition(m *Method, when string) bool {
	owner := u.Types[m.Owner]
	switch when {
	case "private":
		return m.private || m.access == accPrivate
	case "package-private":
		return m.access == accPackage
	case "inaccessible-override":
		if u.accessible(owner) || !u.overridable(m) {
			return false
		}
		if m.kind == mLambda {
			for _, i := range owner.Ifaces {
				if u.accessible(u.Types[i]) || u.Types[i].is(tExternal) {
					return true
				}
			}
			return false
		}
		for _, o := range m.overrides {
			ot := u.Types[u.Methods[o].Owner]
			if u.accessible(ot) || ot.is(tExternal) {
				return true
			}
		}
		// a supertype outside the corpus may declare it: its members are unknown
		return owner.unknownSupers && m.access >= accProtected
	case "inaccessible-type":
		return !u.accessible(owner)
	}
	return false
}

func (u *Universe) targetCondition(m *Method, when string) bool {
	switch when {
	case "static":
		return m.static
	case "constructor":
		return m.kind == mCtor || m.kind == mClinit || m.kind == mInstInit
	case "private":
		return m.private || m.access == accPrivate
	case "final":
		return m.final
	case "package-private":
		return m.access == accPackage
	case "closed-cone":
		return !u.Types[m.Owner].ConeOpen
	}
	return false
}

func (u *Universe) fieldCondition(f *Field, when string) bool {
	switch when {
	case "final":
		return f.final
	case "private":
		return f.access == accPrivate
	case "package-private":
		return f.access == accPackage
	case "inaccessible-type":
		return !u.accessible(u.Types[f.Owner])
	}
	return false
}
