// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"fmt"
	"sort"
	"strings"

	"flint/tools/porter/internal/py"
)

// Hand members in generated regions (P4). A generated type may carry members Java doesn't have, D-only helpers and
// engine hooks, in one block of its body:
//
//	// port:hand <type id>
//	...members, verbatim...
//	// port:end-hand
//
// Re-emitting the type keeps the block as written, like a `port:body` region, and the gate regenerates the region
// with it. The block is the type's D design where it has one: a Java member the block declares by name is not
// generated (`port:pending <element>: declared by hand (port:hand)`), and Java's private instance fields are not
// generated beside it, because their storage is the block's. When a region is re-emitted with members outside any
// marker that Java doesn't declare (no Java member, field or nested type of that D name), they are moved into the
// block instead of being dropped.

const (
	// HandMarker opens a type's hand block; HandEnd closes it.
	HandMarker = "// port:hand "
	HandEnd    = "// port:end-hand"
	// handReason is the pending reason of a Java member a hand block declares.
	handReason = "declared by hand (port:hand)"
	// handStateReason is the pending reason of a private instance field beside a hand block.
	handStateReason = "private state of the port:hand block's design"
)

// HandKey is the key of a type's hand block among a module's written bodies.
func HandKey(typeID string) string { return "port:hand " + typeID }

// HandBlocks are the hand blocks a module's text holds, by HandKey, each line without the marker's indentation.
func HandBlocks(text string) map[string][]string {
	out := map[string][]string{}
	lines := py.SplitLines(text, false)
	for i := 0; i < len(lines); i++ {
		stripped := py.Strip(lines[i])
		if !strings.HasPrefix(stripped, HandMarker) {
			continue
		}
		typeID := py.Strip(stripped[len(HandMarker):])
		indent := lines[i][:len(lines[i])-len(py.LStrip(lines[i]))]
		j := i + 1
		for j < len(lines) && py.Strip(lines[j]) != HandEnd {
			j++
		}
		block := make([]string, 0, j-i-1)
		for _, line := range lines[i+1 : j] {
			if strings.HasPrefix(line, indent) {
				block = append(block, line[len(indent):])
			} else {
				block = append(block, py.Strip(line))
			}
		}
		out[HandKey(typeID)] = block
		i = j
	}
	return out
}

// handText is a hand block as Derive writes it into the type body.
func handText(typeID string, block []string) string {
	return HandMarker + typeID + "\n" + strings.Join(block, "\n") + "\n" + HandEnd
}

// memberSpan is one member of a D aggregate body: its name ("" for a mixin or another unnamed item, "this" for a
// constructor) and the [start, end) of its text, leading comments and attributes included.
type memberSpan struct {
	name       string
	start, end int
}

var dAttributeWords = map[string]bool{"pragma": true, "deprecated": true, "extern": true, "align": true,
	"package": true, "scope": true, "ref": true, "return": true, "static": true, "final": true, "abstract": true,
	"override": true, "public": true, "private": true, "protected": true, "export": true, "const": true,
	"immutable": true, "shared": true, "nothrow": true, "pure": true, "auto": true, "synchronized": true,
	"__gshared": true, "inout": true}

// classMembers splits a D aggregate body (the text between its braces) into its members.
func classMembers(body string) []memberSpan {
	tokens := Scan(body)
	var out []memberSpan
	prevEnd := 0
	for i := 0; i < len(tokens); {
		end, name := memberEnd(tokens, i)
		if end <= i {
			end = i + 1
		}
		// the member's text runs from the end of the previous one (its comments and attributes) to its last token
		last := tokens[end-1]
		stop := last.Off + len(last.Text)
		from := prevEnd
		out = append(out, memberSpan{name, from, stop})
		prevEnd = stop
		i = end
	}
	return out
}

// memberEnd is the index after a member's last token, and its name.
func memberEnd(tokens []Token, i int) (int, string) {
	name, assigned := "", false
	first := tokens[i].Text
	switch {
	case first == "unittest" || first == "invariant":
		name = first
	case first == "~" && i+1 < len(tokens) && tokens[i+1].Text == "this":
		name = "~this"
	}
	for k := i; k < len(tokens); k++ {
		t := tokens[k].Text
		switch t {
		case "(", "[":
			if name == "" && t == "(" && k > i {
				prev := tokens[k-1].Text
				if identRe.MatchString(prev) && !dAttributeWords[prev] && !(k > i+1 && tokens[k-2].Text == "@") {
					name = prev
				}
			}
			m, err := Matching(tokens, k)
			if err != nil {
				return len(tokens), name
			}
			k = m
		case "=":
			assigned = true
			if name == "" && k > i && identRe.MatchString(tokens[k-1].Text) {
				name = tokens[k-1].Text
			}
		case ";":
			if name == "" && k > i && identRe.MatchString(tokens[k-1].Text) && !isMixin(tokens, i) {
				name = tokens[k-1].Text
			}
			if isMixin(tokens, i) && !(k > i+1 && tokens[i+1].Text == "template") {
				name = ""
			}
			return k + 1, name
		case "{":
			if name == "" {
				for j := i; j < k; j++ {
					if keywords[tokens[j].Text] || tokens[j].Text == "template" {
						if j+1 < k && identRe.MatchString(tokens[j+1].Text) {
							name = tokens[j+1].Text
						}
						break
					}
				}
			}
			m, err := Matching(tokens, k)
			if err != nil {
				return len(tokens), name
			}
			if assigned { // an initializer's braces: the member ends at its semicolon
				k = m
				continue
			}
			return m + 1, name
		case "class", "struct", "interface", "union", "enum", "template":
			if name == "" && k+1 < len(tokens) && identRe.MatchString(tokens[k+1].Text) &&
				!(t == "enum" && k+2 < len(tokens) && tokens[k+2].Text != "{" && tokens[k+2].Text != ":") {
				name = tokens[k+1].Text
			}
		}
	}
	return len(tokens), name
}

func isMixin(tokens []Token, i int) bool { return tokens[i].Text == "mixin" }

// memberNamesOf are the names a hand block (or any aggregate body) declares.
func memberNamesOf(block string) map[string]bool {
	out := map[string]bool{}
	for _, m := range classMembers(block) {
		if m.name != "" {
			out[m.name] = true
		}
	}
	return out
}

// javaNames are the D names the porter generates in a type's body: its fields (and R24's private `name_`), methods,
// constructors, nested types, and the R3 Defaults template.
func javaNames(decl *TypeDecl) map[string]bool {
	out := map[string]bool{"this": true, "Defaults": true}
	for _, f := range decl.Fields {
		for _, d := range f.Declarators {
			out[DName(d.Name)] = true
			out[DName(d.Name)+"_"] = true
		}
	}
	for _, m := range decl.Methods {
		out[DName(m.Name)] = true
	}
	for _, t := range decl.Types {
		out[DName(t.Name)] = true
	}
	return out
}

// UnmarkedHandMembers are the members of a type's committed region body that Java doesn't declare and no marker
// holds: lines a lane added outside `port:body` and `port:hand`, which a re-emit keeps in the hand block.
func UnmarkedHandMembers(regionBody string, decl *TypeDecl) []string {
	tokens := Scan(regionBody)
	open := firstBrace(tokens)
	if open < 0 {
		return nil
	}
	closing, err := Matching(tokens, open)
	if err != nil {
		return nil
	}
	inner := regionBody[tokens[open].Off+1 : tokens[closing].Off]
	// the hand block itself is already kept
	if at := strings.Index(inner, HandMarker); at >= 0 {
		if end := strings.Index(inner[at:], HandEnd); end >= 0 {
			inner = inner[:LineStart(inner, at)] + inner[at+end+len(HandEnd):]
		}
	}
	java := javaNames(decl)
	var out []string
	for _, m := range classMembers(inner) {
		if m.name == "" || java[m.name] {
			continue
		}
		text := strings.Trim(inner[m.start:m.end], "\n")
		var lines []string
		for _, line := range strings.Split(text, "\n") {
			if strings.HasPrefix(py.Strip(line), "// port:pending ") {
				continue // the porter's own lines, written again
			}
			lines = append(lines, strings.TrimPrefix(line, "    "))
		}
		for len(lines) > 0 && py.Strip(lines[0]) == "" {
			lines = lines[1:]
		}
		if len(out) > 0 {
			out = append(out, "")
		}
		out = append(out, lines...)
	}
	return out
}

// withHand is a copy of a declaration without what a hand block declares, and the pending reasons of what it left
// out: Java members of a name the block declares, and private instance fields (the block's design holds the state).
func withHand(typeID string, decl *TypeDecl, block []string) (*TypeDecl, map[string]string) {
	names := memberNamesOf(strings.Join(block, "\n"))
	pending := map[string]string{}
	out := *decl
	out.Fields, out.Methods, out.Constructors, out.Types = nil, nil, nil, nil
	for _, f := range decl.Fields {
		kept := *f
		kept.Declarators = nil
		private := has(f.Modifiers, "private") && !has(f.Modifiers, "static")
		for _, d := range f.Declarators {
			switch {
			case names[DName(d.Name)] || names[DName(d.Name)+"_"]:
				pending[typeID+"#"+d.Name] = handReason
			case private:
				pending[typeID+"#"+d.Name] = handStateReason
			default:
				kept.Declarators = append(kept.Declarators, d)
			}
		}
		if len(kept.Declarators) > 0 {
			out.Fields = append(out.Fields, &kept)
		}
	}
	for _, m := range decl.Methods {
		if names[DName(m.Name)] {
			pending[typeID+"#"+Signature(m)] = handReason
			continue
		}
		out.Methods = append(out.Methods, m)
	}
	for _, c := range decl.Constructors {
		if names["this"] {
			pending[typeID+"#"+ctorSignature(c)] = handReason
			continue
		}
		out.Constructors = append(out.Constructors, c)
	}
	for _, t := range decl.Types {
		if names[DName(t.Name)] {
			pending[typeID+"."+t.Name] = handReason
			continue
		}
		out.Types = append(out.Types, t)
	}
	return &out, pending
}

// sortedPending is a pending map's keys in order.
func sortedPending(m map[string]string) []string {
	out := make([]string, 0, len(m))
	for k := range m {
		out = append(out, k)
	}
	sort.Strings(out)
	return out
}

// carryUnmarked moves the members a committed region of the batch holds outside any marker, and that Java doesn't
// declare, into its type's hand block, so a re-emit keeps them (P4).
func (p *Porter) carryUnmarked(items map[string]*Item, order []string, filled map[string][]string) {
	for _, t := range order {
		item := items[t]
		if !isFile(item.Place.Path) {
			continue
		}
		for _, r := range mustRegions(p.Repo.Text(item.Place.Path)) {
			if r.Type != t {
				continue
			}
			carried := UnmarkedHandMembers(r.Body, item.Class)
			if len(carried) == 0 {
				continue
			}
			key := HandKey(t)
			if old := filled[key]; len(old) > 0 {
				carried = append(append(append([]string{}, old...), ""), carried...)
			}
			filled[key] = carried
			if p.Log != nil {
				p.Log(fmt.Sprintf("%s: %d line(s) of D-only members outside the markers kept in its port:hand block",
					t, len(carried)))
			}
		}
	}
}
