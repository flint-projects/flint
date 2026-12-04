// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package buildinit

import (
	"fmt"
	"os"
	"sort"
	"strings"

	"flint/tools/porter/internal/ir"
)

// ReaderForm is one pending reader body re-measured: the field it waits on and that field's form.
type ReaderForm struct {
	Reader string `json:"reader"`
	Field  string `json:"field"`
	Form   string `json:"form"`
	Reason string `json:"reason,omitempty"`
}

// Readers re-measures pending static-final readers (transitive-emit's 126): each line of path is a reader's element
// ID and the name of the field it waits on, tab-separated. The field is the static (or instance) field of that name
// the reader's body names; its form comes from the plan.
func (r *Result) Readers(path string) ([]ReaderForm, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	byElement := map[string]*ir.Node{}
	for _, s := range r.Index.Sorted() {
		for _, m := range r.Index.Types[s].Node.Members {
			if m.K == "Method" && m.Element != "" {
				byElement[m.Element] = m
			}
		}
	}
	var out []ReaderForm
	for _, line := range strings.Split(strings.TrimSpace(string(data)), "\n") {
		element, name, ok := strings.Cut(line, "\t")
		if !ok {
			return nil, fmt.Errorf("%s: %q: want <element>\\t<field>", path, line)
		}
		rf := ReaderForm{Reader: element}
		m := byElement[element]
		if m == nil {
			rf.Form, rf.Reason = "?", "the reader isn't in the corpus"
			out = append(out, rf)
			continue
		}
		field, static := r.namedField(m, name)
		rf.Field = field
		switch {
		case field == "":
			rf.Form, rf.Reason = "?", "the body names no field "+name
		case !static:
			rf.Form, rf.Reason = "O4", "an instance field (templated storage, jdk-port rule 3): not static initialization"
		default:
			rf.Form, rf.Reason = r.fieldForm(field)
		}
		out = append(out, rf)
	}
	return out, nil
}

// namedField is the field of that name a body reads, static fields first.
func (r *Result) namedField(m *ir.Node, name string) (string, bool) {
	var static, instance string
	ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
		if n.K == "Type" {
			return false
		}
		if n.K == "GetStatic" || n.K == "GetField" {
			if _, nm, _ := SplitField(n.Sym); nm == name {
				if n.K == "GetStatic" && static == "" {
					static = n.Sym
				}
				if n.K == "GetField" && instance == "" {
					instance = n.Sym
				}
			}
		}
		return true
	})
	if static != "" {
		return static, true
	}
	return instance, false
}

// fieldForm is a static field's form and reason from the plan; a class without a static initializer leaves its
// statics at their defaults (S1).
func (r *Result) fieldForm(sym string) (string, string) {
	owner, _, _ := SplitField(sym)
	cp := r.Plan.Class(owner)
	if cp == nil {
		f := r.Index.Fields[sym]
		switch {
		case f == nil:
			return "?", "a field outside the corpus"
		case f.C != "":
			return FormS0, ""
		case !r.Classifier.final(f):
			return FormMutable, "written after initialization (S10): shared static storage, not data"
		}
		return FormS1, "its class has no static initializer: the default value"
	}
	f := cp.Field(sym)
	if f == nil {
		return "?", "not in the plan"
	}
	reason := f.Reason
	if f.Form == FormS4 && len(cp.Reasons) > 0 {
		reason = cp.Reasons[0]
	}
	return f.Form, reason
}

// ReadersReport is the readers' re-measurement as text: per-form counts of bodies, then each distinct field with its
// bodies, form and reason.
func ReadersReport(r *Result, path string) (string, error) {
	list, err := r.Readers(path)
	if err != nil {
		return "", err
	}
	counts := map[string]int{}
	type key struct{ field, form, reason string }
	byField := map[key][]string{}
	for _, rf := range list {
		counts[rf.Form]++
		k := key{rf.Field, rf.Form, rf.Reason}
		byField[k] = append(byField[k], rf.Reader)
	}
	var b strings.Builder
	fmt.Fprintf(&b, "readers: %d bodies\n", len(list))
	var forms []string
	for f := range counts {
		forms = append(forms, f)
	}
	sort.Strings(forms)
	for _, f := range forms {
		fmt.Fprintf(&b, "  %-8s %4d\n", f, counts[f])
	}
	var keys []key
	for k := range byField {
		keys = append(keys, k)
	}
	sort.Slice(keys, func(i, j int) bool {
		if keys[i].form != keys[j].form {
			return keys[i].form < keys[j].form
		}
		return keys[i].field < keys[j].field
	})
	for _, k := range keys {
		fmt.Fprintf(&b, "%4d  %-7s %s: %s\n", len(byField[k]), k.form, k.field, k.reason)
	}
	return b.String(), nil
}
