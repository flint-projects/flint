// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"encoding/json"
	"sort"
	"strings"

	"flint/tools/porter/internal/ir"
	"flint/tools/porter/internal/tables"
)

// G9's pre-emit validation output for the whole-library compile (graalvm-design.md §8, §10): every analysis finding,
// named by its CL rule and the V-rule it implements (api/compiler/validation.json's analysisRules), with the element
// and the D module it concerns, so the surprises metric (tools/compile_library.py surprises) can classify every D
// error of the build as predicted or a surprise, and so the compile-library census counts findings with refusals.

// FindingsSchema is findings.json's schema.
const FindingsSchema = "flint.findings/1"

// Finding is one analysis finding.
type Finding struct {
	Rule    string `json:"rule"`             // the CL rule
	VRule   string `json:"vrule,omitempty"`  // the V-rule it implements
	Element string `json:"element"`          // the member's element (or the type's ID), as the rule noted it
	Type    string `json:"type,omitempty"`   // the type ID the element belongs to
	Module  string `json:"module,omitempty"` // the D module that type prints into
	Detail  string `json:"detail,omitempty"` // what the rule noted after the element
}

// FindingsFile is findings.json.
type FindingsFile struct {
	Schema   string         `json:"schema"`
	Prefix   string         `json:"prefix"`
	ByRule   map[string]int `json:"byRule"`
	ByVRule  map[string]int `json:"byVRule"`
	Findings []Finding      `json:"findings"`
}

// writeFindings writes every finding with its V-rule, type and module.
func (l *library) writeFindings(path string, units map[string]*ir.Unit) error {
	moduleOf := map[string]string{}
	for _, id := range l.order {
		lt := l.types[id]
		if lt.refused == "" && lt.lang == "" && lt.top() != nil {
			moduleOf[id] = lt.top().module
		}
	}
	out := FindingsFile{Schema: FindingsSchema, Prefix: l.opts.Prefix, ByRule: map[string]int{}, ByVRule: map[string]int{}}
	for _, f := range l.analysis.all {
		element, detail, _ := strings.Cut(f.Element, ": ")
		f.Element, f.Detail = element, detail
		f.VRule = tables.AnalysisVRule(f.Rule)
		typ := element
		if i := strings.IndexAny(typ, "#@"); i >= 0 {
			typ = typ[:i]
		}
		if at := strings.LastIndex(element, "@"); at >= 0 {
			typ = element[at+1:] // a synthesized member belongs to the class it is declared in
		}
		for typ != "" {
			if _, ok := l.types[typ]; ok {
				break
			}
			if i := strings.LastIndex(typ, "."); i >= 0 {
				typ = typ[:i]
			} else {
				typ = ""
			}
		}
		f.Type, f.Module = typ, moduleOf[typ]
		out.Findings = append(out.Findings, f)
		out.ByRule[f.Rule]++
		if f.VRule != "" {
			out.ByVRule[f.VRule]++
		}
	}
	sort.SliceStable(out.Findings, func(i, j int) bool {
		a, b := out.Findings[i], out.Findings[j]
		if a.Module != b.Module {
			return a.Module < b.Module
		}
		if a.Element != b.Element {
			return a.Element < b.Element
		}
		return a.Rule < b.Rule
	})
	data, err := json.MarshalIndent(out, "", " ")
	if err != nil {
		return err
	}
	_ = units
	return writeLibFile(path, string(data)+"\n")
}
