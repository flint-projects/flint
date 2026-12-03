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
	}
	return unmaskBodies(out, kept)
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
