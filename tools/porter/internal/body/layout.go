// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

import (
	"strings"
	"unicode/utf8"
)

// Generated D must be the pinned dfmt's fixed point and stay within D-Scanner's 120 columns (dscanner.ini
// max_line_length, .editorconfig dfmt_soft_max_line_length 100). dfmt wraps at commas and binary operators, but it
// cannot break a lone long string literal, a call nested in one argument (`typeid(collectException(f(x)))`), and
// sometimes leaves a two-operand `"a" ~ "b"` over the limit. The generators therefore write long statements in a
// form dfmt can wrap: a long call is bound to a local first, and a long string literal is split into pieces joined
// with `~` (the same string: D concatenates literals at compile time).

// LineLimit is D-Scanner's maximum line length.
const LineLimit = 120

// splitWidth is the longest piece of a split string literal, quotes included.
const splitWidth = 60

// fitsLine reports whether a statement written on one line at indent stays within the limit.
func fitsLine(indent, statement string) bool {
	return utf8.RuneCountInString(indent+statement) <= LineLimit
}

// fitted is the statement, with its long string literals split when it does not fit on one line.
func fitted(indent, statement string) string {
	if fitsLine(indent, statement) {
		return statement
	}
	return SplitLongStrings(statement, splitWidth)
}

// LongLines are the 1-based numbers of text's lines over the limit, comment lines aside (D-Scanner's check skips
// comments).
func LongLines(text string) []int {
	var out []int
	for i, line := range strings.Split(text, "\n") {
		if utf8.RuneCountInString(line) > LineLimit && !strings.HasPrefix(strings.TrimSpace(line), "//") {
			out = append(out, i+1)
		}
	}
	return out
}

// SplitLongStrings rewrites every double-quoted D string literal of code longer than width (quotes included) as
// pieces of at most width joined with ` ~ `, never inside an escape sequence and preferably after a space. A literal
// followed by `.`, `[` or `(` (a member, an index or a call on it) is parenthesized. Character literals, comments
// and literals with a suffix (`"x"w`) are left alone.
func SplitLongStrings(code string, width int) string {
	var out strings.Builder
	i := 0
	for i < len(code) {
		c := code[i]
		switch {
		case c == '/' && i+1 < len(code) && code[i+1] == '/':
			end := strings.IndexByte(code[i:], '\n')
			if end < 0 {
				end = len(code) - i
			}
			out.WriteString(code[i : i+end])
			i += end
		case c == '\'':
			end := literalEnd(code, i, '\'')
			out.WriteString(code[i:end])
			i = end
		case c == '"':
			end := literalEnd(code, i, '"')
			lit := code[i:end]
			suffixed := end < len(code) && strings.IndexByte("cwd", code[end]) >= 0
			if suffixed || utf8.RuneCountInString(lit) <= width {
				out.WriteString(lit)
				i = end
				continue
			}
			pieces := strings.Join(splitLiteral(lit, width), " ~ ")
			rest := strings.TrimLeft(code[end:], " ")
			if rest != "" && strings.IndexByte(".[(", rest[0]) >= 0 {
				pieces = "(" + pieces + ")"
			}
			out.WriteString(pieces)
			i = end
		default:
			out.WriteByte(c)
			i++
		}
	}
	return out.String()
}

// literalEnd is the index just past the quoted literal opening at start.
func literalEnd(code string, start int, quote byte) int {
	for j := start + 1; j < len(code); j++ {
		switch code[j] {
		case '\\':
			j++
		case quote:
			return j + 1
		}
	}
	return len(code)
}

// splitLiteral cuts a quoted literal into quoted pieces of at most width runes, each cut after a whole escape
// sequence, and after the last space of the piece when there is one in its second half.
func splitLiteral(lit string, width int) []string {
	body := lit[1 : len(lit)-1]
	// tokens: one character or one whole escape sequence
	var tokens []string
	for j := 0; j < len(body); {
		n := 1
		if body[j] == '\\' && j+1 < len(body) {
			switch body[j+1] {
			case 'x':
				n = 4
			case 'u':
				n = 6
			case 'U':
				n = 10
			default:
				n = 2
			}
		} else {
			_, n = utf8.DecodeRuneInString(body[j:])
		}
		if j+n > len(body) {
			n = len(body) - j
		}
		tokens = append(tokens, body[j:j+n])
		j += n
	}
	var pieces []string
	room := width - 2
	for len(tokens) > 0 {
		cut, size := 0, 0
		for cut < len(tokens) && size+utf8.RuneCountInString(tokens[cut]) <= room {
			size += utf8.RuneCountInString(tokens[cut])
			cut++
		}
		if cut == 0 {
			cut = 1
		}
		if cut < len(tokens) {
			for k := cut - 1; k > cut/2; k-- {
				if tokens[k] == " " {
					cut = k + 1
					break
				}
			}
		}
		pieces = append(pieces, `"`+strings.Join(tokens[:cut], "")+`"`)
		tokens = tokens[cut:]
	}
	if len(pieces) == 0 {
		return []string{lit}
	}
	return pieces
}
