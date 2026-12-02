// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"strings"

	"flint/tools/porter/internal/py"
)

// Generated D stays within the repository's 120-column limit the way dfmt lays it out (.editorconfig:
// dfmt_soft_max_line_length 100, max_line_length 120): a code line over 120 columns breaks after the last `, ` that
// keeps it within 100 columns, and the rest continues 8 columns deeper. A region the porter writes must not need a
// formatter pass, or the pass edits it outside its body regions and gate (d) fails (flint.http.client, 317848a1b8).

const (
	hardLineLimit = 120
	softLineLimit = 100
)

// WrapLongLines wraps every code line of text longer than 120 columns.
func WrapLongLines(text string) string {
	if !strings.Contains(text, "\n") && py.Len(text) <= hardLineLimit {
		return text
	}
	lines := strings.Split(text, "\n")
	var out []string
	for _, line := range lines {
		out = append(out, wrapLine(line)...)
	}
	return strings.Join(out, "\n")
}

func wrapLine(line string) []string {
	trimmed := py.Strip(line)
	if py.Len(line) <= hardLineLimit || strings.HasPrefix(trimmed, "//") {
		return []string{line}
	}
	indent := line[:len(line)-len(py.LStrip(line))]
	continuation := indent + strings.Repeat(" ", 8)
	var out []string
	rest := line
	prefix := ""
	for py.Len(prefix+rest) > softLineLimit {
		full := prefix + rest
		cut := -1
		for i := strings.Index(full, ", "); i >= 0; {
			if py.Len(full[:i+1]) > softLineLimit {
				break
			}
			cut = i
			next := strings.Index(full[i+2:], ", ")
			if next < 0 {
				break
			}
			i += 2 + next
		}
		if cut < 0 || cut < len(prefix) {
			break
		}
		out = append(out, full[:cut+1])
		rest = full[cut+2:]
		prefix = continuation
	}
	return append(out, prefix+rest)
}
