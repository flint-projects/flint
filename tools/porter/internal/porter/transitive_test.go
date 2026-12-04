// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"reflect"
	"testing"
)

// a LinkedList-like outer type: a private static Node its field names, a private Cursor only another pulled type's
// body names, a private Unused nothing names, and a private enum (never pulled)
func transitiveFixture() (*Universe, *Item) {
	pkg, file := "p", "p/List.java"
	vis := "public"
	u := &Universe{Types: map[string]*TypeEntry{
		"p.List": {Project: "jdk", Tag: "1", T: &ManifestType{ID: "p.List", Package: &pkg, File: &file, Kind: "class",
			Visibility: &vis}},
	}}
	node := &TypeDecl{Kind: "class", Name: "Node", Modifiers: []string{"private", "static"},
		Fields: []*Field{{Type: sp("Object"), Declarators: []Declarator{{Name: "item"}}}},
		Constructors: []*Callable{{Name: "Node", Parameters: []Param{{Name: "item", Type: sp("Object")}},
			Body: sp("{ this.item = item; Cursor c = null; }")}},
		Methods: []*Callable{{Name: "item", Type: sp("Object"), Body: sp("{ return item; }")}}}
	cursor := &TypeDecl{Kind: "class", Name: "Cursor", Modifiers: []string{"private"}}
	unused := &TypeDecl{Kind: "class", Name: "Unused", Modifiers: []string{"private", "static"}}
	kind := &TypeDecl{Kind: "enum", Name: "Kind", Modifiers: []string{"private"}}
	outer := &TypeDecl{Kind: "class", Name: "List", Types: []*TypeDecl{node, cursor, unused, kind},
		Fields:  []*Field{{Type: sp("Node"), Declarators: []Declarator{{Name: "first"}}}},
		Methods: []*Callable{{Name: "size", Type: sp("int"), Body: sp("{ return 0; }")}}}
	return u, &Item{Type: "p.List", Class: outer}
}

// TestNeededNested: a member type the manifests leave out is pulled in when a declaration of its outer type, or of
// another pulled member type, names it; an enum and a member type nothing names are not.
func TestNeededNested(t *testing.T) {
	u, item := transitiveFixture()
	got := neededNested(u, item)
	want := map[string]string{
		"p.List.Node":   "field p.List#first",
		"p.List.Cursor": "the body of p.List.Node#<init>(Object)",
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("neededNested = %v, want %v", got, want)
	}
}

// TestSynthesizeEntry: the synthesized manifest entry lists every member as the manifest generator writes them, in the
// run's own copy of the type map (the loaded one stays shared with clones).
func TestSynthesizeEntry(t *testing.T) {
	u, item := transitiveFixture()
	loaded := u.Types
	synthesizeEntry(u, item, item.Class.Types[0], "p.List.Node")
	e := u.Types["p.List.Node"]
	if e == nil || str(e.T.Visibility) != "private" || e.Project != "jdk" {
		t.Fatalf("entry = %+v", e)
	}
	if _, leaked := loaded["p.List.Node"]; leaked {
		t.Fatal("the loaded type map was written")
	}
	if c := u.Clone(); c.Types["p.List.Node"] != nil {
		t.Fatal("a clone sees a run's synthesized entry")
	}
	var sigs []string
	for _, m := range e.T.Members {
		sigs = append(sigs, m.Kind+" "+str(m.Signature))
	}
	if want := []string{"field item", "constructor <init>(Object)", "method item()"}; !reflect.DeepEqual(sigs, want) {
		t.Fatalf("members = %v, want %v", sigs, want)
	}
}

// TestUnusedPulled: a pulled member type its outer type's text names only in its own declaration, its pending lines
// and port:body regions is left out; one a declared field names stays.
func TestUnusedPulled(t *testing.T) {
	item := &Item{Type: "p.List", Nested: []*Item{
		{Type: "p.List.Node", Class: &TypeDecl{Name: "Node"}, Pulled: true},
		{Type: "p.List.Unused", Class: &TypeDecl{Name: "Unused"}, Pulled: true},
	}}
	nodeText := "private static class Node\n{\n    Object item;\n}"
	unusedText := "private static class Unused\n{\n    // port:pending p.List.Unused#x(): Unused\n}"
	item.nested = map[string]*Derived{"p.List.Node": {Text: nodeText}, "p.List.Unused": {Text: unusedText}}
	d := &Derived{Text: "class List\n{\n    Node first;\n\n    " + nodeText + "\n\n    " + unusedText + "\n\n" +
		"    void f()\n    {\n        // port:body p.List#f()\n        Unused u;\n        // port:end-body\n    }\n" +
		"    // port:pending p.List#g(): calls Unused\n}"}
	if got := unusedPulled(item, d); !reflect.DeepEqual(got, []string{"p.List.Unused"}) {
		t.Fatalf("unusedPulled = %v", got)
	}
}
