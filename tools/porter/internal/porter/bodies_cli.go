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
	if b.Unlock != nil {
		unlock := b.UnlockRanking(40)
		report.Set("unlock", unlock)
		if jsonPath != "" {
			path := strings.TrimSuffix(jsonPath, filepath.Ext(jsonPath)) + ".unlock.json"
			full := b.UnlockRanking(0)
			if err := os.WriteFile(path, []byte(py.Dumps(full, 1, true, false)+"\n"), 0o644); err != nil {
				panic(err)
			}
		}
	}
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

// UnlockRanking orders the missing callees (and, under "types", whole types: finishing one provides every missing
// element it declares) by how many refused bodies providing them would translate,
// transitively (a body whose needs are met becomes a provided element too). The list is greedy: each entry is the
// callee that adds the most bodies given every entry before it ("adds"), with its count alone ("alone") and how
// many bodies the list has unlocked so far ("total"). limit 0 lists every callee that unlocks anything.
func (b *BodyTranslator) UnlockRanking(limit int) *py.Dict {
	b.outcomeMu.Lock()
	needs := map[string][]string{}
	blocked, other := 0, 0
	for el, need := range b.Unlock {
		if b.Outcome[el] == "" {
			continue // translated after all
		}
		if need == nil {
			other++
			continue
		}
		blocked++
		needs[el] = need
	}
	b.outcomeMu.Unlock()
	closure := func(provided map[string]bool) int {
		have := map[string]bool{}
		for k := range provided {
			have[k] = true
		}
		count := 0
		for changed := true; changed; {
			changed = false
			for el, need := range needs {
				if have[el] {
					continue
				}
				ok := true
				for _, n := range need {
					if !have[n] {
						ok = false
						break
					}
				}
				if ok {
					have[el] = true
					count++
					changed = true
				}
			}
		}
		return count
	}
	candidates := map[string]bool{}
	for _, need := range needs {
		for _, n := range need {
			candidates[n] = true
		}
	}
	alone := map[string]int{}
	names := make([]string, 0, len(candidates))
	for c := range candidates {
		alone[c] = closure(map[string]bool{c: true})
		if alone[c] > 0 {
			names = append(names, c)
		}
	}
	sort.Slice(names, func(i, j int) bool {
		if alone[names[i]] != alone[names[j]] {
			return alone[names[i]] > alone[names[j]]
		}
		return names[i] < names[j]
	})
	provided := map[string]bool{}
	total := 0
	var list []any
	for limit == 0 || len(list) < limit {
		best, bestGain := "", 0
		for _, c := range names {
			if provided[c] {
				continue
			}
			provided[c] = true
			gain := closure(provided) - total
			delete(provided, c)
			if gain > bestGain || (gain == bestGain && gain > 0 && alone[c] > alone[best]) {
				best, bestGain = c, gain
			}
		}
		if best == "" {
			break
		}
		provided[best] = true
		total += bestGain
		_, isBody := needs[best]
		list = append(list, py.NewDict().Set("element", best).Set("adds", bestGain).Set("alone", alone[best]).
			Set("total", total).Set("translatable", isBody))
	}
	// per type: finishing a whole type provides every missing element it declares
	byType := map[string]map[string]bool{}
	for c := range candidates {
		typeID, _, _ := strings.Cut(c, "#")
		if byType[typeID] == nil {
			byType[typeID] = map[string]bool{}
		}
		byType[typeID][c] = true
	}
	typeAlone := map[string]int{}
	var typeNames []string
	for typeID, members := range byType {
		if n := closure(members); n > 0 {
			typeAlone[typeID] = n
			typeNames = append(typeNames, typeID)
		}
	}
	sort.Strings(typeNames)
	typeProvided := map[string]bool{}
	typeTotal := 0
	var typeList []any
	done := map[string]bool{}
	for limit == 0 || len(typeList) < limit {
		best, bestGain := "", 0
		for _, typeID := range typeNames {
			if done[typeID] {
				continue
			}
			trial := map[string]bool{}
			for k := range typeProvided {
				trial[k] = true
			}
			for k := range byType[typeID] {
				trial[k] = true
			}
			gain := closure(trial) - typeTotal
			if gain > bestGain || (gain == bestGain && gain > 0 && typeAlone[typeID] > typeAlone[best]) {
				best, bestGain = typeID, gain
			}
		}
		if best == "" {
			break
		}
		done[best] = true
		for k := range byType[best] {
			typeProvided[k] = true
		}
		typeTotal += bestGain
		members := make([]string, 0, len(byType[best]))
		for k := range byType[best] {
			members = append(members, k)
		}
		sort.Strings(members)
		memberAny := make([]any, len(members))
		for i, m := range members {
			memberAny[i] = m
		}
		typeList = append(typeList, py.NewDict().Set("type", best).Set("adds", bestGain).
			Set("alone", typeAlone[best]).Set("total", typeTotal).Set("members", memberAny))
	}
	forms := py.NewCounter()
	b.outcomeMu.Lock()
	for el, why := range b.UnlockOther {
		if b.Outcome[el] != "" {
			form, _, _ := strings.Cut(why, ":")
			forms.Add(form, 1)
		}
	}
	b.outcomeMu.Unlock()
	return py.NewDict().Set("refusedBodies", blocked+other).Set("blockedOnlyByCallees", blocked).
		Set("blockedByOtherForms", other).Set("otherForms", forms.MostCommon(25)).Set("ranking", list).
		Set("types", typeList)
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
	hand := py.NewDict()
	b.mu.Lock()
	handKeys := make([]string, 0, len(b.HandReport))
	for k := range b.HandReport {
		handKeys = append(handKeys, k)
	}
	sort.Strings(handKeys)
	for _, k := range handKeys {
		hand.Set(k, b.HandReport[k])
	}
	b.mu.Unlock()
	unchecked := py.NewDict()
	b.mu.Lock()
	uncheckedKeys := make([]string, 0, len(b.NoOracle))
	for k := range b.NoOracle {
		uncheckedKeys = append(uncheckedKeys, k)
	}
	sort.Strings(uncheckedKeys)
	for _, k := range uncheckedKeys {
		unchecked.Set(k, "no oracle: "+b.NoOracle[k])
	}
	b.mu.Unlock()
	return py.NewDict().Set("bodies", count).Set("oracleVerified", passed).Set("noOracle", unchecked).
		Set("refusedForms", forms.MostCommon(30)).Set("handWritten", hand).Set("rules", rules.MostCommon(40)).
		Set("compileRefused", refused)
}
