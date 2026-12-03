// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package jtree

import (
	"unicode"
	"unicode/utf8"
)

// The tree-sitter trees the C helper prints carry no positions, so a tree-sitter node is matched to its jtree node
// through the source's identifier tokens: the k-th identifier spelled S inside a body is the same token in both
// trees. Lex lists the identifier tokens of a source range; Align pairs them with the helper's identifier leaves.

// Token is one identifier token: its spelling and UTF-16 offset (javac's positions count UTF-16 units).
type Token struct {
	Text   string
	Offset int
}

var keywords = map[string]bool{}

func init() {
	for _, k := range []string{"abstract", "assert", "boolean", "break", "byte", "case", "catch", "char", "class",
		"const", "continue", "default", "do", "double", "else", "enum", "extends", "final", "finally", "float", "for",
		"goto", "if", "implements", "import", "instanceof", "int", "interface", "long", "native", "new", "package",
		"private", "protected", "public", "return", "short", "static", "strictfp", "super", "switch",
		"synchronized", "this", "throw", "throws", "transient", "try", "void", "volatile", "while", "true", "false",
		"null", "_"} {
		keywords[k] = true
	}
}

func identStart(r rune) bool {
	return r == '_' || r == '$' || unicode.IsLetter(r) || unicode.Is(unicode.Nl, r) || unicode.Is(unicode.Sc, r) ||
		unicode.Is(unicode.Pc, r)
}

func identPart(r rune) bool {
	return identStart(r) || unicode.IsDigit(r) || unicode.Is(unicode.Mn, r) || unicode.Is(unicode.Mc, r) ||
		unicode.Is(unicode.Nd, r) || unicode.Is(unicode.Cf, r)
}

// Lex lists the identifier tokens (not keywords or literals, but this and super) whose UTF-16 offsets lie in
// [start, end).
func Lex(src []byte, start, end int) []Token {
	var out []Token
	u16 := 0 // UTF-16 offset of src[i]
	i := 0
	next := func() rune {
		r, size := utf8.DecodeRune(src[i:])
		i += size
		if r >= 0x10000 {
			u16 += 2
		} else {
			u16++
		}
		return r
	}
	peek := func(k int) byte {
		if i+k < len(src) {
			return src[i+k]
		}
		return 0
	}
	for i < len(src) && u16 < end {
		c := src[i]
		switch {
		case c == '/' && peek(1) == '/':
			for i < len(src) && src[i] != '\n' {
				next()
			}
		case c == '/' && peek(1) == '*':
			next()
			next()
			for i < len(src) && !(src[i] == '*' && peek(1) == '/') {
				next()
			}
			if i < len(src) {
				next()
				next()
			}
		case c == '"' && peek(1) == '"' && peek(2) == '"':
			next()
			next()
			next()
			for i < len(src) && !(src[i] == '"' && peek(1) == '"' && peek(2) == '"') {
				if src[i] == '\\' {
					next()
				}
				if i < len(src) {
					next()
				}
			}
			if i < len(src) {
				next()
				next()
				next()
			}
		case c == '"' || c == '\'':
			next()
			for i < len(src) && src[i] != c && src[i] != '\n' {
				if src[i] == '\\' {
					next()
				}
				if i < len(src) {
					next()
				}
			}
			if i < len(src) {
				next()
			}
		case c >= '0' && c <= '9' || c == '.' && peek(1) >= '0' && peek(1) <= '9':
			for i < len(src) {
				d := src[i]
				if d >= '0' && d <= '9' || d >= 'a' && d <= 'z' || d >= 'A' && d <= 'Z' || d == '_' || d == '.' {
					prev := d
					next()
					if (prev == 'e' || prev == 'E' || prev == 'p' || prev == 'P') && i < len(src) &&
						(src[i] == '+' || src[i] == '-') {
						next()
					}
					continue
				}
				break
			}
		default:
			r, _ := utf8.DecodeRune(src[i:])
			if !identStart(r) {
				next()
				continue
			}
			at := u16
			from := i
			next()
			for i < len(src) {
				r, _ := utf8.DecodeRune(src[i:])
				if !identPart(r) {
					break
				}
				next()
			}
			text := string(src[from:i])
			// this and super anchor explicit constructor invocations (this(...), super(...))
			if (!keywords[text] || text == "this" || text == "super") && at >= start && at < end {
				out = append(out, Token{text, at})
			}
		}
	}
	return out
}

// Leaf is a tree-sitter identifier leaf: an opaque key and its spelling, in pre-order.
type Leaf[K comparable] struct {
	Key  K
	Text string
}

// Align gives each leaf the offset of its token: the k-th leaf spelled S takes the k-th token spelled S. A spelling
// whose leaf and token counts differ is left out (an unaligned spelling never guesses). It reports how many leaves
// stay unaligned.
func Align[K comparable](leaves []Leaf[K], tokens []Token) (map[K]int, int) {
	byText := map[string][]int{}
	for _, t := range tokens {
		byText[t.Text] = append(byText[t.Text], t.Offset)
	}
	count := map[string]int{}
	for _, l := range leaves {
		count[l.Text]++
	}
	out := map[K]int{}
	seen := map[string]int{}
	missed := 0
	for _, l := range leaves {
		offs := byText[l.Text]
		if len(offs) != count[l.Text] {
			missed++
			continue
		}
		out[l.Key] = offs[seen[l.Text]]
		seen[l.Text]++
	}
	return out, missed
}

// Index maps name-token offsets to the jtree nodes that carry them ("n": calls, new, selects, identifiers).
type Index map[int][]*Node

// NewIndex indexes every node under root (root included) by its name offset.
func NewIndex(root *Node) Index {
	idx := Index{}
	root.Walk(func(n *Node) bool {
		if n.N != nil && *n.N >= 0 && !n.Implicit {
			idx[*n.N] = append(idx[*n.N], n)
		}
		return true
	})
	return idx
}

// At is the node of kind k whose name token is at offset, or nil.
func (x Index) At(offset int, kinds ...string) *Node {
	for _, n := range x[offset] {
		for _, k := range kinds {
			if n.K == k {
				return n
			}
		}
	}
	return nil
}
