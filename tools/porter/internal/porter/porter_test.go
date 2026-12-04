// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

// The key cases of tools/port-spring/tests/test_skeletons.py, test_jdk_mode.py and test_accessors.py, run against
// the Go port. Tests that parse Java need the C helper: FLINT_PORT_SPRING_HELPER, or
// .flint/port-spring/flint-port-spring in the checkout.

import (
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"regexp"
	"strings"
	"testing"

	"flint/tools/porter/internal/py"
)

func repoRoot(t *testing.T) string {
	dir, err := filepath.Abs(".")
	if err != nil {
		t.Fatal(err)
	}
	for d := dir; filepath.Dir(d) != d; d = filepath.Dir(d) {
		if _, err := os.Stat(filepath.Join(d, "api", "upstreams.json")); err == nil {
			return d
		}
	}
	t.Fatal("no checkout above " + dir)
	return ""
}

func helperPath(t *testing.T) string {
	path := os.Getenv("FLINT_PORT_SPRING_HELPER")
	if path == "" {
		path = filepath.Join(repoRoot(t), ".flint", "port-spring", "flint-port-spring")
	}
	if _, err := os.Stat(path); err != nil {
		t.Skip("no C helper at " + path + " (set FLINT_PORT_SPRING_HELPER)")
	}
	return path
}

func sp(s string) *string { return &s }

func manifestType(id, kind, pkg string, extends []string, members ...Member) *ManifestType {
	return &ManifestType{ID: id, Kind: kind, Package: sp(pkg), Extends: extends, Members: members}
}

func newFakeUniverse(types map[string]*TypeEntry, rows map[string]*Row, plans map[string]*Plan) *Universe {
	u := &Universe{Types: types, Rows: rows, Plans: plans, BySimple: map[string][]string{},
		Classifiers: map[string]*Classifier{}, Sources: map[string]string{}}
	for id := range types {
		u.BySimple[lastPart(id)] = append(u.BySimple[lastPart(id)], id)
	}
	for id := range rows {
		u.RowOrder = append(u.RowOrder, id)
	}
	return u
}

func row(d string) *Row { return &Row{Status: "ported", D: sp(d)} }

func kindPlan(kind string) *Plan { return &Plan{Kind: sp(kind)} }

// ---- skeletons ----

const counterJava = `package org.springframework.example;

import java.util.List;
import org.jspecify.annotations.Nullable;

/**
 * Counts things for {@link Marker} users.
 */
public abstract class Counter implements Marker {

    /** The default step. */
    public static final int STEP = 2;

    private static final long serialVersionUID = 1L;

    private static final int HIDDEN = 3;

    protected final String name;

    private int count;

    private @Nullable String label;

    /** Create a counter. */
    public Counter(String name) { this.name = name; }

    public Counter(String name, int start) { this(name); this.count = Math.max(start, 0); }

    public int getCount() { return this.count; }

    public void setLabel(@Nullable String label) { this.label = label; }

    /**
     * Add the step.
     * @return the new count
     */
    public int increment() throws IllegalStateException { this.count += STEP; return this.count; }

    protected abstract void reset(List<String> reasons);

    public static Counter of(String name) { return new Counter(name); }

    public <T> T convert(Class<T> type) { return null; }

    public void log(String... parts) { }

    @Override
    public boolean equals(Object other) { return this == other; }

    @Override
    public int hashCode() { return this.count; }

    @Override
    public String toString() { return this.name; }

    public static class Snapshot { }
}
`

const markerJava = `package org.springframework.example;

import org.jspecify.annotations.Nullable;

public interface Marker {

    int LIMIT = 10;

    String getName();

    default @Nullable String describe() { return getName(); }

    static Marker none() { return null; }
}
`

const failureJava = `package org.springframework.example;

import org.jspecify.annotations.Nullable;

public class CountFailure extends RuntimeException {

    private final int count;

    public CountFailure(@Nullable String msg, int count) { super(msg); this.count = count; }

    public CountFailure(int count) { super("count " + count); this.count = count; }

    public int getCount() { return this.count; }
}
`

var runtimeException = [][]string{{"string msg", "string file = __FILE__", "ulong line = cast(ulong)__LINE__",
	"Throwable nextInChain = null"}}

const runtimeExceptionD = `
class RuntimeException : Exception
{
    this(string msg, string file = __FILE__, size_t line = __LINE__, Throwable nextInChain = null) pure nothrow
    {
        super(msg, file, line, nextInChain);
    }
}
`

type skeletonFixture struct {
	u     *Universe
	items map[string]*Item
}

func newSkeletonFixture(t *testing.T) *skeletonFixture {
	helper := helperPath(t)
	ex := "org.springframework.example"
	types := map[string]*TypeEntry{
		ex + ".Marker": {"example", "1", manifestType(ex+".Marker", "interface", ex, nil,
			Member{Kind: "method", Name: "describe", Signature: sp("describe()"), Modifiers: []string{"default"}})},
		ex + ".Counter":      {"example", "1", manifestType(ex+".Counter", "class", ex, nil)},
		ex + ".CountFailure": {"example", "1", manifestType(ex+".CountFailure", "class", ex, []string{"RuntimeException"})},
	}
	for _, jdk := range [][2]string{{"java.lang.String", ""}, {"java.lang.Object", ""}, {"java.util.List", ""},
		{"java.lang.Class", ""}, {"java.lang.Math", ""}, {"java.lang.Throwable", ""},
		{"java.lang.Exception", "Throwable"}, {"java.lang.RuntimeException", "Exception"},
		{"java.lang.IllegalStateException", "RuntimeException"}} {
		var extends []string
		if jdk[1] != "" {
			extends = []string{jdk[1]}
		}
		types[jdk[0]] = &TypeEntry{"jdk", "1", manifestType(jdk[0], "class", headPart(jdk[0]), extends)}
	}
	rows := map[string]*Row{}
	for _, n := range []string{"Marker", "Counter", "CountFailure"} {
		rows[ex+"."+n] = row("flint.example." + n)
	}
	rows["java.lang.RuntimeException"] = row("flint.java.lang.RuntimeException")
	plans := map[string]*Plan{ex + ".Counter": kindPlan("abstract class"), ex + ".Marker": kindPlan("interface"),
		ex + ".CountFailure": kindPlan("class")}
	u := newFakeUniverse(types, rows, plans)
	dir := t.TempDir()
	for name, source := range map[string]string{"Counter": counterJava, "Marker": markerJava, "CountFailure": failureJava} {
		path := filepath.Join(dir, name+".java")
		if err := os.WriteFile(path, []byte(source), 0o644); err != nil {
			t.Fatal(err)
		}
		u.Sources[ex+"."+name] = path
	}
	p := &Porter{U: u, Helper: NewHelper(helper)}
	f := &skeletonFixture{u: u, items: map[string]*Item{}}
	for _, name := range []string{"Counter", "Marker", "CountFailure"} {
		kind := "class"
		if name == "Marker" {
			kind = "interface"
		}
		item, err := p.Read("example", "1", ex+"."+name, kind)
		if err != nil {
			t.Fatal(err)
		}
		f.items[name] = item
	}
	return f
}

func (f *skeletonFixture) derive(t *testing.T, name string, facts Facts, filled map[string][]string, strip bool) *Derived {
	t.Helper()
	d, err := Derive(f.items[name], f.u, facts, filled, strip)
	if err != nil {
		t.Fatal(err)
	}
	return d
}

func contains(t *testing.T, text, want string) {
	t.Helper()
	if !strings.Contains(text, want) {
		t.Errorf("missing %q in:\n%s", want, text)
	}
}

func lacks(t *testing.T, text, unwanted string) {
	t.Helper()
	if strings.Contains(text, unwanted) {
		t.Errorf("unexpected %q in:\n%s", unwanted, text)
	}
}

func TestSkeletonClassDeclarationsAndDdoc(t *testing.T) {
	f := newSkeletonFixture(t)
	d := f.derive(t, "Counter", Facts{}, nil, false)
	if !strings.HasPrefix(d.Text, "/// Counts things for `Marker` users.\nabstract class Counter : Marker\n{\n") {
		t.Error(d.Text)
	}
	contains(t, d.Text, "    mixin Marker.Defaults;\n\n    mixin JavaObject;\n")
	contains(t, d.Text, "    /// The default step.\n    enum int STEP = 2;\n")
	lacks(t, d.Text, "serialVersionUID")
	contains(t, d.Text, "    private enum int HIDDEN = 3;\n")
	if _, ok := d.Rows["org.springframework.example.Counter#HIDDEN"]; ok {
		t.Error("a private constant takes no row")
	}
	contains(t, d.Text, "    private string name_;\n    private int count;\n    private Nullable!string label;")
	contains(t, d.Text, "    protected final string name() => name_;")
	if got := d.Rows["org.springframework.example.Counter#name"]; !reflect.DeepEqual(got, RowStatus{"adapted", []string{"R24"}}) {
		t.Error(got)
	}
}

func TestSkeletonBodies(t *testing.T) {
	f := newSkeletonFixture(t)
	d := f.derive(t, "Counter", Facts{}, nil, false)
	contains(t, d.Text, "    /// Create a counter.\n    this(string name)\n    {\n        this.name_ = name;\n    }")
	contains(t, d.Text, "    int getCount()\n    {\n        return this.count;\n    }")
	contains(t, d.Text, "    void setLabel(Nullable!string label)\n    {\n        this.label = label;\n    }")
	if d.IsBody("org.springframework.example.Counter#getCount()") {
		t.Error("a mechanical body is not open")
	}
	element := "org.springframework.example.Counter#increment()"
	contains(t, d.Text, "    /// Add the step.\n    int increment()\n    {\n        // port:body "+element+"\n"+
		`        assert(0, "port:body `+element+`");`+"\n        // port:end-body\n    }")
	if !d.IsBody("org.springframework.example.Counter#<init>(String,int)") {
		t.Error("a computing constructor keeps a marked body")
	}
	contains(t, d.Text, "    static Counter of(string name)\n")
	contains(t, d.Text, "    protected abstract void reset(List!(string) reasons);")
	// R11 keeps the Java names.
	contains(t, d.Text, "    bool equals(Object other)\n")
	contains(t, d.Text, "    int hashCode()\n")
	contains(t, d.Text, "    override string toString()\n")
	if got := d.Rows["org.springframework.example.Counter#hashCode()"]; !reflect.DeepEqual(got, RowStatus{"adapted", []string{"R11"}}) {
		t.Error(got)
	}
}

func TestSkeletonMethodAttributesComeFromThePlan(t *testing.T) {
	f := newSkeletonFixture(t)
	plan := f.u.Plans["org.springframework.example.Counter"]
	plan.Methods = map[string][]string{"increment()": {"pure", "nothrow", "@nogc"}, "reset(List)": {"const"}}
	defer func() { plan.Methods = nil }()
	d := f.derive(t, "Counter", Facts{}, nil, false)
	contains(t, d.Text, "    int increment() pure nothrow @nogc\n    {")
	contains(t, d.Text, "    protected abstract void reset(List!(string) reasons) const;")
	contains(t, d.Text, "    static Counter of(string name)\n")
}

func TestSkeletonPendingMembers(t *testing.T) {
	f := newSkeletonFixture(t)
	d := f.derive(t, "Counter", Facts{}, nil, false)
	for element, reason := range map[string]string{
		"org.springframework.example.Counter#convert(Class)": "a generic virtual method (R27: D templates are not virtual)",
		"org.springframework.example.Counter#log(String...)": "varargs (R7)",
		"org.springframework.example.Counter.Snapshot":       "a nested class (R13)",
	} {
		if d.Pending[element] != reason {
			t.Errorf("%s: %q", element, d.Pending[element])
		}
	}
	contains(t, d.Text, "    // port:pending org.springframework.example.Counter#log(String...): varargs (R7)")
	if _, ok := d.Rows["org.springframework.example.Counter#log(String...)"]; ok {
		t.Error("a pending member has no row")
	}
}

func TestSkeletonInterfaceDefaultsFollowR3(t *testing.T) {
	f := newSkeletonFixture(t)
	d := f.derive(t, "Marker", Facts{}, nil, false)
	contains(t, d.Text, "interface Marker\n{\n    enum int LIMIT = 10;\n\n    string getName();\n\n"+
		"    Nullable!string describe();\n\n    static Marker none()\n")
	contains(t, d.Text, "    mixin template Defaults()\n    {\n        Nullable!string describe()\n        {\n"+
		"            // port:body org.springframework.example.Marker#describe()\n")
	if got := d.Rows["org.springframework.example.Marker#describe()"]; !reflect.DeepEqual(got, RowStatus{"adapted", []string{"R3", "R5"}}) {
		t.Error(got)
	}
	counter := f.derive(t, "Counter", Facts{DDefaults: map[string]bool{}}, nil, false)
	lacks(t, counter.Text, "Marker.Defaults") // a landed D interface without Defaults isn't mixed in
}

func TestSkeletonThrowablesFollowR8AndR26(t *testing.T) {
	f := newSkeletonFixture(t)
	if _, err := Derive(f.items["CountFailure"], f.u, Facts{}, nil, false); err == nil ||
		!strings.Contains(err.Error(), "D base constructors are unknown") {
		t.Fatal(err)
	}
	d := f.derive(t, "CountFailure", Facts{Overloads: runtimeException}, nil, false)
	contains(t, d.Text, "    this(string msg, int count, string file = __FILE__, size_t line = __LINE__) pure nothrow\n"+
		"    {\n        super(msg, file, line);\n        this.count = count;\n    }")
	if got := d.Rows["org.springframework.example.CountFailure#<init>(String,int)"]; !reflect.DeepEqual(got, RowStatus{"adapted", []string{"R26"}}) {
		t.Error(got)
	}
	contains(t, d.Text, "    this(int count, string file = __FILE__, size_t line = __LINE__) pure nothrow\n    {\n"+
		"        // port:body org.springframework.example.CountFailure#<init>(int)\n")
}

func TestSkeletonUnsupportedTypesAreRejected(t *testing.T) {
	f := newSkeletonFixture(t)
	plan := f.u.Plans["org.springframework.example.Counter"]
	plan.Storage = sp("templated")
	defer func() { plan.Storage = nil }()
	if _, err := Derive(f.items["Counter"], f.u, Facts{}, nil, false); err == nil || err.Error() != "templated storage" {
		t.Fatal(err)
	}
}

func TestSkeletonWrittenBodiesAndStripPending(t *testing.T) {
	f := newSkeletonFixture(t)
	increment := "org.springframework.example.Counter#increment()"
	filled := map[string][]string{increment: {"this.count += STEP;", "", "return this.count;"}}
	d := f.derive(t, "Counter", Facts{}, filled, false)
	contains(t, d.Text, "    int increment()\n    {\n        // port:body "+increment+"\n        this.count += STEP;\n\n"+
		"        return this.count;\n        // port:end-body\n    }")
	if d.IsBody(increment) || !d.IsBody("org.springframework.example.Counter#<init>(String,int)") {
		t.Error(d.Bodies)
	}
	stripped := f.derive(t, "Counter", Facts{}, filled, true)
	if len(stripped.Bodies) != 0 {
		t.Error(stripped.Bodies)
	}
	lacks(t, stripped.Text, "assert(0")
	contains(t, stripped.Text, "// port:body "+increment)
	if stripped.Pending["org.springframework.example.Counter#of(String)"] != Stripped {
		t.Error(stripped.Pending)
	}
	if _, ok := stripped.Rows["org.springframework.example.Counter#of(String)"]; ok {
		t.Error("a stripped member keeps its row deferred")
	}
	contains(t, stripped.Text, "    this(string name)\n")
	lacks(t, stripped.Text, "@disable this();")
	marker := f.derive(t, "Marker", Facts{}, nil, true)
	lacks(t, strings.Split(marker.Text, "// port:pending")[0], "describe()")
	lacks(t, marker.Text, "mixin template Defaults")
	failure := f.derive(t, "CountFailure", Facts{Overloads: [][]string{{"int a", "int b"}}}, nil, true)
	contains(t, failure.Text, "    @disable this();")
}

func TestSkeletonCompilesAndAMarkedBodyFailsLoudly(t *testing.T) {
	f := newSkeletonFixture(t)
	var compilers []string
	for _, c := range Compilers {
		if _, err := exec.LookPath(c); err == nil {
			compilers = append(compilers, c)
		}
	}
	if len(compilers) == 0 {
		t.Skip("no D compiler on PATH")
	}
	marker := f.derive(t, "Marker", Facts{}, nil, false).Text
	failure := f.derive(t, "CountFailure", Facts{Overloads: runtimeException}, nil, false).Text
	source := "module skeleton_probe;\n@safe:\nimport std.typecons : Nullable;\n" + runtimeExceptionD + marker + "\n\n" +
		failure + `

class Named : Marker
{
    string getName() { return "n"; }
    mixin Marker.Defaults;
}

void main() @system
{
    import core.exception : AssertError;
    auto failure = new CountFailure("m", 3);
    assert(failure.getCount() == 3 && failure.msg == "m");
    try
    {
        (new Named).describe();
        assert(false, "a marked body returned");
    }
    catch (AssertError e)
        assert(e.msg == "port:body org.springframework.example.Marker#describe()", e.msg);
}
`
	dir := t.TempDir()
	path := filepath.Join(dir, "skeleton_probe.d")
	if err := os.WriteFile(path, []byte(source), 0o644); err != nil {
		t.Fatal(err)
	}
	for _, c := range compilers {
		binary := filepath.Join(dir, "probe_"+c)
		build := exec.Command(c, "-preview=dip1000", "-of="+binary, path)
		build.Dir = dir
		if out, err := build.CombinedOutput(); err != nil {
			t.Fatalf("%s: %v\n%s", c, err, out)
		}
		if out, err := exec.Command(binary).CombinedOutput(); err != nil {
			t.Fatalf("%s: %v\n%s", c, err, out)
		}
	}
}

func TestImportsNameTheMappedTypesTheModuleLacks(t *testing.T) {
	module := "module flint.other;\nimport flint.java.util : List;\n"
	used := newUsed()
	used.Set("Marker", "flint.example.Marker")
	text := WithImports("class A : Marker { mixin JavaObject; Nullable!string x; }", module, used)
	want := "import flint.example : Marker;\nimport flint.java.lang.javaobject : JavaObject;\nimport std.typecons : Nullable;\n"
	if got := strings.Split(text, "class")[0]; got != want {
		t.Errorf("%q", got)
	}
	if same := WithImports("class A : Marker {}", "module flint.example;\n", used); same != "class A : Marker {}" {
		t.Errorf("%q", same)
	}
	local := "module flint.other;\n\nclass B\n{\n    void f()\n    {\n        import flint.java.nio.charset : Charset;\n    }\n}\n"
	charset := newUsed()
	charset.Set("Charset", "flint.java.nio.charset.Charset")
	if got := strings.Split(WithImports("class A { Charset x; }", local, charset), "class")[0]; got != "import flint.java.nio.charset : Charset;\n" {
		t.Errorf("%q", got)
	}
}

func TestWrittenBodiesAndPlaceholders(t *testing.T) {
	text := "class A\n{\n    void f()\n    {\n        // port:body x.A#f()\n        g();\n\n        h();\n" +
		"        // port:end-body\n    }\n    void k()\n    {\n        // port:body x.A#k()\n" +
		"        assert(0, \"port:body x.A#k()\");\n        // port:end-body\n    }\n}\n"
	filled, open := WrittenBodies(text)
	if !reflect.DeepEqual(filled, map[string][]string{"x.A#f()": {"g();", "", "h();"}}) ||
		!reflect.DeepEqual(open, map[string]bool{"x.A#k()": true}) {
		t.Error(filled, open)
	}
	if got := Placeholders(text); !reflect.DeepEqual(got, []string{"x.A#k()"}) {
		t.Error(got)
	}
}

func TestRegionsCarryADigestTheGateAccepts(t *testing.T) {
	f := newSkeletonFixture(t)
	d := f.derive(t, "Marker", Facts{}, nil, false)
	region := RegionOf(f.items["Marker"], d)
	if !strings.HasPrefix(region, "// port:generated port-skeleton/1 example@1 org.springframework.example.Marker sha256:") {
		t.Fatal(region)
	}
	regions, err := Regions(region)
	if err != nil || len(regions) != 1 {
		t.Fatal(err, regions)
	}
	r := regions[0]
	if Sha256(DigestText(r.Body)) != r.Hex || r.Version != "port-skeleton/1" || r.Upstream != "example@1" ||
		r.Type != "org.springframework.example.Marker" {
		t.Error(r)
	}
}

func TestMergingIntoAHandModule(t *testing.T) {
	old := "module flint.example;\n\nimport flint.java.util : List;\n\n@safe:\n\nclass Hand {}\n\n" +
		"// port:generated port-skeleton/1 example@1 x.A sha256:00\nclass A {}\n// port:end\n\nvoid tail() {}\n"
	newA := "// port:generated port-skeleton/1 example@1 x.A sha256:11\nclass A { int f; }\n// port:end\n"
	newB := "// port:generated port-skeleton/1 example@1 x.B sha256:22\nclass B {}\n// port:end\n"
	text := Merged(old, []string{"x.A", "x.B"}, map[string]string{"x.A": newA, "x.B": newB}, "import flint.other : C;\n")
	want := "module flint.example;\n\nimport flint.java.util : List;\nimport flint.other : C;\n\n" +
		"@safe:\n\nclass Hand {}\n\n" + newA + "\nvoid tail() {}\n\n" + newB
	if text != want {
		t.Errorf("%q", text)
	}
	if !HandDeclares(text, "x.B", "Hand") || HandDeclares(text, "x.B", "B") {
		t.Error("hand_declares")
	}
}

func TestMappingRowsMergeLineByLine(t *testing.T) {
	path := filepath.Join(t.TempDir(), "mapping.json")
	os.WriteFile(path, []byte("{\"rulebook\":2,\n\"elements\":{\n"+
		"\"x.A\":{\"status\":\"excluded\",\"category\":\"deferred\",\"phase\":\"2\"},\n"+
		"\"x.A#f()\":{\"status\":\"excluded\",\"category\":\"deferred\",\"phase\":\"2\"},\n"+
		"\"x.H\":{\"status\":\"ported\",\"d\":\"flint.x.H\"},\n"+
		"\"x.Z**\":{\"status\":\"excluded\",\"category\":\"deferred\",\"phase\":\"2\"}\n}}\n"), 0o644)
	rowOf := func(status, d string, rules ...any) any {
		r := py.NewDict().Set("status", status).Set("d", d)
		if len(rules) > 0 {
			r.Set("rules", rules)
		}
		return r.Set("generated", "port-skeleton/1")
	}
	rows := py.NewDict().Set("x.A", rowOf("ported", "flint.x.A")).Set("x.A#g()", rowOf("ported", "flint.x.A.g")).
		Set("x.H", rowOf("adapted", "flint.x.H", "R5")).Set("x.Z#h()", rowOf("ported", "flint.x.Z.h"))
	refused := MergeRows(path, rows)
	if !reflect.DeepEqual(refused, []string{"x.H"}) {
		t.Error(refused)
	}
	data, _ := os.ReadFile(path)
	lines := strings.Split(string(data), "\n")[2:8]
	want := []string{
		`"x.A":{"status":"ported","d":"flint.x.A","generated":"port-skeleton/1"},`,
		`"x.A#f()":{"status":"excluded","category":"deferred","phase":"2"},`,
		`"x.A#g()":{"status":"ported","d":"flint.x.A.g","generated":"port-skeleton/1"},`,
		`"x.H":{"status":"ported","d":"flint.x.H"},`,
		`"x.Z**":{"status":"excluded","category":"deferred","phase":"2"},`,
		`"x.Z#h()":{"status":"ported","d":"flint.x.Z.h","generated":"port-skeleton/1"}`}
	if !reflect.DeepEqual(lines, want) {
		t.Errorf("%q", lines)
	}
}

func TestNewModulesSitBesideTheirParent(t *testing.T) {
	root := t.TempDir()
	index := Index{"flint.a": {{root, filepath.Join(root, "flint", "a", "package.d")}},
		"flint.a.b.c": {{root, filepath.Join(root, "flint", "a", "b", "c.d")}},
		"flint.d":     {{root, filepath.Join(root, "flint", "d.d")}}}
	check := func(module string, planned []string, want string, exists bool) {
		t.Helper()
		place, ok, err := PlaceOf(module, index, planned)
		if err != nil || place.Path != want || ok != exists {
			t.Errorf("%s: %v %v %v", module, place, ok, err)
		}
	}
	check("flint.a.e", nil, filepath.Join(root, "flint", "a", "e.d"), false)
	check("flint.a.b", nil, filepath.Join(root, "flint", "a", "b", "package.d"), false)
	check("flint.d", nil, filepath.Join(root, "flint", "d.d"), true)
	check("flint.a.f", []string{"flint.a.f.g"}, filepath.Join(root, "flint", "a", "f", "package.d"), false)
	if _, _, err := PlaceOf("flint.d.e", index, nil); err == nil || !strings.Contains(err.Error(), "package.d") {
		t.Error(err)
	}
}

func TestMechanicalSuperCallsMustFitALandedConstructor(t *testing.T) {
	text := "this(int capacity)\n{\n    super(capacity);\n}"
	cases := []struct {
		text      string
		overloads [][]string
		want      bool
	}{
		{text, [][]string{{}}, false},
		{text, [][]string{{"int size"}, {}}, true},
		{text, [][]string{{"int size", "bool grow = true"}}, true},
		{"this()\n{\n    this.x = 1;\n}", [][]string{}, true},
		{"this()\n{\n    this.x = 1;\n}", [][]string{{"int size"}}, false},
		{"this()\n{\n    this(1);\n}", [][]string{{"int size"}}, true},
	}
	for _, c := range cases {
		if got := SuperCallFits(c.text, c.overloads); got != c.want {
			t.Errorf("%q %v: %v", c.text, c.overloads, got)
		}
	}
}

// ---- JDK mode ----

func jdkUniverse() *Universe {
	types := map[string]*TypeEntry{
		"java.security.spec.KeySpec":   {"openjdk", "21", &ManifestType{Package: sp("java.security.spec")}},
		"java.lang.Long":               {"openjdk", "21", &ManifestType{Package: sp("java.lang")}},
		"java.util.Map.Entry":          {"openjdk", "21", &ManifestType{Package: sp("java.util")}},
		"org.springframework.core.Foo": {"spring", "7", &ManifestType{Package: sp("org.springframework.core")}},
		"org.springframework.core.Bar": {"spring", "7", &ManifestType{Package: sp("org.springframework.core")}},
	}
	u := newFakeUniverse(types, map[string]*Row{"org.springframework.core.Bar": row("flint.core.Bar")}, nil)
	u.Pins = map[pinKey]*Pin{{"openjdk", "21"}: {Project: "openjdk", Version: "21", Matrix: sp("openjdk")},
		{"spring", "7"}: {Project: "spring", Version: "7"}}
	u.Predict = true
	return u
}

func TestJDKTypesGetOneLeafModuleEach(t *testing.T) {
	if m, s := JDKLeaf("java.security.spec", "KeySpec"); m != "flint.java.security.spec.keyspec" ||
		s != "flint.java.security.spec.keyspec.KeySpec" {
		t.Error(m, s)
	}
	if m, s := JDKLeaf("java.lang", "Long"); m != "flint.java.lang.long_" || s != "flint.java.lang.long_.Long" {
		t.Error(m, s)
	}
}

func TestPredictionPlacesJDKTypesInLeaves(t *testing.T) {
	u := jdkUniverse()
	if !IsJDK(u, "java.lang.Long") || IsJDK(u, "org.springframework.core.Foo") {
		t.Error("is_jdk")
	}
	if r := u.Predicted("java.security.spec.KeySpec"); r == nil || r.DName() != "flint.java.security.spec.keyspec.KeySpec" {
		t.Error(r)
	}
	if r := u.Predicted("java.util.Map.Entry"); r != nil {
		t.Error("a nested type follows R13", r)
	}
	if r := u.Predicted("org.springframework.core.Foo"); r == nil || r.DName() != "flint.core.Foo" {
		t.Error(r)
	}
}

func TestJavaCharIsAUTF16UnitInTheJDKOnly(t *testing.T) {
	scope := func(pkg string) *Scope { return &Scope{Package: pkg, TypeVariables: map[string]bool{}} }
	rules := Rules{}
	if d, err := DType("char", false, scope("java.io"), rules, false, false); d != "wchar" || err != nil ||
		!reflect.DeepEqual(rules, Rules{"R14": true}) {
		t.Error(d, err, rules)
	}
	if d, _ := DType("char[]", false, scope("java.io"), Rules{}, false, false); d != "wchar[]" {
		t.Error(d)
	}
	if _, err := DType("char", false, scope("org.springframework.util"), Rules{}, false, false); err == nil ||
		!strings.Contains(err.Error(), "char") {
		t.Error(err)
	}
}

func TestEveryJDKAnnotationIsTranslatedOrHasAReason(t *testing.T) {
	if err := CheckAnnotations([]Annotation{{Name: "java.io.Serial"}, {Name: "IntrinsicCandidate"},
		{Name: "jdk.internal.vm.annotation.ForceInline"}, {Name: "DontInline"}}, "method"); err != nil {
		t.Error(err)
	}
	if Ignored("ForceInline") {
		t.Error("ForceInline is translated, never dropped")
	}
	if err := CheckAnnotations([]Annotation{{Name: "PreviewFeature"}}, "type"); err == nil ||
		!strings.Contains(err.Error(), "PreviewFeature") {
		t.Error(err)
	}
}

func TestDruntimeTypesAreNeverImported(t *testing.T) {
	used := newUsed()
	used.Set("Throwable", "flint.java.lang.throwable.Throwable")
	used.Set("Y", "flint.java.a.y.Y")
	out := WithImports("class X : Exception\n{\n    this(Throwable cause) {}\n    Y y;\n}\n", "module flint.java.a.x;\n", used)
	lacks(t, out, "flint.java.lang.throwable")
	contains(t, out, "import flint.java.a.y : Y;")
}

func TestGPLCEGoesOnlyIntoGPLCEPackages(t *testing.T) {
	jdk := map[string]any{"name": "openjdk", "use": "gpl-ce-module", "licence": GPLCE}
	apache := map[string]any{"name": "spring", "use": "port-source", "licence": "Apache-2.0"}
	if line, ok := LicenceLine(jdk); !ok || line != "" {
		t.Error("OpenJDK's own header carries the licence")
	}
	root := t.TempDir()
	os.WriteFile(filepath.Join(root, "dub.sdl"), []byte("name \"flint\"\nsubPackage \"gpl\"\nsubPackage \"apache\"\n"), 0o644)
	os.MkdirAll(filepath.Join(root, "gpl"), 0o755)
	os.MkdirAll(filepath.Join(root, "apache"), 0o755)
	os.WriteFile(filepath.Join(root, "gpl", "dub.sdl"), []byte("name \"java\"\nlicense \""+GPLCE+"\"\n"), 0o644)
	os.WriteFile(filepath.Join(root, "apache", "dub.sdl"), []byte("name \"core\"\nlicense \"Apache-2.0\"\n"), 0o644)
	p := &Porter{Repo: NewRepo(root)}
	gpl, other := filepath.Join(root, "gpl", "source", "x.d"), filepath.Join(root, "apache", "source", "x.d")
	if p.CheckDestination(jdk, gpl) != nil || p.CheckDestination(apache, other) != nil {
		t.Error("allowed destinations refused")
	}
	for _, c := range []struct {
		entry map[string]any
		path  string
	}{{apache, gpl}, {jdk, other}} {
		if err := p.CheckDestination(c.entry, c.path); err == nil || !strings.Contains(err.Error(), "may not be ported") {
			t.Error(err)
		}
	}
}

func TestPackageModuleReExportsEachLeaf(t *testing.T) {
	leaves := []leaf{{"flint.java.a.y", "Y"}, {"flint.java.a.x", "X"}}
	fresh := PackageModuleText(nil, "flint.java.a", "java.a", leaves)
	contains(t, fresh, "// SPDX-License-Identifier: "+GPLCE+"\n")
	contains(t, fresh, "module flint.java.a;\n\npublic import flint.java.a.x : X;\npublic import flint.java.a.y : Y;\n")
	existing := "module flint.java.a;\n\npublic import flint.java.a.w : W;\npublic import flint.java.a.x : X;\n\n@safe:\n"
	merged := PackageModuleText(&existing, "flint.java.a", "java.a", leaves)
	if strings.Count(merged, "public import flint.java.a.x : X;") != 1 ||
		strings.Index(merged, "flint.java.a.w") > strings.Index(merged, "flint.java.a.y") ||
		strings.Index(merged, "flint.java.a.y") > strings.Index(merged, "@safe:") {
		t.Error(merged)
	}
	if again := PackageModuleText(&merged, "flint.java.a", "java.a", leaves); again != merged {
		t.Error(again)
	}
}

func TestPackageModuleSkipsLeavesOfOtherPackages(t *testing.T) {
	leaves := []leaf{{"flint.java.a.x", "X"}, {"flint.java.a.y", "Y"}, {"flint.java.a.z", "Z"}}
	places := map[string]string{"flint.java.a.x": "java", "flint.java.a.y": "java-a-pool"}
	if got := ownLeaves(leaves, places, "java"); !reflect.DeepEqual(got, []leaf{leaves[0], leaves[2]}) {
		t.Error(got)
	}
	if got := ownLeaves(leaves[1:2], places, "java"); len(got) != 0 {
		t.Error(got)
	}
	if got := ownLeaves(leaves, places, ""); !reflect.DeepEqual(got, leaves) {
		t.Error(got)
	}
}

func TestATypeDeclaredByHandOutsideItsLeafIsRefused(t *testing.T) {
	root := t.TempDir()
	pkg, other := filepath.Join(root, "package.d"), filepath.Join(root, "other.d")
	os.WriteFile(pkg, []byte("module flint.java.io;\n\nabstract class Writer\n{\n}\n"), 0o644)
	os.WriteFile(other, []byte("module flint.java.nio.writer;\n\nclass Writer\n{\n}\n"), 0o644)
	index := Index{"flint.java.io": {{root, pkg}}, "flint.java.nio.writer": {{root, other}}}
	p := &Porter{Repo: NewRepo(root)}
	if got := p.JDKHandDeclaration(index, "flint.java.io.writer", "Writer", "java.io.Writer"); got != "flint.java.io" {
		t.Error(got)
	}
	if got := p.JDKHandDeclaration(index, "flint.java.io.reader", "Reader", "java.io.Reader"); got != "" {
		t.Error(got)
	}
}

// ---- R6 accessors ----

const holderJava = `package org.springframework.example;

import java.util.List;
import java.util.Map;
import org.jspecify.annotations.Nullable;
import org.springframework.other.Target;

public class Holder extends Base {

    private @Nullable String name;
    private int count;
    private List<String> tags;
    private Map<String, Object> attributes;
    private Object value;
    private Target target;
    private String version;
    private Holder config;
    private ClassLoader loader;
    private static String shared;

    public @Nullable String getName() { return this.name; }
    public void setName(@Nullable String name) { this.name = name; }
    public int getCount() { return count; }
    public final void setCount(int count) { this.count = count; }
    public List<String> getTags() { return this.tags; }
    public Map<String, Object> getAttributes() { return this.attributes; }
    @Override
    public Object getValue() { return this.value; }
    public Target getTarget() { return this.target; }
    public String version() { return this.version; }
    public Holder config() { return this.config; }
    public ClassLoader getLoader() { return this.loader; }
    public String getShared() { return shared; }
    public int getDouble() { return this.count * 2; }
    public void setTags(String... tags) { this.tags = List.of(tags); }
    protected void setOther(int count) { this.count = count + 1; }
}
`

func accessorFixture(t *testing.T) (*Universe, map[string]*AccessorItem) {
	helper := helperPath(t)
	ex := "org.springframework.example"
	types := map[string]*TypeEntry{
		ex + ".Base": {"example", "1", manifestType(ex+".Base", "class", ex, nil,
			Member{Kind: "method", Signature: sp("getValue()"), Visibility: sp("public")})},
		ex + ".Holder": {"example", "1", manifestType(ex+".Holder", "class", ex, []string{"Base"})},
	}
	for _, name := range []string{"java.lang.String", "java.lang.Object", "java.lang.ClassLoader", "java.lang.Integer",
		"java.util.List", "java.util.Map", "org.springframework.other.Target"} {
		types[name] = &TypeEntry{"example", "1", &ManifestType{ID: name, Kind: "class"}}
	}
	accessorsPlan := map[string][]string{"getter": {"const", "nothrow"}}
	u := newFakeUniverse(types, map[string]*Row{"org.springframework.other.Target": row("flint.other.Target"),
		ex + ".Holder": row("flint.example.Holder")},
		map[string]*Plan{ex + ".Holder": {Kind: sp("class"), Accessors: &accessorsPlan},
			"org.springframework.other.Target": kindPlan("struct")})
	u.Repos = []string{"x"}
	u.Classifiers["x"] = NewClassifier([]string{"java.lang.ClassLoader"},
		map[string]*Row{"java.lang.ClassLoader": {Status: "excluded", Category: sp("jvm-runtime")}})
	path := filepath.Join(t.TempDir(), "Holder.java")
	os.WriteFile(path, []byte(holderJava), 0o644)
	tree, err := NewHelper(helper).Describe(path)
	if err != nil {
		t.Fatal(err)
	}
	scope := NewScope(u, tree, []ChainLink{{ex + ".Holder", tree.Type}})
	items := map[string]*AccessorItem{}
	for _, a := range AccessorsOf(tree.Type) {
		items[a.Method.Name] = &AccessorItem{Accessor: a, TypeID: ex + ".Holder", Scope: scope, Class: tree.Type}
	}
	return u, items
}

func TestAccessorDetectsOnlyTrivialInstanceAccessors(t *testing.T) {
	_, items := accessorFixture(t)
	var names []string
	for n := range items {
		names = append(names, n)
	}
	want := []string{"config", "getAttributes", "getCount", "getLoader", "getName", "getTags", "getTarget",
		"getValue", "setCount", "setName", "version"}
	if !reflect.DeepEqual(sortedKeys(toSet(names)), want) {
		t.Error(names)
	}
}

func toSet(list []string) map[string]bool {
	m := map[string]bool{}
	for _, s := range list {
		m[s] = true
	}
	return m
}

func TestAccessorRules(t *testing.T) {
	u, items := accessorFixture(t)
	derive := func(name string) *DerivedAccessor {
		t.Helper()
		d, err := DeriveAccessor(items[name], u, nil)
		if err != nil {
			t.Fatal(name, err)
		}
		return d
	}
	getter := derive("getName")
	if getter.Text != "public Nullable!string getName() const nothrow\n{\n    return this.name;\n}" ||
		getter.Status != "adapted" || !reflect.DeepEqual(getter.Rules, []string{"R5"}) {
		t.Error(getter)
	}
	setter := derive("setName")
	if setter.Text != "public void setName(Nullable!string name)\n{\n    this.name = name;\n}" ||
		!strings.Contains(setter.SafeText, "assert(0);") {
		t.Error(setter)
	}
	if derive("getCount").Status != "ported" || !strings.HasPrefix(derive("setCount").Text, "public final void setCount(int count)") {
		t.Error("primitive, final")
	}
	if tags := derive("getTags"); !strings.Contains(tags.Text, "List!(string) getTags()") || tags.Status != "ported" {
		t.Error(tags)
	}
	if a := derive("getAttributes"); !strings.Contains(a.Text, "Map!(string, Any) getAttributes()") ||
		!reflect.DeepEqual(a.Rules, []string{"R23"}) {
		t.Error(a)
	}
	if _, err := DeriveAccessor(items["getLoader"], u, nil); err == nil ||
		!regexp.MustCompile(`java\.lang\.ClassLoader is excluded \(jvm-runtime\)`).MatchString(err.Error()) ||
		AsUnsupported(err).Kind != KindExcluded {
		t.Error(err)
	}
	if v := derive("getValue"); !strings.HasPrefix(v.Text, "public override Any getValue()") {
		t.Error(v)
	}
	contains(t, derive("getTarget").Text, "public Target getTarget()")
	version := derive("version")
	contains(t, version.Text, "string version_()")
	contains(t, version.Text, "return this.version__;")
	contains(t, derive("config").Text, "return this.config_;")
	delete(u.Rows, "org.springframework.other.Target")
	if _, err := DeriveAccessor(items["getTarget"], u, nil); err == nil || !strings.Contains(err.Error(), "not mapped") {
		t.Error(err)
	}
}

// ---- Python compatibility ----

func TestClassifierPrecedence(t *testing.T) {
	rows := map[string]*Row{"a.B": {Status: "ported"}, "a.B#*": {Status: "excluded"}, "a.B#**": {Status: "adapted"},
		"a.**": {Status: "deferred"}}
	c := NewClassifier([]string{"a.B", "a.B#*", "a.B#**", "a.**"}, rows)
	for element, want := range map[string]string{"a.B": "a.B", "a.B#f": "a.B#*", "a.B#f(int)": "a.B#**",
		"a.C": "a.**", "b.C": ""} {
		if key, _ := c.Classify(element); key != want {
			t.Errorf("%s: %q, want %q", element, key, want)
		}
	}
}

func TestConstReturnable(t *testing.T) {
	for dtype, want := range map[string]bool{"int": true, "string": true, "Nullable!string": true,
		"Nullable!(long)": true, "Provider": false, "byte[]": false, "BigInteger": false, "Nullable!Provider": false,
		"List!(string)": false} {
		if got := constReturnable(dtype); got != want {
			t.Errorf("%s: %v, want %v", dtype, got, want)
		}
	}
	if got := dropConst([]string{"const", "pure", "nothrow", "@nogc"}); !reflect.DeepEqual(got,
		[]string{"pure", "nothrow", "@nogc"}) {
		t.Error(got)
	}
}

// R8's no-argument constructor (coordinator decision, 2026-12-04): a template forwarder for Java's `new X()` and a
// protected (line, file) constructor holding the body, which a subclass's no-argument constructor calls.
func TestR8NoArgumentConstructor(t *testing.T) {
	message := []string{"string message", "string file = __FILE__", "ulong line = cast(ulong)__LINE__"}
	druntime := []string{"string msg", "string file = __FILE__", "ulong line = cast(ulong)__LINE__",
		"Throwable nextInChain = null"}
	if got, err := SuperArguments(nil, [][]string{message, {"ulong line", "string file"}}); err != nil ||
		strings.Join(got, ",") != "line,file" {
		t.Error(got, err)
	}
	if got, err := SuperArguments([]string{"s"}, [][]string{message, {"ulong line", "string file"}}); err != nil ||
		strings.Join(got, ",") != "s,file,line" {
		t.Error("a message constructor keeps its form", got, err)
	}
	if _, err := SuperArguments(nil, [][]string{message}); err == nil {
		t.Error("a base without R8's (line, file) constructor has no no-argument form")
	}
	if _, err := SuperArguments(nil, [][]string{druntime}); err == nil {
		t.Error("druntime's Exception keeps its body region (port:body)")
	}
	ctor := &Callable{Name: "X", Modifiers: []string{"public"}, Body: sp("{ super(); }")}
	decl := &TypeDecl{Name: "X"}
	scope := &Scope{U: newFakeUniverse(nil, nil, nil), Package: "p", Used: newUsed(), TypeVariables: map[string]bool{}}
	text, status, rules, sig, err := DeriveConstructor(ctor, decl, scope, map[string]string{},
		[][]string{message, {"ulong line", "string file"}})
	want := "this()(string file = __FILE__, size_t line = __LINE__) pure nothrow\n{\n    this(line, file);\n}\n\n" +
		r8InternalDoc + "\nprotected this(size_t line, string file) pure nothrow\n{\n    super(line, file);\n}"
	if err != nil || text != want || status != "ported" || len(rules) != 0 || sig != "<init>()" {
		t.Errorf("%v\n%s", err, text)
	}
	// another constructor's this() reaches the protected one
	other := &Callable{Name: "X", Modifiers: []string{"public"}, Parameters: []Param{{Name: "code", Type: sp("int")}},
		Body: sp("{ this(); }")}
	if text, _, _, _, err := DeriveConstructor(other, decl, scope, map[string]string{},
		[][]string{message, {"ulong line", "string file"}}); err != nil || !strings.Contains(text, "this(line, file);") {
		t.Errorf("%v\n%s", err, text)
	}
}
