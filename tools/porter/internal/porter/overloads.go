// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"regexp"
	"sort"
	"strings"
)

// Overload hiding (P4, from the executors workstream). D hides a base's overloads of a name once a class or
// interface declares a member of that name; Java doesn't: BlockingQueue's remove(Object) hid Queue's remove(), and
// AbstractExecutorService's submit(Runnable) the generic submit forms. When a generated type declares a method
// whose name a direct base (with its own bases) also declares with a signature the type doesn't declare, the type
// brings the base's overloads back with `alias name = Base.name;`. The names of D's own Object and Throwable members
// (toString, opEquals, toHash, opCmp) are left alone: those forms are not Java API. Java's equals and hashCode are
// no D Object member, so a hand base's equals(Object) is brought back beside a generated equals(Timestamp) (B34
// translated Timestamp's; D refused the class while Date.equals was hidden).

// baseChainSignatures are the member signatures a described base declares, with every base its description lists.
func baseChainSignatures(described map[string]string, symbol string) map[string][]DSig {
	out := map[string][]DSig{}
	seen := map[string]bool{}
	queue := []string{symbol}
	for len(queue) > 0 {
		s := queue[0]
		queue = queue[1:]
		text, ok := described[s]
		if seen[s] || !ok {
			continue
		}
		seen[s] = true
		for name, sigs := range describedSignatures(text) {
			out[name] = append(out[name], sigs...)
		}
		for _, line := range strings.Split(text, "\n") {
			if f := strings.Fields(line); len(f) == 3 && f[1] == "base" && !strings.HasPrefix(f[2], "object.") {
				queue = append(queue, f[2])
			}
		}
	}
	return out
}

var objectNames = map[string]bool{"toString": true, "opEquals": true, "toHash": true, "opCmp": true}

// declaredParams are the canonical parameter types of a generated member's D declaration named name, or nil when
// its text declares no such function.
func declaredParams(text, name string) ([]string, bool) {
	tokens := Scan(text)
	for i := 0; i+1 < len(tokens); i++ {
		if tokens[i].Text != name || tokens[i+1].Text != "(" {
			continue
		}
		closing, err := Matching(tokens, i+1)
		if err != nil {
			return nil, false
		}
		inner := text[tokens[i+1].Off+1 : tokens[closing].Off]
		var out []string
		for _, p := range DParameters(inner) {
			t, _ := splitParameter(p)
			out = append(out, canonicalType(t))
		}
		return out, true
	}
	return nil, false
}

// overloadAliases are the `alias name = Base.name;` lines a generated type needs: for each method name it declares
// (declared: D name -> each overload's canonical parameter types), each direct base (spelled as the base list
// spells it, by its described symbol) that declares the name with a parameter list the type doesn't.
func overloadAliases(declared map[string][][]string, bases []string, symbols []string,
	byBase map[string]map[string][]DSig) []string {
	names := make([]string, 0, len(declared))
	for n := range declared {
		if !objectNames[n] {
			names = append(names, n)
		}
	}
	sort.Strings(names)
	var out []string
	for _, name := range names {
		ours := map[string]bool{}
		for _, params := range declared[name] {
			ours[strings.Join(params, ",")] = true
		}
		for i, symbol := range symbols {
			if symbol == "" || i >= len(bases) {
				continue
			}
			for _, sig := range byBase[symbol][name] {
				var params []string
				for _, p := range sig.Params {
					t, _ := splitParameter(p)
					params = append(params, canonicalType(t))
				}
				if !ours[strings.Join(params, ",")] {
					out = append(out, "alias "+name+" = "+bases[i]+"."+name+";")
					break
				}
			}
		}
	}
	return out
}

// objectForParams is a D type with the given template parameters spelled Object, as a base instantiated over
// Object describes them.
func objectForParams(t string, params []string) string {
	for _, p := range params {
		t = regexp.MustCompile(`\b`+regexp.QuoteMeta(p)+`\b`).ReplaceAllString(t, "Object")
	}
	return t
}
