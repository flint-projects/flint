// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"fmt"
	"os"
	"path/filepath"
	"strconv"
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

// LayOut is a declaration's text as the pinned dfmt lays it out when one of its code lines is over 120 columns, so
// a long signature wraps exactly as the quality check's formatter would (wrap.go's comma rule differs from dfmt's
// penalties: RSAPrivateCrtKeySpec's constructors). Without the pinned dfmt (a checkout without .tools), or when dfmt
// fails, the lines wrap by the comma rule. The text a lane wrote between `// port:body` and `// port:end-body` is
// never laid out: it is kept verbatim, and its own long lines don't count (a trailing comment's comma once split
// "as JCAUtil.getDefSecureRandom() gives" off onto a code line).
func LayOut(root, text string) string {
	masked, kept := maskBodies(text)
	if !hasLongCodeLine(masked) {
		return text
	}
	out := ""
	if _, err := os.Stat(filepath.Join(root, ".tools", "bin", "dfmt")); err == nil {
		if formatted, err := formatTop(root, masked); err == nil {
			out = formatted
		}
	}
	if out == "" {
		out = WrapLongLines(masked)
	} else if hasLongCodeLine(out) {
		// fenced, then through dfmt once more: its output inside the fence is the fixed point quality compares
		out = fenceLongLines(out)
		if again, err := formatTop(root, out); err == nil && !hasLongCodeLine(again) {
			out = again
		}
	}
	return unmaskBodies(out, kept)
}

// fenceLongLines handles the declarations dfmt itself leaves over 120 columns (RSAPrivateCrtKeySpec's nine-parameter
// constructor comes out at 121): each such declaration is wrapped by the comma rule and fenced with dfmt's own
// `// dfmt off` / `// dfmt on`, so the formatter keeps it and D-Scanner's limit holds.
func fenceLongLines(text string) string {
	lines := strings.Split(text, "\n")
	indentOf := func(l string) int { return len(l) - len(strings.TrimLeft(l, " ")) }
	var out []string
	start := make([]int, len(lines)) // where each line begins in out
	fenced := -1                     // the last line a fence took
	for i := 0; i < len(lines); i++ {
		start[i] = len(out)
		long := py.Len(lines[i]) > hardLineLimit && !strings.HasPrefix(py.Strip(lines[i]), "//")
		if !long {
			out = append(out, lines[i])
			continue
		}
		// the declaration's first line, then its continuation lines (deeper than the first)
		head := i
		for head > fenced+1 && strings.TrimSpace(lines[head-1]) != "" && indentOf(lines[head]) > indentOf(lines[head-1]) &&
			!strings.HasSuffix(strings.TrimSpace(lines[head-1]), "{") &&
			!strings.HasSuffix(strings.TrimSpace(lines[head-1]), ";") {
			head--
		}
		out = out[:start[head]]
		end := i + 1
		for end < len(lines) && strings.TrimSpace(lines[end]) != "" && indentOf(lines[end]) > indentOf(lines[head]) {
			end++
		}
		joined := lines[head]
		for _, l := range lines[head+1 : end] {
			joined += " " + strings.TrimSpace(l)
		}
		indent := lines[head][:indentOf(lines[head])]
		out = append(out, indent+"// dfmt off")
		out = append(out, wrapLine(joined)...)
		// the fence closes after the member's body: `// dfmt on` right after a declaration line drifts one space
		// per dfmt pass
		if end < len(lines) && lines[end] == indent+"{" {
			close := end + 1
			for close < len(lines) && lines[close] != indent+"}" {
				close++
			}
			if close < len(lines) {
				out = append(out, lines[end:close+1]...)
				end = close + 1
			}
		}
		out = append(out, indent+"// dfmt on")
		fenced = end - 1
		i = end - 1
	}
	return strings.Join(out, "\n")
}

const keptMarker = "// port:kept "

// maskBodies replaces the lines of every body region with one `// port:kept <n>` comment, and returns the lines.
func maskBodies(text string) (string, [][]string) {
	lines := strings.Split(text, "\n")
	var out []string
	var kept [][]string
	for i := 0; i < len(lines); i++ {
		out = append(out, lines[i])
		trimmed := strings.TrimSpace(lines[i])
		if !strings.HasPrefix(trimmed, Body) {
			continue
		}
		end := i + 1
		for end < len(lines) && strings.TrimSpace(lines[end]) != BodyEnd {
			end++
		}
		if end >= len(lines) || end == i+1 {
			continue
		}
		indent := lines[i][:len(lines[i])-len(strings.TrimLeft(lines[i], " "))]
		out = append(out, fmt.Sprintf("%s%s%d", indent, keptMarker, len(kept)))
		kept = append(kept, lines[i+1:end])
		i = end - 1
	}
	return strings.Join(out, "\n"), kept
}

// unmaskBodies puts the kept body lines back in place of their markers.
func unmaskBodies(text string, kept [][]string) string {
	if len(kept) == 0 {
		return text
	}
	var out []string
	for _, line := range strings.Split(text, "\n") {
		if rest, ok := strings.CutPrefix(strings.TrimSpace(line), keptMarker); ok {
			if n, err := strconv.Atoi(rest); err == nil && n < len(kept) {
				out = append(out, kept[n]...)
				continue
			}
		}
		out = append(out, line)
	}
	return strings.Join(out, "\n")
}

func hasLongCodeLine(text string) bool {
	for _, line := range strings.Split(text, "\n") {
		if py.Len(line) > hardLineLimit && !strings.HasPrefix(py.Strip(line), "//") {
			return true
		}
	}
	return false
}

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
