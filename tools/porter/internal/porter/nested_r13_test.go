// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

const outerJava = `package org.example;

public class Outer {

    private int size;

    public int getSize() { return this.size; }

    /** A snapshot. */
    public static class Snapshot {
        private final int taken;
        public Snapshot(int taken) { this.taken = taken; }
        public int getTaken() { return this.taken; }
    }

    public interface Listener {
        void changed(Outer outer);
    }

    public class Cursor {
        public int position() { return 0; }
    }

    public enum Mode { FAST, SAFE }

    private static class Hidden { }

    protected static class Rep {
        protected Object readResolve() { return null; }
    }

    public enum Rich { ONE; int value() { return 1; } }

    public interface Entry {
        public interface Attribute { }
    }

    public static final class Plain implements Entry {
        public Attribute first() { return null; }
    }
}
`

const genericBoxJava = `package org.example;

public class Box<T> {

    public static class Entry {
        public Entry() { }
        public int weight() { return 1; }
    }

    public class Handle { }
}
`

// r13Fixture reads Outer and Box with the helper and gives them their emit destinations and nested items.
func r13Fixture(t *testing.T) (*Porter, *Item, *Item) {
	helper := helperPath(t)
	ex := "org.example"
	pub := sp("public")
	nested := func(id, kind string, members ...Member) *TypeEntry {
		m := manifestType(id, kind, ex, nil, members...)
		m.Visibility = pub
		return &TypeEntry{"example", "1", m}
	}
	types := map[string]*TypeEntry{
		ex + ".Outer":          nested(ex+".Outer", "class"),
		ex + ".Outer.Snapshot": nested(ex+".Outer.Snapshot", "class"),
		ex + ".Outer.Listener": nested(ex+".Outer.Listener", "interface"),
		ex + ".Outer.Cursor":   nested(ex+".Outer.Cursor", "class"),
		ex + ".Outer.Mode": nested(ex+".Outer.Mode", "enum", Member{Kind: "constant", Name: "FAST"},
			Member{Kind: "constant", Name: "SAFE"}),
		ex + ".Outer.Rich":            nested(ex+".Outer.Rich", "enum", Member{Kind: "constant", Name: "ONE"}),
		ex + ".Outer.Entry":           nested(ex+".Outer.Entry", "interface"),
		ex + ".Outer.Entry.Attribute": nested(ex+".Outer.Entry.Attribute", "interface"),
		ex + ".Outer.Plain":           nested(ex+".Outer.Plain", "class"),
		ex + ".Outer.Rep":             nested(ex+".Outer.Rep", "class"),
		ex + ".Box":                   nested(ex+".Box", "class"),
		ex + ".Box.Entry":             nested(ex+".Box.Entry", "class"),
		ex + ".Box.Handle":            nested(ex+".Box.Handle", "class"),
	}
	types[ex+".Box"].T.TypeParameters = []string{"T"}
	for _, jdk := range []string{"java.lang.String", "java.lang.Object"} {
		types[jdk] = &TypeEntry{"jdk", "1", manifestType(jdk, "class", "java.lang", nil)}
	}
	u := newFakeUniverse(types, map[string]*Row{}, map[string]*Plan{})
	u.Predict = true
	u.Batch = map[string]bool{ex + ".Outer": true, ex + ".Box": true}
	dir := t.TempDir()
	for name, source := range map[string]string{"Outer": outerJava, "Box": genericBoxJava} {
		path := filepath.Join(dir, name+".java")
		if err := os.WriteFile(path, []byte(source), 0o644); err != nil {
			t.Fatal(err)
		}
		u.Sources[ex+"."+name] = path
	}
	p := &Porter{U: u, Helper: NewHelper(helper)}
	read := func(name string) *Item {
		item, err := p.Read("example", "1", ex+"."+name, "class")
		if err != nil {
			t.Fatal(err)
		}
		item.DefaultPlan = DefaultPlan(item)
		item.Module, item.Symbol = "flint.example."+strings.ToLower(name), "flint.example."+strings.ToLower(name)+"."+name
		item.Scope.SelfRow = &Row{Status: "predicted", D: &item.Symbol, Predicted: true}
		p.NestItems(item)
		for _, n := range item.Descendants() {
			u.Batch[n.Type] = true
		}
		u.Rows[item.Type] = &Row{Status: "predicted", D: &item.Symbol, Predicted: true}
		return item
	}
	return p, read("Outer"), read("Box")
}

// TestR13NestedTypesAreEmittedWithTheirOuterType: a static nested class is a static nested D class, a nested
// interface a nested interface, an inner class a D nested class, a constants-only enum a D enum, each with rows
// under the outer type's symbol; private nested types and enums with methods stay pending.
func TestR13NestedTypesAreEmittedWithTheirOuterType(t *testing.T) {
	p, outer, _ := r13Fixture(t)
	d, err := DeriveTree(outer, p.U, map[string]Facts{}, nil, false, nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	contains(t, d.Text, "    /// A snapshot.\n    static class Snapshot\n    {\n        private int taken;\n")
	contains(t, d.Text, "    interface Listener\n    {\n        void changed(Outer outer);\n    }")
	contains(t, d.Text, "    class Cursor\n    {\n")
	lacks(t, d.Text, "static class Cursor")
	contains(t, d.Text, "    enum Mode\n    {\n        FAST,\n        SAFE,\n    }")
	contains(t, d.Text, "// port:pending org.example.Outer.Hidden: a nested class (R13)")
	contains(t, d.Text, "// port:pending org.example.Outer.Rep: a nested class (R13)\n") // a serialization proxy
	contains(t, d.Text, "// port:pending org.example.Outer.Rich: a nested enum (R13)")
	// a nested type ported by hand (hoisted, with its own rows) is left to its hand port
	p.U.Rows["org.example.Outer.Listener"] = row("flint.example.outer.OuterListener")
	p.NestItems(outer)
	if again, err := DeriveTree(outer, p.U, map[string]Facts{}, nil, false, nil, nil); err != nil {
		t.Fatal(err)
	} else {
		contains(t, again.Text, "// port:pending org.example.Outer.Listener: a nested interface (R13)\n")
		lacks(t, again.Text, "interface Listener")
	}
	delete(p.U.Rows, "org.example.Outer.Listener")
	// a plan may keep them all pending (a leaf whose cap they would raise past the porter's rule)
	p.U.Plans["org.example.Outer"] = &Plan{Kind: sp("class"), Nested: "pending"}
	p.NestItems(outer)
	if len(outer.Nested) != 0 {
		t.Error("the plan's nested: pending emits", len(outer.Nested))
	}
	delete(p.U.Plans, "org.example.Outer")
	p.NestItems(outer)
	// JLS 8.5: Plain inherits Entry's member type Attribute, spelled through the outer types
	contains(t, d.Text, "    static final class Plain : Outer.Entry\n")
	contains(t, d.Text, "        Outer.Entry.Attribute first()\n")
	if got := replayClass(outer.Nested[0]); got != "Outer.Snapshot" {
		t.Error("a nested type's module-level replays call it through its outer type:", got)
	}
	if strings.Index(d.Text, "getSize") > strings.Index(d.Text, "class Snapshot") {
		t.Error("nested types keep Java's member order")
	}
	for element, symbol := range map[string]string{
		"org.example.Outer":                         "flint.example.outer.Outer",
		"org.example.Outer#getSize()":               "flint.example.outer.Outer.getSize",
		"org.example.Outer.Snapshot":                "flint.example.outer.Outer.Snapshot",
		"org.example.Outer.Snapshot#<init>(int)":    "flint.example.outer.Outer.Snapshot.this",
		"org.example.Outer.Snapshot#getTaken()":     "flint.example.outer.Outer.Snapshot.getTaken",
		"org.example.Outer.Listener":                "flint.example.outer.Outer.Listener",
		"org.example.Outer.Listener#changed(Outer)": "flint.example.outer.Outer.Listener.changed",
		"org.example.Outer.Cursor":                  "flint.example.outer.Outer.Cursor",
		"org.example.Outer.Cursor#position()":       "flint.example.outer.Outer.Cursor.position",
		"org.example.Outer.Mode":                    "flint.example.outer.Outer.Mode",
		"org.example.Outer.Mode#FAST":               "flint.example.outer.Outer.Mode.FAST",
	} {
		if _, ok := d.Rows[element]; !ok {
			t.Errorf("no row for %s", element)
		}
		if got := d.SymbolOf(outer.Symbol, outer.Type, element); got != symbol {
			t.Errorf("%s: %s, want %s", element, got, symbol)
		}
	}
	if r := d.Rows["org.example.Outer.Mode"]; r.Status != "ported" {
		t.Error(r)
	}
	if row := MappedRow(p.U, "org.example.Outer.Snapshot"); row == nil || row.DName() != "flint.example.outer.Outer.Snapshot" {
		t.Error("a nested type of the batch is predicted through its outer type:", row)
	}
	compileR13(t, d.Text+`

void use() @safe
{
    auto s = new Outer.Snapshot(3);
    assert(s.getTaken() == 3);
    Outer.Mode m = Outer.Mode.SAFE;
    auto o = new Outer;
    auto c = o.new Cursor;
}
`)
}

// TestR13NestedTypesOfAGenericTypeAreHoisted: a generic type's static nested class goes to module level as
// <Outer><Name>, aliased back in the template, and its row cites R13; an inner class of a generic type stays pending.
func TestR13NestedTypesOfAGenericTypeAreHoisted(t *testing.T) {
	p, _, box := r13Fixture(t)
	d, err := DeriveTree(box, p.U, map[string]Facts{}, nil, false, nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	contains(t, d.Text, "class Box(T)\n{\n    alias Entry = BoxEntry;\n")
	contains(t, d.Text, "\n}\n\nclass BoxEntry\n{\n")
	contains(t, d.Text, "// port:pending org.example.Box.Handle: a nested class (R13)")
	if r := d.Rows["org.example.Box.Entry"]; r.Status != "adapted" || strings.Join(r.Rules, ",") != "R13" {
		t.Error(r)
	}
	if got := d.SymbolOf(box.Symbol, box.Type, "org.example.Box.Entry#weight()"); got != "flint.example.box.BoxEntry.weight" {
		t.Error(got)
	}
	if row := MappedRow(p.U, "org.example.Box.Entry"); row == nil || row.DName() != "flint.example.box.BoxEntry" {
		t.Error(row)
	}
	compileR13(t, d.Text+"\n\nvoid use() @safe\n{\n    auto e = new Box!int.Entry;\n    assert(e.weight() == 1);\n}\n")
}

// TestR13CompileErrorsInANestedTypeDropOnlyIt: the compile check's lines inside a nested declaration name the nested
// type; a dropped nested type is pending with the reason, the outer type still derives, and the gate's regeneration
// reads the drop back from the committed pending line.
func TestR13CompileErrorsInANestedTypeDropOnlyIt(t *testing.T) {
	p, outer, _ := r13Fixture(t)
	d, err := DeriveTree(outer, p.U, map[string]Facts{}, nil, false, nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	text := "// head\n" + d.Text + "\n"
	lines := strings.Split(text, "\n")
	at := 0
	for i, l := range lines {
		if strings.Contains(l, "int getTaken()") {
			at = i + 1
		}
	}
	spans := nestedSpans(text, 0, len(lines), d)
	if got := innermostNested(spans, at); got != "org.example.Outer.Snapshot" {
		t.Fatal(got, spans)
	}
	dropped := map[string]string{"org.example.Outer.Snapshot": "does not compile (dmd): Error: boom"}
	again, err := DeriveTree(outer, p.U, map[string]Facts{}, nil, false, dropped, nil)
	if err != nil {
		t.Fatal(err)
	}
	line := "// port:pending org.example.Outer.Snapshot: a nested class (R13): does not compile (dmd): Error: boom"
	contains(t, again.Text, line)
	lacks(t, again.Text, "class Snapshot")
	if got := CommittedNestedDrops("    " + line + "\n"); got["org.example.Outer.Snapshot"] != dropped["org.example.Outer.Snapshot"] {
		t.Error(got)
	}
}

func compileR13(t *testing.T, source string) {
	t.Helper()
	var compilers []string
	for _, c := range Compilers {
		if _, err := exec.LookPath(c); err == nil {
			compilers = append(compilers, c)
		}
	}
	if len(compilers) == 0 {
		t.Skip("no D compiler on PATH")
	}
	dir := t.TempDir()
	path := filepath.Join(dir, "r13_probe.d")
	if err := os.WriteFile(path, []byte("module r13_probe;\n@safe:\n"+source), 0o644); err != nil {
		t.Fatal(err)
	}
	for _, c := range compilers {
		build := exec.Command(c, "-preview=dip1000", "-o-", "-c", path)
		build.Dir = dir
		if out, err := build.CombinedOutput(); err != nil {
			t.Fatalf("%s: %v\n%s\n%s", c, err, out, source)
		}
	}
}
