// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

// Package py reproduces the Python string, regex and text-file semantics the reference porter
// (tools/port-spring/*.py) relies on, so the Go porter's output is byte-identical: Unicode whitespace as
// str.isspace() defines it, str.splitlines(), code-point lengths and slices, universal newlines, and the
// `\s`, `\w` and `\d` classes of Python's re module.
package py

import (
	"os"
	"regexp"
	"strings"
	"unicode"
	"unicode/utf8"
)

// IsSpace is Python's str.isspace() for one code point: Unicode White_Space plus the separators U+001C..U+001F.
func IsSpace(r rune) bool {
	switch r {
	case '\t', '\n', '\v', '\f', '\r', ' ', 0x1c, 0x1d, 0x1e, 0x1f, 0x85:
		return true
	}
	if r < 0x80 {
		return false
	}
	return unicode.In(r, unicode.Zs, unicode.Zl, unicode.Zp)
}

// IsWord is a character of Python's `\w` for str patterns: a letter, a number or `_`.
func IsWord(r rune) bool {
	if r < 0x80 {
		return r == '_' || r >= '0' && r <= '9' || r >= 'a' && r <= 'z' || r >= 'A' && r <= 'Z'
	}
	return unicode.IsLetter(r) || unicode.IsNumber(r)
}

// Strip is str.strip() with no argument.
func Strip(s string) string { return strings.TrimFunc(s, IsSpace) }

// LStrip is str.lstrip() with no argument.
func LStrip(s string) string { return strings.TrimLeftFunc(s, IsSpace) }

// RStrip is str.rstrip() with no argument.
func RStrip(s string) string { return strings.TrimRightFunc(s, IsSpace) }

// Fields is str.split() with no argument.
func Fields(s string) []string { return strings.FieldsFunc(s, IsSpace) }

// JoinFields is ' '.join(s.split()).
func JoinFields(s string) string { return strings.Join(Fields(s), " ") }

func lineBreak(r rune) bool {
	switch r {
	case '\n', '\r', '\v', '\f', 0x1c, 0x1d, 0x1e, 0x85, 0x2028, 0x2029:
		return true
	}
	return false
}

// SplitLines is str.splitlines(keepends).
func SplitLines(s string, keepends bool) []string {
	var out []string
	start, i := 0, 0
	for i < len(s) {
		r, size := utf8.DecodeRuneInString(s[i:])
		if !lineBreak(r) {
			i += size
			continue
		}
		end := i + size
		if r == '\r' && end < len(s) && s[end] == '\n' {
			end++
		}
		if keepends {
			out = append(out, s[start:end])
		} else {
			out = append(out, s[start:i])
		}
		start, i = end, end
	}
	if start < len(s) {
		out = append(out, s[start:])
	}
	return out
}

// Len is len(str): the number of code points.
func Len(s string) int { return utf8.RuneCountInString(s) }

// Head is s[:n] in code points (n >= 0).
func Head(s string, n int) string {
	i := 0
	for count := 0; i < len(s) && count < n; count++ {
		_, size := utf8.DecodeRuneInString(s[i:])
		i += size
	}
	return s[:i]
}

// Tail is s[-n:] in code points (n > 0).
func Tail(s string, n int) string {
	i := len(s)
	for count := 0; i > 0 && count < n; count++ {
		_, size := utf8.DecodeLastRuneInString(s[:i])
		i -= size
	}
	return s[i:]
}

// Universal is the text a file opened in Python's text mode reads: "\r\n" and "\r" become "\n".
func Universal(s string) string {
	if !strings.Contains(s, "\r") {
		return s
	}
	return strings.ReplaceAll(strings.ReplaceAll(s, "\r\n", "\n"), "\r", "\n")
}

// ReadText is Path.read_text(): the file in UTF-8 with universal newlines.
func ReadText(path string) (string, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return "", err
	}
	return Universal(string(data)), nil
}

// ReadTextReplace is Path.read_text(errors='replace').
func ReadTextReplace(path string) (string, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		return "", err
	}
	return Universal(strings.ToValidUTF8(string(data), "�")), nil
}

// The classes of Python's re module for str patterns.
const (
	spaceClass = `\t\n\v\f\r\x1c-\x1f\x{85}\p{Z}`
	wordClass  = `\p{L}\p{N}_`
	// S is Python's `\s`, NS its `\S`, W its `\w` and NW its `\W`.
	S  = `[` + spaceClass + `]`
	NS = `[^` + spaceClass + `]`
	W  = `[` + wordClass + `]`
	NW = `[^` + wordClass + `]`
)

// Re compiles a Python pattern that uses `\s`, `\S`, `\w`, `\W` and `\d` (also inside character classes) with
// Python's Unicode meaning. `\b` has no RE2 equivalent with Python's meaning and must be written out by hand.
func Re(pattern string) *regexp.Regexp {
	var b strings.Builder
	inClass := false
	for i := 0; i < len(pattern); i++ {
		c := pattern[i]
		if c == '\\' && i+1 < len(pattern) {
			n := pattern[i+1]
			i++
			switch {
			case n == 'b' || n == 'B':
				panic("py.Re: write \\b out by hand: " + pattern)
			case n == 's' && inClass:
				b.WriteString(spaceClass)
			case n == 'w' && inClass:
				b.WriteString(wordClass)
			case n == 'd' && inClass:
				b.WriteString(`\p{Nd}`)
			case (n == 'S' || n == 'W') && inClass:
				panic("py.Re: negated class inside a class: " + pattern)
			case n == 's':
				b.WriteString(S)
			case n == 'S':
				b.WriteString(NS)
			case n == 'w':
				b.WriteString(W)
			case n == 'W':
				b.WriteString(NW)
			case n == 'd':
				b.WriteString(`\p{Nd}`)
			default:
				b.WriteByte('\\')
				b.WriteByte(n)
			}
			continue
		}
		if c == '[' && !inClass {
			inClass = true
			b.WriteByte(c)
			if i+1 < len(pattern) && pattern[i+1] == '^' {
				b.WriteByte('^')
				i++
			}
			if i+1 < len(pattern) && pattern[i+1] == ']' {
				b.WriteByte(']')
				i++
			}
			continue
		}
		if c == ']' && inClass {
			inClass = false
		}
		b.WriteByte(c)
	}
	return regexp.MustCompile(b.String())
}

// Full compiles a pattern for re.fullmatch: it must span the whole string.
func Full(pattern string) *regexp.Regexp { return Re(`^(?:` + pattern + `)$`) }

// Anchored compiles a pattern for re.match: it must start at the start of the string.
func Anchored(pattern string) *regexp.Regexp { return Re(`^(?:` + pattern + `)`) }

// Boundary reports Python's `\b` at byte offset i of s: one side is a word character and the other is not.
func Boundary(s string, i int) bool {
	before, after := false, false
	if i > 0 {
		r, _ := utf8.DecodeLastRuneInString(s[:i])
		before = IsWord(r)
	}
	if i < len(s) {
		r, _ := utf8.DecodeRuneInString(s[i:])
		after = IsWord(r)
	}
	return before != after
}

// ContainsWord is re.search(rf'\b{re.escape(word)}\b', s) for a word that starts and ends with word characters.
func ContainsWord(s, word string) bool {
	from := 0
	for {
		i := strings.Index(s[from:], word)
		if i < 0 {
			return false
		}
		at := from + i
		if Boundary(s, at) && Boundary(s, at+len(word)) {
			return true
		}
		_, size := utf8.DecodeRuneInString(s[at:])
		from = at + size
	}
}

// Before is the pattern for a `\b` in front of a word character: the start of the text or a non-word character.
const Before = `(?:^|` + NW + `)`

// After is the pattern for a `\b` after a word character: a non-word character or the end of the text.
const After = `(?:` + NW + `|\z)`
