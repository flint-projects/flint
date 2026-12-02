// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

// Package body translates OpenJDK method and constructor bodies to D, one statement or expression form at a time.
// Every form carries a rule ID (rules.go, and the "Body forms" section of docs/spring/api-mapping.md); a body that
// uses any form without a rule is refused whole, never guessed at.
package body

import (
	"encoding/json"
	"strings"
)

// Node is one tree-sitter node as the C helper prints it (`flint-port-spring --bodies`): its grammar kind, its
// field name in the parent, its source text (named leaves and literals) and its children. Anonymous tokens have no
// text and no children; their kind is their spelling.
type Node struct {
	K string  `json:"k"`
	F string  `json:"f"`
	X *string `json:"x"`
	C []*Node `json:"c"`
}

// Named reports whether the node is a named grammar node, not an anonymous token.
func (n *Node) Named() bool { return n.X != nil || n.C != nil }

// Text is the node's source text: its own for a leaf or literal, else its tokens, spaced only between words.
func (n *Node) Text() string {
	if n.X != nil {
		return *n.X
	}
	if len(n.C) == 0 {
		return n.K
	}
	var b strings.Builder
	for _, c := range n.C {
		text := c.Text()
		if b.Len() > 0 && text != "" && word(rune(b.String()[b.Len()-1])) && word(rune(text[0])) {
			b.WriteByte(' ')
		}
		b.WriteString(text)
	}
	return b.String()
}

func word(r rune) bool {
	return r == '_' || r == '$' || r >= '0' && r <= '9' || r >= 'a' && r <= 'z' || r >= 'A' && r <= 'Z' || r >= 0x80
}

// Kids are the named children.
func (n *Node) Kids() []*Node {
	var out []*Node
	for _, c := range n.C {
		if c.Named() {
			out = append(out, c)
		}
	}
	return out
}

// Field is the first child with the field name, or nil.
func (n *Node) Field(name string) *Node {
	for _, c := range n.C {
		if c.F == name {
			return c
		}
	}
	return nil
}

// Fields are every child with the field name.
func (n *Node) Fields(name string) []*Node {
	var out []*Node
	for _, c := range n.C {
		if c.F == name {
			out = append(out, c)
		}
	}
	return out
}

// Has reports whether an anonymous token with this spelling is a direct child.
func (n *Node) Has(token string) bool {
	for _, c := range n.C {
		if !c.Named() && c.K == token {
			return true
		}
	}
	return false
}

// Walk visits the node and its descendants depth first; returning false skips a node's children.
func (n *Node) Walk(visit func(*Node) bool) {
	if !visit(n) {
		return
	}
	for _, c := range n.C {
		c.Walk(visit)
	}
}

// Body is one method or constructor body of a Java file, keyed as --describe keys the declaration.
type Body struct {
	Line int    `json:"line"`
	Name string `json:"name"`
	AST  *Node  `json:"ast"`
}

// File is the helper's --bodies output for one file.
type File struct {
	Bodies []Body `json:"bodies"`
}

// Parse reads the helper's --bodies output.
func Parse(raw []byte) (*File, error) {
	var f File
	if err := json.Unmarshal(raw, &f); err != nil {
		return nil, err
	}
	return &f, nil
}

// Find is the body declared at a line under a name, or nil.
func (f *File) Find(line int, name string) *Node {
	if f == nil {
		return nil
	}
	for i := range f.Bodies {
		if f.Bodies[i].Line == line && f.Bodies[i].Name == name {
			return f.Bodies[i].AST
		}
	}
	return nil
}
