// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"fmt"
	"os"
	"reflect"
	"sort"
	"strings"
	"testing"
)

func TestClassMembersNameEveryKindOfMember(t *testing.T) {
	body := `
    /// The descriptor.
    private int fd_ = -1;
    private Closeable[] otherParents_;
    enum int LIMIT = 3;
    enum Mode { a, b }
    alias Handle = int;
    mixin JavaObject;
    mixin template Defaults() { void f() {} }
    this(int fd) pure nothrow @nogc { fd_ = fd; }
    ~this() nothrow @nogc { }
    @disable this(this);
    package(flint.java.io) void attach(Closeable c) { synchronized (this) { } }
    static FileDescriptor in_() pure nothrow { return new FileDescriptor(0); }
    T convert(T)(T x) { return x; }
    pragma(inline, true) bool valid() const { return fd_ != -1; }
    auto hook = () { return 1; };
    static class Holder { int x; }
    unittest { }
`
	var names []string
	for _, m := range classMembers(body) {
		names = append(names, m.name)
	}
	want := []string{"fd_", "otherParents_", "LIMIT", "Mode", "Handle", "", "Defaults", "this", "~this", "this",
		"attach", "in_", "convert", "valid", "hook", "Holder", "unittest"}
	if !reflect.DeepEqual(names, want) {
		t.Fatalf("got  %q\nwant %q", names, want)
	}
	if spans := classMembers(body); !strings.Contains(body[spans[0].start:spans[0].end], "/// The descriptor.") {
		t.Error("a member keeps its doc comment")
	}
}

func TestHandBlocksAreReadBackAsWritten(t *testing.T) {
	text := "class C\n{\n    int f() { return 1; }\n\n    // port:hand p.C\n    private int engine_;\n\n" +
		"    void hook()\n    {\n        engine_++;\n    }\n    // port:end-hand\n}\n"
	got := HandBlocks(text)[HandKey("p.C")]
	want := []string{"private int engine_;", "", "void hook()", "{", "    engine_++;", "}"}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("%q", got)
	}
	if filled, _ := WrittenBodies(text); !reflect.DeepEqual(filled[HandKey("p.C")], want) {
		t.Error("a hand block is a written body of its module")
	}
}

// TestAHandBlockIsKeptAndTakesThePlaceOfJavasMembers: Derive writes the block into the body; a Java member it
// declares and Java's private instance state are not generated (pending, with the reason); deriving again from the
// written text gives the same text; members a lane added outside the markers move into the block.
func TestAHandBlockIsKeptAndTakesThePlaceOfJavasMembers(t *testing.T) {
	p, outer, _ := r13Fixture(t)
	block := []string{"private long engine_;", "", "/// The engine's size.", "int getSize() const", "{",
		"    return cast(int) engine_;", "}", "", "package void hook()", "{", "}"}
	filled := map[string][]string{HandKey(outer.Type): block}
	d, err := DeriveTree(outer, p.U, map[string]Facts{}, filled, false, nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	contains(t, d.Text, "    // port:hand org.example.Outer\n    private long engine_;\n\n    /// The engine's size.\n"+
		"    int getSize() const\n    {\n        return cast(int) engine_;\n    }\n\n    package void hook()\n    {\n"+
		"    }\n    // port:end-hand\n")
	lacks(t, d.Text, "// port:pending org.example.Outer#getSize()") // the block declares it: not pending either
	lacks(t, d.Text, "private int size;")
	if _, ok := d.Rows["org.example.Outer#getSize()"]; ok {
		t.Error("a hand member keeps its hand row")
	}
	written, _ := WrittenBodies(d.Text)
	again, err := DeriveTree(outer, p.U, map[string]Facts{}, written, false, nil, nil)
	if err != nil || again.Text != d.Text {
		t.Fatalf("the hand block does not regenerate as written: %v\n%s", err, FirstDifference(d.Text, again.Text))
	}
	// a lane's member outside the markers, in a region without a block: carried into one
	plain, err := DeriveTree(outer, p.U, map[string]Facts{}, nil, false, nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	edited := strings.Replace(plain.Text, "    int getSize()\n", "    /// Engine hook.\n    void flush() @nogc\n    {\n"+
		"    }\n\n    int getSize()\n", 1)
	carried := UnmarkedHandMembers(edited, outer.Class)
	if got := strings.Join(carried, "\n"); got != "/// Engine hook.\nvoid flush() @nogc\n{\n}" {
		t.Fatalf("carried %q", got)
	}
	if n := UnmarkedHandMembers(plain.Text, outer.Class); len(n) != 0 {
		t.Error("generated members are carried:", n)
	}
	compileR13(t, d.Text)
}

func TestJavaNamesCoverWhatTheSkeletonGenerates(t *testing.T) {
	decl := &TypeDecl{Fields: []*Field{{Declarators: []Declarator{{Name: "name"}, {Name: "in"}}}},
		Methods: []*Callable{{Name: "getName"}}, Types: []*TypeDecl{{Name: "Entry"}}}
	var got []string
	for n := range javaNames(decl) {
		got = append(got, n)
	}
	sort.Strings(got)
	if want := "Defaults Entry getName in_ in__ name name_ this"; strings.Join(got, " ") != want {
		t.Error(got)
	}
}

func TestAHandBlockIsOutsideTheRegionDigest(t *testing.T) {
	a := "class C\n{\n    // port:hand p.C\n    void hook() { }\n    // port:end-hand\n}\n"
	b := "class C\n{\n    // port:hand p.C\n    void hook() { x(); }\n    int more;\n    // port:end-hand\n}\n"
	if DigestText(a) != DigestText(b) || DigestText(a) == DigestText("class C\n{\n    int y;\n}\n") {
		t.Error("a hand block's lines are the lane's, like a port:body region's")
	}
}

// TestAdoptionKeepsTheHandHeaderAndBody: adoption compares the generated header with the hand one (attributes and
// doc comments aside) and turns the hand body into the block, one indentation level less.
func TestAdoptionKeepsTheHandHeaderAndBody(t *testing.T) {
	hand := "@safe final class FileDescriptor : Closeable\n{\n\n    private int fd_ = -1;\n\n    void sync()\n    {\n" +
		"        flush();\n    }\n\n}"
	if got := declarationHead(hand); got != "@ safe final class FileDescriptor : Closeable" {
		t.Error(got)
	}
	if declarationHead("/// Doc.\nfinal class FileDescriptor\n{\n}") != "final class FileDescriptor" {
		t.Error("a doc comment is not part of the header")
	}
	body := hand[strings.Index(hand, "{")+1 : strings.LastIndex(hand, "}")]
	if got := strings.Join(handBlockOf(body), "|"); got != "private int fd_ = -1;||void sync()|{|    flush();|}" {
		t.Error(got)
	}
}

// TestPlanInterfacesReplaceJavasBaseList: a port plan's "interfaces" is the D design's list (Clock without the
// unported InstantSource); absent keeps Java's.
func TestPlanInterfacesReplaceJavasBaseList(t *testing.T) {
	p, outer, _ := r13Fixture(t)
	none := []string{}
	p.U.Plans["org.example.Outer.Plain"] = &Plan{Kind: sp("final class"), Interfaces: &none}
	d, err := DeriveTree(outer, p.U, map[string]Facts{}, nil, false, nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	contains(t, d.Text, "    static final class Plain\n    {\n")
	delete(p.U.Plans, "org.example.Outer.Plain")
	if d, err = DeriveTree(outer, p.U, map[string]Facts{}, nil, false, nil, nil); err != nil {
		t.Fatal(err)
	}
	contains(t, d.Text, "    static final class Plain : Outer.Entry\n")
}

func TestNestedCulpritsAreFoundByLine(t *testing.T) {
	p, outer, _ := r13Fixture(t)
	d, err := DeriveTree(outer, p.U, map[string]Facts{}, nil, false, nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	at := 0
	for i, l := range strings.Split(d.Text, "\n") {
		if strings.Contains(l, "int position()") {
			at = i + 1
		}
	}
	diagnostics := fmt.Sprintf("/tmp/x/flint/example/outer.d(%d): Error: boom\n/tmp/x/other.d(3): Error: elsewhere", at)
	if got := nestedCulprits(diagnostics, d.Text, d); len(got) != 1 || got["org.example.Outer.Cursor"] != "Error: boom" {
		t.Error(got)
	}
}

const rulesJava = `package org.example;

public class Rules extends Base {
    private Tables tables;
    private int strength;
    public int getStrength() { return this.strength; }
}
`

// TestAHandDesignedStateLeavesUnresolvablePrivateFieldsPending: Java's package-private RBCollationTables has no
// pinned type, so RuleBasedCollator's private `tables` field refused the whole type; with the plan's "state":
// "hand" (E2 keeps the tables in the collation engine), the field is pending and the API derives.
func TestAHandDesignedStateLeavesUnresolvablePrivateFieldsPending(t *testing.T) {
	helper := helperPath(t)
	ex := "org.example"
	types := map[string]*TypeEntry{
		ex + ".Rules": {"example", "1", manifestType(ex+".Rules", "class", ex, []string{"Base"})},
		ex + ".Base":  {"example", "1", manifestType(ex+".Base", "class", ex, nil)},
	}
	rows := map[string]*Row{ex + ".Base": row("flint.example.base.Base")}
	u := newFakeUniverse(types, rows, map[string]*Plan{ex + ".Rules": kindPlan("class")})
	path := t.TempDir() + "/Rules.java"
	if err := os.WriteFile(path, []byte(rulesJava), 0o644); err != nil {
		t.Fatal(err)
	}
	u.Sources[ex+".Rules"] = path
	p := &Porter{U: u, Helper: NewHelper(helper)}
	item, err := p.Read("example", "1", ex+".Rules", "class")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := Derive(item, u, Facts{}, nil, false); err == nil || !strings.Contains(err.Error(), "Tables") {
		t.Fatal("an unresolvable private field refuses the type without a plan:", err)
	}
	u.Plans[ex+".Rules"].State = "hand"
	d, err := Derive(item, u, Facts{}, nil, false)
	if err != nil {
		t.Fatal(err)
	}
	contains(t, d.Text, "class Rules : Base\n")
	contains(t, d.Text, "    private int strength;\n")
	contains(t, d.Text, "// port:pending org.example.Rules#tables: type Tables does not resolve to a pinned type")
	if _, ok := d.Rows[ex+".Rules#getStrength()"]; !ok {
		t.Error("the API derives")
	}
}
