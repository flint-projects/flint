// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"fmt"
	"regexp"
	"strings"
	"unicode/utf8"

	"flint/tools/porter/internal/py"
)

// Splicing a generated declaration into a hand module (porter_gate.scan ... splice_one, accessors.member_spans and
// splice): the gate compares a hand port with the porter's output by replacing the hand declaration in a copy of
// its module and describing both.

// Token is one identifier, punctuation mark or literal outside comments, at its byte offset.
type Token struct {
	Text string
	Off  int
}

// quoted is the length of a `"…"` or `'…'` literal at s[i:], or 0: Python's `q(?:[^q\\]|\\.)*q`, where `.` does
// not match a newline.
func quoted(s string, i int, q byte) int {
	j := i + 1
	for j < len(s) {
		switch s[j] {
		case q:
			return j + 1 - i
		case '\\':
			if j+1 >= len(s) || s[j+1] == '\n' {
				return 0
			}
			_, size := utf8.DecodeRuneInString(s[j+1:])
			j += 1 + size
		default:
			j++
		}
	}
	return 0
}

// Scan is porter_gate.scan: the tokens outside comments; string literals stay one token.
func Scan(source string) []Token {
	var tokens []Token
	i, n := 0, len(source)
	for i < n {
		if strings.HasPrefix(source[i:], "/+") {
			depth := 1
			i += 2
			for i < n && depth > 0 {
				switch {
				case strings.HasPrefix(source[i:], "/+"):
					depth++
					i += 2
				case strings.HasPrefix(source[i:], "+/"):
					depth--
					i += 2
				default:
					i++
				}
			}
			continue
		}
		r, size := utf8.DecodeRuneInString(source[i:])
		if py.IsSpace(r) {
			i += size
			continue
		}
		length, comment := 0, false
		switch c := source[i]; {
		case strings.HasPrefix(source[i:], "//"):
			end := strings.IndexByte(source[i:], '\n')
			if end < 0 {
				end = n - i
			}
			length, comment = end, true
		case strings.HasPrefix(source[i:], "/*"):
			if end := strings.Index(source[i+2:], "*/"); end >= 0 {
				length, comment = end+4, true
			}
		case c == '"' || c == '\'':
			length = quoted(source, i, c)
		case c == '`':
			if end := strings.IndexByte(source[i+1:], '`'); end >= 0 {
				length = end + 2
			}
		case c == 'r' && i+1 < n && source[i+1] == '"':
			if end := strings.IndexByte(source[i+2:], '"'); end >= 0 {
				length = end + 3
			}
		}
		if length == 0 && (r == '_' || r < 0x80 && (r|0x20 >= 'a' && r|0x20 <= 'z')) {
			j := i + size
			for j < n {
				w, wsize := utf8.DecodeRuneInString(source[j:])
				if !py.IsWord(w) {
					break
				}
				j += wsize
			}
			length = j - i
		}
		if length == 0 {
			length = size
		}
		if !comment {
			tokens = append(tokens, Token{source[i : i+length], i})
		}
		i += length
	}
	return tokens
}

// LineStart is porter_gate.line_start: the offset of the line holding offset.
func LineStart(source string, offset int) int {
	return strings.LastIndexByte(source[:offset], '\n') + 1
}

var pairs = map[string]string{"{": "}", "(": ")", "[": "]"}

// Matching is porter_gate.matching: the index of the token closing the bracket at index.
func Matching(tokens []Token, index int) (int, error) {
	opening, depth := tokens[index].Text, 0
	closing := pairs[opening]
	for j := index; j < len(tokens); j++ {
		switch tokens[j].Text {
		case opening:
			depth++
		case closing:
			depth--
			if depth == 0 {
				return j, nil
			}
		}
	}
	return 0, fmt.Errorf("unbalanced %s", opening)
}

// Span is one top-level declaration: its name and [Start, End) offsets, leading attribute lines included.
type Span struct {
	Name       string
	Start, End int
}

// Spans are the declarations of a module in source order, the first of each name only.
type Spans []Span

// Get is the span of a name.
func (s Spans) Get(name string) (Span, bool) {
	for _, d := range s {
		if d.Name == name {
			return d, true
		}
	}
	return Span{}, false
}

var (
	identRe  = py.Full(`[A-Za-z_]\w*`)
	headTail = py.Full(`[A-Za-z_]\w*|[\])*]`)
	keywords = map[string]bool{"struct": true, "class": true, "interface": true, "enum": true, "union": true}
)

func skipTo(tokens []Token, k int) (int, error) {
	for k < len(tokens) && tokens[k].Text != "{" && tokens[k].Text != ";" {
		if t := tokens[k].Text; t == "(" || t == "[" {
			m, err := Matching(tokens, k)
			if err != nil {
				return 0, err
			}
			k = m + 1
		} else {
			k++
		}
	}
	return k, nil
}

// Declarations is porter_gate.declarations: the declarations at brace depth 0, with leading attribute lines.
func Declarations(source string) (Spans, error) {
	tokens := Scan(source)
	var found Spans
	seen := map[string]bool{}
	add := func(name string, start, end int) {
		if !seen[name] {
			seen[name] = true
			found = append(found, Span{name, start, end})
		}
	}
	depth := 0
	for i := 0; i < len(tokens); {
		text := tokens[i].Text
		switch {
		case text == "{":
			depth++
		case text == "}":
			depth--
		case depth == 0 && keywords[text] && i+1 < len(tokens) && identRe.MatchString(tokens[i+1].Text):
			k, err := skipTo(tokens, i+2)
			if err != nil {
				return nil, err
			}
			if k < len(tokens) {
				end := k
				if tokens[k].Text == "{" {
					if end, err = Matching(tokens, k); err != nil {
						return nil, err
					}
				}
				add(tokens[i+1].Text, AttributeStart(source, tokens[i].Off), tokens[end].Off+1)
				i = end + 1
				continue
			}
		case depth == 0 && text == "(" && i > 1 && identRe.MatchString(tokens[i-1].Text) &&
			headTail.MatchString(tokens[i-2].Text) && tokens[i-2].Text != "import" && tokens[i-2].Text != "module":
			closing, err := Matching(tokens, i)
			if err != nil {
				return nil, err
			}
			k, err := skipTo(tokens, closing+1)
			if err != nil {
				return nil, err
			}
			if k < len(tokens) && tokens[k].Text == "{" {
				end, err := Matching(tokens, k)
				if err != nil {
					return nil, err
				}
				add(tokens[i-1].Text, AttributeStart(source, tokens[i-1].Off), tokens[end].Off+1)
				i = end + 1
				continue
			}
		}
		i++
	}
	return found, nil
}

const attributeWord = `(?:@[\w.]+(?:\(.*\))?|deprecated(?:\(.*\))?|final|abstract|static|extern\(\w+\))`

var (
	attributeLineRe = py.Full(`\s*(?:` + attributeWord + `\s*)+`)
	nestedTypeRe    = py.Anchored(`\s*(?:` + attributeWord + `\s*)*(?:struct|class|interface|enum|union)(?:` + py.NW + `|$)`)
)

// AttributeStart is porter_gate.attribute_start: the start of the declaration's line, moved up over attribute lines.
func AttributeStart(source string, offset int) int {
	start := LineStart(source, offset)
	for start > 0 {
		previous := LineStart(source, start-1)
		if !attributeLineRe.MatchString(source[previous : start-1]) {
			break
		}
		start = previous
	}
	return start
}

// GeneratedBody is porter_gate.generated_body: the one generated region of port-spring's output.
func GeneratedBody(source string) (string, error) {
	found, err := Regions(source)
	if err != nil {
		return "", err
	}
	if len(found) != 1 {
		return "", fmt.Errorf("port-spring output has no single generated region")
	}
	return found[0].Body, nil
}

func firstBrace(tokens []Token) int {
	for i, t := range tokens {
		if t.Text == "{" {
			return i
		}
	}
	return -1
}

// CarriedNestedTypes is porter_gate.carried_nested_types: the hand type's nested type declarations (with a body)
// that the generated text does not declare, kept by a splice.
func CarriedNestedTypes(declaration, generated string) (string, error) {
	tokens := Scan(declaration)
	opening := firstBrace(tokens)
	if opening < 0 {
		return "", fmt.Errorf("StopIteration: the declaration has no body")
	}
	closing, err := Matching(tokens, opening)
	if err != nil {
		return "", err
	}
	inner := declaration[tokens[opening].Off+1 : tokens[closing].Off]
	spans, err := Declarations(inner)
	if err != nil {
		return "", err
	}
	var b strings.Builder
	for _, s := range spans {
		piece := inner[s.Start:s.End]
		if !nestedTypeRe.MatchString(piece) || firstBrace(Scan(piece)) < 0 {
			continue
		}
		declared := cachedRe(py.Before + `(?:struct|class|interface|enum|union)` + py.S + `+` +
			regexp.QuoteMeta(s.Name) + py.After)
		if declared.MatchString(generated) {
			continue
		}
		b.WriteString("\n\n    " + py.Strip(piece))
	}
	return b.String(), nil
}

// SpliceOne is porter_gate.splice_one: the hand module with its top-level declaration `name` replaced by text.
func SpliceOne(hand, name, text string) (string, error) {
	existing, err := Declarations(hand)
	if err != nil {
		return "", err
	}
	span, ok := existing.Get(name)
	if !ok {
		return "", fmt.Errorf("the hand module declares no top-level %s", name)
	}
	carried, err := CarriedNestedTypes(hand[span.Start:span.End], text)
	if err != nil {
		return "", err
	}
	if carried != "" {
		tokens := Scan(text)
		opening := firstBrace(tokens)
		if opening < 0 {
			return "", fmt.Errorf("StopIteration: the generated text has no body")
		}
		closing, err := Matching(tokens, opening)
		if err != nil {
			return "", err
		}
		cut := tokens[closing].Off
		text = text[:cut] + carried + "\n" + text[cut:]
	}
	return hand[:span.Start] + text + hand[span.End:], nil
}

// MemberSpan is one member function's [Begin, End) and the indentation of its line ("" when code precedes it).
type MemberSpan struct {
	Begin, End int
	Indent     string
}

// MemberSpans is accessors.member_spans: each member function `name` with `arity` parameters of top-level type
// `typeName`.
func MemberSpans(source, typeName, name string, arity int) ([]MemberSpan, error) {
	spans, err := Declarations(source)
	if err != nil {
		return nil, err
	}
	span, ok := spans.Get(typeName)
	if !ok {
		return nil, Unsupportedf("the hand module declares no top-level %s", typeName)
	}
	var tokens []Token
	for _, t := range Scan(source) {
		if span.Start <= t.Off && t.Off < span.End {
			tokens = append(tokens, t)
		}
	}
	first := firstBrace(tokens)
	if first < 0 {
		return nil, fmt.Errorf("StopIteration: %s has no body", typeName)
	}
	var found []MemberSpan
	depth, paren, boundary := 0, 0, first
	for i := first; i < len(tokens); {
		text := tokens[i].Text
		switch {
		case text == "{":
			depth++
			if depth == 1 {
				boundary = i
			}
		case text == "}":
			depth--
			if depth == 1 {
				boundary = i
			}
			if depth == 0 {
				return found, nil
			}
		case text == "(" || text == "[":
			paren++
		case text == ")" || text == "]":
			paren--
		case depth == 1 && paren == 0 && (text == ";" || text == ":"):
			boundary = i
		case depth == 1 && paren == 0 && text == name && i+1 < len(tokens) && tokens[i+1].Text == "(" &&
			tokens[i-1].Text != "." && tokens[i-1].Text != "new" && tokens[i-1].Text != "=" && tokens[i-1].Text != "return":
			closing, err := Matching(tokens, i+1)
			if err != nil {
				return nil, err
			}
			inside := tokens[i+2 : closing]
			count, level := 0, 0
			if len(inside) > 0 {
				count = 1
			}
			for _, t := range inside {
				switch t.Text {
				case "(", "[", "{":
					level++
				case ")", "]", "}":
					level--
				case ",":
					if level == 0 {
						count++
					}
				}
			}
			k := closing + 1
			for k < len(tokens) && tokens[k].Text != "{" && tokens[k].Text != ";" && tokens[k].Text != "=>" {
				if t := tokens[k].Text; t == "(" || t == "[" {
					m, err := Matching(tokens, k)
					if err != nil {
						return nil, err
					}
					k = m + 1
				} else {
					k++
				}
			}
			if k >= len(tokens) {
				return found, nil
			}
			last := k
			switch tokens[k].Text {
			case "{":
				if last, err = Matching(tokens, k); err != nil {
					return nil, err
				}
			case "=>":
				for tokens[last].Text != ";" {
					if t := tokens[last].Text; t == "(" || t == "[" || t == "{" {
						m, err := Matching(tokens, last)
						if err != nil {
							return nil, err
						}
						last = m + 1
					} else {
						last++
					}
				}
			}
			if count == arity {
				begin := tokens[boundary+1].Off
				line := LineStart(source, begin)
				indent := source[line:begin]
				if py.Strip(indent) != "" {
					indent = ""
				}
				found = append(found, MemberSpan{begin, tokens[last].Off + 1, indent})
			}
			i = last + 1
			boundary = last
			continue
		}
		i++
	}
	return found, nil
}

// MemberChange is one member replaced by SpliceMembers: (name, arity, text).
type MemberChange struct {
	Name  string
	Arity int
	Text  string
}

// SpliceMembers is accessors.splice: the source with each member replaced; Unsupported on an ambiguous member.
func SpliceMembers(source, typeName string, changes []MemberChange) (string, error) {
	type edit struct {
		begin, end int
		text       string
	}
	var edits []edit
	for _, c := range changes {
		spans, err := MemberSpans(source, typeName, c.Name, c.Arity)
		if err != nil {
			return "", err
		}
		if len(spans) != 1 {
			return "", Unsupportedf("the hand class has %d members %s with %d parameter(s)", len(spans), c.Name, c.Arity)
		}
		edits = append(edits, edit{spans[0].Begin, spans[0].End, Indented(c.Text, spans[0].Indent)})
	}
	// sorted(edits, reverse=True): by begin, then end, then text, descending.
	for i := 1; i < len(edits); i++ {
		for j := i; j > 0; j-- {
			a, b := edits[j-1], edits[j]
			less := a.begin < b.begin || a.begin == b.begin && (a.end < b.end || a.end == b.end && a.text < b.text)
			if !less {
				break
			}
			edits[j-1], edits[j] = b, a
		}
	}
	for _, e := range edits {
		source = source[:e.begin] + e.text + source[e.end:]
	}
	return source, nil
}

// FirstDifference is porter_gate.first_difference.
func FirstDifference(left, right string) string {
	a, b := py.SplitLines(left, false), py.SplitLines(right, false)
	for i := 0; i < len(a) && i < len(b); i++ {
		if a[i] != b[i] {
			return "hand `" + a[i] + "` / generated `" + b[i] + "`"
		}
	}
	return fmt.Sprintf("hand has %d lines, generated %d", len(a), len(b))
}
