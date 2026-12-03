// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

// Package classify is the mapping files' element classifier (api_differences.Classifier), shared by the porter and
// the IR's world pass: an element is classified by its exact row, else by the pattern row with the longest literal
// prefix, then the fewest '**', then the longest pattern, then the first key. '*' stays within one name (it stops at
// . # ( ) ,) and '**' crosses everything.
package classify

import (
	"sort"
	"strings"
	"unicode/utf8"
)

const separators = ".#(),"

type pattern[R any] struct {
	rankN, stars, rankLen int
	key                   string
	tokens                []globToken
	row                   R
}

type globToken struct {
	kind int // 0 literal rune, 1 '*', 2 '**'
	r    rune
}

// Classifier indexes one mapping's rows by key.
type Classifier[R any] struct {
	exact    map[string]R
	byPrefix map[string][]*pattern[R]
	lengths  []int
}

// New indexes a mapping's rows, given its keys in file order.
func New[R any](order []string, rows map[string]R) *Classifier[R] {
	c := &Classifier[R]{exact: map[string]R{}, byPrefix: map[string][]*pattern[R]{}}
	seen := map[int]bool{}
	for _, key := range order {
		row := rows[key]
		star := strings.Index(key, "*")
		if star < 0 {
			c.exact[key] = row
			continue
		}
		n := utf8.RuneCountInString(key[:star])
		p := &pattern[R]{rankN: -n, stars: strings.Count(key, "**"), rankLen: -utf8.RuneCountInString(key), key: key,
			row: row, tokens: globTokens(key)}
		c.byPrefix[key[:star]] = append(c.byPrefix[key[:star]], p)
		if !seen[n] {
			seen[n] = true
			c.lengths = append(c.lengths, n)
		}
	}
	sort.Sort(sort.Reverse(sort.IntSlice(c.lengths)))
	return c
}

func globTokens(key string) []globToken {
	var out []globToken
	runes := []rune(key)
	for i := 0; i < len(runes); i++ {
		if runes[i] == '*' {
			if i+1 < len(runes) && runes[i+1] == '*' {
				out = append(out, globToken{kind: 2})
				i++
			} else {
				out = append(out, globToken{kind: 1})
			}
			continue
		}
		out = append(out, globToken{kind: 0, r: runes[i]})
	}
	return out
}

func globMatch(tokens []globToken, s []rune) bool {
	if len(tokens) == 0 {
		return len(s) == 0
	}
	t := tokens[0]
	switch t.kind {
	case 0:
		return len(s) > 0 && s[0] == t.r && globMatch(tokens[1:], s[1:])
	case 1:
		for i := 0; ; i++ {
			if globMatch(tokens[1:], s[i:]) {
				return true
			}
			if i >= len(s) || strings.ContainsRune(separators, s[i]) {
				return false
			}
		}
	default:
		for i := 0; i <= len(s); i++ {
			if globMatch(tokens[1:], s[i:]) {
				return true
			}
		}
		return false
	}
}

func (p *pattern[R]) less(q *pattern[R]) bool {
	if p.rankN != q.rankN {
		return p.rankN < q.rankN
	}
	if p.stars != q.stars {
		return p.stars < q.stars
	}
	if p.rankLen != q.rankLen {
		return p.rankLen < q.rankLen
	}
	return p.key < q.key
}

// Classify returns the key and row that classify an element; ok is false when none does.
func (c *Classifier[R]) Classify(element string) (key string, row R, ok bool) {
	if row, found := c.exact[element]; found {
		return element, row, true
	}
	runes := []rune(element)
	var best *pattern[R]
	for _, n := range c.lengths {
		if n > len(runes) {
			continue
		}
		for _, p := range c.byPrefix[string(runes[:n])] {
			if (best == nil || p.less(best)) && globMatch(p.tokens, runes) {
				best = p
			}
		}
		if best != nil {
			return best.key, best.row, true
		}
	}
	var zero R
	return "", zero, false
}
