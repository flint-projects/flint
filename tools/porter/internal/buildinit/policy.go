// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package buildinit

import (
	"encoding/json"

	"flint/tools/porter/internal/ir"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
)

// PolicySchema is api/compiler/init-policy.json's schema id.
const PolicySchema = "flint.compiler.init-policy/1"

type namedList struct {
	Rule    string   `json:"rule"`
	Reason  string   `json:"reason"`
	Types   []string `json:"types,omitempty"`
	Methods []string `json:"methods,omitempty"`
}

// Policy is api/compiler/init-policy.json.
type Policy struct {
	Schema      string    `json:"schema"`
	Description string    `json:"description"`
	Forbidden   namedList `json:"forbidden"`
	Stateful    namedList `json:"stateful"`
	Unsafe      namedList `json:"unsafe"`
	Pure        namedList `json:"pure"`
	Values      namedList `json:"values"`
	Access      namedList `json:"access"`
	Handles     namedList `json:"handles"`
	Budgets     struct {
		SnapshotBytes  int    `json:"snapshotBytes"`
		SimulatorSteps int    `json:"simulatorSteps"`
		OrderMembers   int    `json:"orderMembers"`
		Reason         string `json:"reason"`
	} `json:"budgets"`
	blockHandles map[string]bool // statics static blocks assign a handle (NoteBlockHandles)
	Perturbation struct {
		Reason     string            `json:"reason"`
		Env        map[string]string `json:"env"`
		Properties map[string]string `json:"properties"`
		VM         []string          `json:"vm"`
	} `json:"perturbation"`
}

// ReadPolicy reads the policy at path.
func ReadPolicy(path string) (*Policy, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return nil, err
	}
	var p Policy
	if err := json.Unmarshal(data, &p); err != nil {
		return nil, fmt.Errorf("%s: %w", path, err)
	}
	if p.Schema != PolicySchema {
		return nil, fmt.Errorf("%s: schema %q, want %q", path, p.Schema, PolicySchema)
	}
	return &p, nil
}

// DefaultPolicy reads <root>/api/compiler/init-policy.json.
func DefaultPolicy(root string) (*Policy, error) {
	return ReadPolicy(filepath.Join(root, "api", "compiler", "init-policy.json"))
}

func prefixed(list []string, sym string) string {
	for _, p := range list {
		if strings.HasPrefix(sym, p) {
			return p
		}
	}
	return ""
}

// UnsafeCall is the policy entry that makes a call unsafe ("" when none).
func (p *Policy) UnsafeCall(sym string) string { return prefixed(p.Unsafe.Methods, sym) }

// PureCall reports whether a call outside the corpus is declared pure.
func (p *Policy) PureCall(sym string) bool { return prefixed(p.Pure.Methods, sym) != "" }

// ValueCall reports whether a call is a member of a language type the compiled tree holds as a value (String, R14):
// its only effect is its result, and it initializes no class (CL83).
func (p *Policy) ValueCall(sym string) bool { return prefixed(p.Values.Methods, sym) != "" }

// Forbidden is the forbidden policy type a class is or extends ("" when none). x supplies the corpus hierarchy; a
// class outside it is matched by name only.
func (p *Policy) ForbiddenType(x *Index, sym string) string {
	return p.inHierarchy(x, sym, p.Forbidden.Types)
}

// AccessCall reports whether a call is a B47 accessor (a field read or write of the object it names).
func (p *Policy) AccessCall(sym string) bool { return prefixed(p.Access.Methods, sym) != "" }

// HandleCall reports whether a call makes a handle R29 removes.
func (p *Policy) HandleCall(sym string) bool { return prefixed(p.Handles.Methods, sym) != "" }

// HandleField reports whether a static is a handle R29 removes: a handle type, or initialized by a call that makes
// one (an Unsafe field offset), in its declaration or in a static block (Exchanger's try block).
func (p *Policy) HandleField(f *ir.Node) bool {
	if p.Handle(f.Type) {
		return true
	}
	if f.Init != nil && f.Init.K == "Call" && p.HandleCall(f.Init.Sym) {
		return true
	}
	return p.blockHandles != nil && p.blockHandles[f.Sym]
}

// NoteBlockHandles records the statics static blocks assign from a call that makes a handle.
func (p *Policy) NoteBlockHandles(x *Index) {
	p.blockHandles = map[string]bool{}
	for _, s := range x.Sorted() {
		for _, m := range x.Types[s].Node.Members {
			if m.K != "Init" || !m.Static {
				continue
			}
			ir.Walk(m.Body, "", func(_ string, n *ir.Node) bool {
				if n.K == "Type" || n.K == "Lambda" {
					return false
				}
				if n.K == "Assign" && n.Lhs != nil && n.Lhs.K == "GetStatic" && n.Rhs != nil && n.Rhs.K == "Call" &&
					p.HandleCall(n.Rhs.Sym) {
					p.blockHandles[n.Lhs.Sym] = true
				}
				return true
			})
		}
	}
}

// StatefulType is the stateful policy type a class is or extends ("" when none): never snapshotted.
func (p *Policy) StatefulType(x *Index, sym string) string {
	return p.inHierarchy(x, sym, p.Stateful.Types)
}

// Handle reports whether a field type is an R29 handle type.
func (p *Policy) Handle(sig string) bool {
	t := TypeOfSig(sig)
	for _, h := range p.Handles.Types {
		if t == "T:"+h {
			return true
		}
	}
	return false
}

func (p *Policy) inHierarchy(x *Index, sym string, list []string) string {
	set := map[string]bool{}
	for _, t := range list {
		set["T:"+t] = true
	}
	seen := map[string]bool{}
	var walk func(string) string
	walk = func(s string) string {
		if s == "" || seen[s] {
			return ""
		}
		seen[s] = true
		if set[s] {
			return strings.TrimPrefix(s, "T:")
		}
		t := x.Types[s]
		if t == nil {
			return ""
		}
		if f := walk(t.Super); f != "" {
			return f
		}
		for _, i := range t.Ifaces {
			if f := walk(i); f != "" {
				return f
			}
		}
		return ""
	}
	return walk(sym)
}

// sortedKeys are a set's members in order.
func sortedKeys(m map[string]bool) []string {
	out := make([]string, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}
