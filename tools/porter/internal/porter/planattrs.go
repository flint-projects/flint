// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"strings"

	"flint/tools/porter/internal/py"
)

// A port plan's "methods" entry for a constructor (`"<init>(long,double)": ["nothrow", "@nogc"]`) gives the
// constructor's function attributes, as one for a method does (porter-plan.md: per-member attributes a hand port
// chose that no rule can infer). For a constructor it replaces what the rules wrote, R8's `pure nothrow` included:
// a hand constructor that formats its cause (`IllegalArgumentException(Throwable)`) can't be `pure nothrow`.

// withCtorAttributes is a derived constructor's text with the attributes after its parameter list replaced.
func withCtorAttributes(text string, attrs []string) string {
	lines := strings.Split(text, "\n")
	for i, line := range lines {
		t := py.Strip(line)
		if strings.HasPrefix(t, "///") || !strings.Contains(t, "this(") {
			continue
		}
		tokens := Scan(line)
		open := -1
		for k, tok := range tokens {
			if tok.Text == "this" && k+1 < len(tokens) && tokens[k+1].Text == "(" {
				open = k + 1
				break
			}
		}
		if open < 0 {
			return text
		}
		closing, err := Matching(tokens, open)
		if err != nil {
			return text // the parameter list continues on the next line: leave it
		}
		head := line[:tokens[closing].Off+1]
		if len(attrs) > 0 {
			head += " " + strings.Join(attrs, " ")
		}
		lines[i] = head
		return strings.Join(lines, "\n")
	}
	return text
}

// codeIdentifiers is the set of identifiers in D text outside comments.
func codeIdentifiers(text string) map[string]bool {
	out := map[string]bool{}
	for _, t := range Scan(text) {
		out[t.Text] = true
	}
	return out
}
