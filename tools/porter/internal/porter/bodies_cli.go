// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"fmt"
	"io"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"flint/tools/porter/internal/py"
)

// BodyYield is --body-yield: every deferred class of a project (openjdk by default) derived with the body
// translator, and what became of each body: translated (by rule) or refused (by form).
func (p *Porter) BodyYield(project, jsonPath string, stdout io.Writer) int {
	if project == "" {
		project = "openjdk"
	}
	p.U.Project = project
	p.U.Predict = true // name the batch's types by R1, as --yield --predict does
	jobs := DeferredTypes(p.U)
	types := make([]string, len(jobs))
	for i, j := range jobs {
		types[i] = j.Type
	}
	p.PrefetchSources(types)
	derived := make([]bool, len(jobs))
	parallel(len(jobs), func(i int) {
		job := jobs[i]
		item, err := p.Read(job.Project, job.Tag, job.Type, job.Kind)
		if err != nil {
			return
		}
		item.DefaultPlan = DefaultPlan(item)
		_, err = Derive(item, p.U, Facts{}, nil, true)
		derived[i] = err == nil
	})
	skeletons := 0
	for _, ok := range derived {
		if ok {
			skeletons++
		}
	}
	b := p.U.Bodies
	forms, rules := py.NewCounter(), py.NewCounter()
	translated := 0
	elements := make([]string, 0, len(b.Outcome))
	for el := range b.Outcome {
		elements = append(elements, el)
	}
	sort.Strings(elements)
	var lines []string
	for _, el := range elements {
		outcome := b.Outcome[el]
		if outcome == "" {
			translated++
			for _, r := range b.Forms[el] {
				rules.Add(r, 1)
			}
			lines = append(lines, el+"\ttranslated\t"+strings.Join(b.Forms[el], " ")+"\t"+b.Shape[el])
			continue
		}
		form, _, _ := strings.Cut(outcome, ":")
		forms.Add(form, 1)
		lines = append(lines, el+"\trefused\t"+outcome+"\t"+b.Shape[el])
	}
	report := py.NewDict().Set("types", len(jobs)).Set("skeletons", skeletons).Set("bodies", len(elements)).Set("translated", translated).
		Set("refused", forms.MostCommon(40)).Set("rules", rules.MostCommon(40))
	if jsonPath != "" {
		if err := os.MkdirAll(filepath.Dir(jsonPath), 0o755); err != nil {
			panic(err)
		}
		if err := os.WriteFile(jsonPath, []byte(strings.Join(lines, "\n")+"\n"), 0o644); err != nil {
			panic(err)
		}
	}
	fmt.Fprintln(stdout, py.Dumps(report, 1, false, false))
	return 0
}

// Report is the emit summary's translated-body entry: how many bodies the written modules carry, by rule, and the
// bodies the compile check refused.
func (b *BodyTranslator) Report(files Files) *py.Dict {
	rules := py.NewCounter()
	count := 0
	for _, text := range files {
		for _, line := range strings.Split(text, "\n") {
			trimmed := strings.TrimSpace(line)
			if !strings.HasPrefix(trimmed, Translated_) {
				continue
			}
			count++
			_, list, _ := strings.Cut(trimmed[len(Translated_):], ":")
			for _, r := range strings.Fields(list) {
				rules.Add(r, 1)
			}
		}
	}
	refused := py.NewDict()
	b.mu.Lock()
	keys := make([]string, 0, len(b.refused))
	for k := range b.refused {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	for _, k := range keys {
		refused.Set(k, b.refused[k])
	}
	passed := 0
	for range b.passed {
		passed++
	}
	b.mu.Unlock()
	forms := py.NewCounter()
	b.outcomeMu.Lock()
	for _, outcome := range b.Outcome {
		if outcome != "" {
			form, _, _ := strings.Cut(outcome, ":")
			forms.Add(form, 1)
		}
	}
	b.outcomeMu.Unlock()
	return py.NewDict().Set("bodies", count).Set("oracleVerified", passed).Set("refusedForms", forms.MostCommon(30)).Set("rules", rules.MostCommon(40)).Set("compileRefused", refused)
}
