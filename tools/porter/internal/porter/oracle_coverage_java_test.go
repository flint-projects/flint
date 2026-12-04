// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"flint/tools/porter/internal/body"
)

// pinnedTemurin is a Porter over the pinned Temurin, or skips the test.
func pinnedTemurin(t *testing.T) *Porter {
	cache := os.Getenv("FLINT_API_CACHE")
	if cache == "" {
		home, _ := os.UserHomeDir()
		cache = filepath.Join(home, ".flint", "cache", "api")
	}
	if _, err := os.Stat(filepath.Join(cache, OracleJava, "bin", "java")); err != nil {
		t.Skip("no pinned Temurin under " + cache)
	}
	return &Porter{U: &Universe{Cache: cache, Types: map[string]*TypeEntry{}}}
}

func results(cases []body.Case) map[string]string {
	out := map[string]string{}
	for _, c := range cases {
		key := strings.Join(append(append([]string{}, c.Ctor...), c.Args...), " ")
		switch {
		case c.Throws != "":
			out[key] = "!" + c.Throws
		case c.Result != nil:
			out[key] = *c.Result
		}
	}
	return out
}

// TestArraysRunOnTemurin records bodies over arrays on the pinned Temurin: each array is one argument, a result is
// its elements' values, and a null array throws where Java does.
func TestArraysRunOnTemurin(t *testing.T) {
	p := pinnedTemurin(t)
	bytes := body.JType{Kind: body.Array, Elem: &body.TByte}
	chars := body.JType{Kind: body.Array, Elem: &body.TChar}
	hash := &oracleInfo{element: "java.util.Arrays#hashCode(byte[])", typeID: "java.util.Arrays", name: "hashCode",
		static: true, params: []body.JType{bytes}, returns: body.TInt}
	value := &oracleInfo{element: "java.lang.String#valueOf(char[])", typeID: "java.lang.String", name: "valueOf",
		static: true, params: []body.JType{chars}, returns: body.TString}
	toChars := &oracleInfo{element: "java.lang.Character#toChars(int)", typeID: "java.lang.Character",
		name: "toChars", static: true, params: []body.JType{body.TInt}, returns: chars}
	objects := body.JType{Kind: body.Array, Elem: &body.JType{Kind: body.Ref, Name: "java.lang.Object"}}
	sorted := &oracleInfo{element: "java.util.Arrays#toString(Object[])", typeID: "java.util.Arrays",
		name: "toString", static: true, params: []body.JType{objects}, returns: body.TString}
	out, why := p.runJava([]*oracleInfo{hash, value, toChars, sorted}, t.TempDir(), func(string) {})
	if r := results(out[hash.element]); r["null"] != "0" || r["[]"] != "1" || r["[1]"] != "32" {
		t.Error("Arrays.hashCode", r, why)
	}
	if r := results(out[value.element]); r["null"] != "!java.lang.NullPointerException" || r["[97,122,65]"] != "s:61 7a 41" {
		t.Error("String.valueOf(char[])", r, why)
	}
	if r := results(out[toChars.element]); r["100"] != "[100]" || r["65536"] != "[55296,56320]" ||
		r["-1"] != "!java.lang.IllegalArgumentException" {
		t.Error("Character.toChars", r, why)
	}
	if r := results(out[sorted.element]); len(r) != 2 || r["null"] != "s:6e 75 6c 6c" || r["[]"] != "s:5b 5d" {
		t.Error("Arrays.toString(Object[]): an array of references is null or empty", r, why)
	}
}

// TestAbstractReceiversRunOnTemurin makes an abstract class's object through a generated subclass: a body that only
// reads its fields records, and one that calls an abstract method has no oracle.
func TestAbstractReceiversRunOnTemurin(t *testing.T) {
	p := pinnedTemurin(t)
	module, pkg := "java.base", "java.security"
	p.U.Types["java.security.PermissionCollection"] = &TypeEntry{T: &ManifestType{Module: &module, Package: &pkg}}
	maker := &classMember{element: "java.security.PermissionCollection#<init>()", name: "<init>"}
	readOnly := &oracleInfo{element: "java.security.PermissionCollection#isReadOnly()",
		typeID: "java.security.PermissionCollection", name: "isReadOnly", returns: body.TBoolean, maker: maker,
		abstract: true}
	stream := &oracleInfo{element: "java.security.PermissionCollection#toString()",
		typeID: "java.security.PermissionCollection", name: "toString", returns: body.TString, maker: maker,
		abstract: true}
	out, why := p.runJava([]*oracleInfo{readOnly, stream}, t.TempDir(), func(string) {})
	if r := results(out[readOnly.element]); len(r) != 1 || r[""] != "false" {
		t.Error("isReadOnly on a minimal PermissionCollection", r, why)
	}
	if _, ok := out[stream.element]; ok || !strings.Contains(why[stream.element], "AbstractMethodError") {
		t.Error("toString calls the abstract elements()", out[stream.element], why)
	}
}

// TestResultsAndGenericInterfacesRunOnTemurin: an OptionalInt result is its accessors' values; a Collection<String>
// parameter is null and the table's lists.
func TestResultsAndGenericInterfacesRunOnTemurin(t *testing.T) {
	p := pinnedTemurin(t)
	optional := body.JType{Kind: body.Ref, Name: "java.util.OptionalInt"}
	of := &oracleInfo{element: "java.util.OptionalInt#of(int)", typeID: "java.util.OptionalInt", name: "of",
		static: true, params: []body.JType{body.TInt}, returns: optional}
	empty := &oracleInfo{element: "java.util.OptionalInt#empty()", typeID: "java.util.OptionalInt", name: "empty",
		static: true, returns: optional}
	collection := body.JType{Kind: body.Ref, Name: body.GenericName("java.util.Collection",
		[]string{"java.lang.String"})}
	frequency := &oracleInfo{element: "java.util.Collections#frequency(Collection,Object)",
		typeID: "java.util.Collections", name: "frequency", static: true,
		params: []body.JType{collection, {Kind: body.Ref, Name: "java.lang.Object"}}, returns: body.TInt,
		literals: map[string][]body.Value{collection.Name: body.InterfaceSamples(collection.Name)}}
	out, why := p.runJava([]*oracleInfo{of, empty, frequency}, t.TempDir(), func(string) {})
	if r := results(out[of.element]); r["7"] != "val:true|7" {
		t.Error("OptionalInt.of", r, why)
	}
	if r := results(out[empty.element]); r[""] != "val:false|!java.util.NoSuchElementException" {
		t.Error("OptionalInt.empty", r, why)
	}
	r := results(out[frequency.element])
	list := `iface:java.util.Collection<java.lang.String>#java.util.List.of("a", "abc")`
	if len(r) != 3 || r["null null"] != "!java.lang.NullPointerException" || r[list+" null"] != "0" {
		t.Error("Collections.frequency over the table's lists", r, why)
	}
}

// TestUnmadeReceiversAreLeftOut: with an array constructor, a case whose receiver isn't made is left out, and a body
// none of whose receivers is made has no oracle; a minimal subclass's AbstractMethodError has none either.
func TestUnmadeReceiversAreLeftOut(t *testing.T) {
	calls := []body.OracleBody{
		{Element: "p.C#f()", Ctor: []body.JType{}, SkipUnmade: true, Inputs: [][]body.Value{{"null"}, {"[]"}}},
		{Element: "p.C#g()", Ctor: []body.JType{}, SkipUnmade: true, Inputs: [][]body.Value{{"null"}}},
		{Element: "p.A#h()", Ctor: []body.JType{}, Abstract: true, Inputs: [][]body.Value{{"1"}, {"2"}}}}
	stdout := bytes.NewBufferString("0\t0\tS\tunmade\n0\t1\tR\t[]\n1\t0\tS\tunmade\n" +
		"2\t0\tR\t1\n2\t1\tE\tjava.lang.AbstractMethodError\n")
	out, why := map[string][]body.Case{}, map[string]string{}
	parseJava(calls, stdout, out, why, func(string) {})
	if len(out["p.C#f()"]) != 1 || why["p.C#f()"] != "" {
		t.Error(out, why)
	}
	if _, ok := out["p.C#g()"]; ok || !strings.Contains(why["p.C#g()"], "no sampled receiver") {
		t.Error(why)
	}
	if _, ok := out["p.A#h()"]; ok || !strings.Contains(why["p.A#h()"], "leaves abstract") {
		t.Error(why)
	}
}

// TestReceiversPreferConstructorsWithoutArrays: a constructor that takes an array makes the receiver only when no
// other declared one can, so the receivers recorded before arrays were sampled stay; an abstract class is made
// through a non-private constructor, a generic one not at all.
func TestReceiversPreferConstructorsWithoutArrays(t *testing.T) {
	b := NewBodyTranslator("helper")
	bytes := body.JType{Kind: body.Array, Elem: &body.TByte}
	plain := &classMember{element: "p.C#<init>(int)", name: "<init>", params: []body.JType{body.TInt}}
	arrays := &classMember{element: "p.C#<init>(byte[],int)", name: "<init>", params: []body.JType{bytes, body.TInt}}
	b.classes["p.C"] = &classInfo{ctors: []*classMember{arrays, plain}}
	d := &Derived{RowKeys: []string{"p.C#<init>(int)", "p.C#<init>(byte[],int)"}}
	info := &oracleInfo{element: "p.C#f()", typeID: "p.C", receiver: true, returns: body.TInt}
	if why := b.plan(info, d); why != "" || info.maker != plain {
		t.Error(why, info.maker)
	}
	d.RowKeys = []string{"p.C#<init>(byte[],int)"}
	if why := b.plan(info, d); why != "" || info.maker != arrays {
		t.Error(why, info.maker)
	}
	private := &classMember{element: "p.A#<init>(int)", name: "<init>", params: []body.JType{body.TInt},
		private: true}
	b.classes["p.A"] = &classInfo{abstract: true, ctors: []*classMember{private}}
	abstract := &oracleInfo{element: "p.A#f()", typeID: "p.A", receiver: true, returns: body.TInt}
	if why := b.plan(abstract, &Derived{RowKeys: []string{"p.A#<init>(int)"}}); !strings.Contains(why,
		"no declared constructor") {
		t.Error("a private constructor makes no subclass:", why)
	}
	private.private = false
	if why := b.plan(abstract, &Derived{RowKeys: []string{"p.A#<init>(int)"}}); why != "" || !abstract.abstract {
		t.Error(why)
	}
	b.classes["p.A"].generic = true
	if why := b.plan(abstract, &Derived{RowKeys: []string{"p.A#<init>(int)"}}); !strings.Contains(why, "generic") {
		t.Error(why)
	}
}

// TestGenericInterfaceParametersAreTypedForTheMenu: a List<String> parameter, which the translator's types leave
// unresolved, is the oracle's java.util.List<java.lang.String> with its D spelling; one the menu doesn't list, a raw
// one and a plain one are kept.
func TestGenericInterfaceParametersAreTypedForTheMenu(t *testing.T) {
	u := &Universe{Types: map[string]*TypeEntry{"java.util.List": {}, "java.lang.String": {}, "java.lang.Iterable": {},
		"p.C": {}}, Rows: map[string]*Row{}}
	ctx := &context{u: u, scope: &Scope{U: u, Package: "p", Imports: map[string]string{"List": "java.util.List"},
		Used: newUsed()}}
	text := func(s string) *string { return &s }
	s := &sibling{method: &Callable{Name: "f", Parameters: []Param{{Name: "a", Type: text("List<String>")},
		{Name: "b", Type: text("Iterable<String>")}, {Name: "c", Type: text("List")}, {Name: "d", Type: text("int")}}}}
	params := []body.JType{{}, {}, {}, body.TInt}
	names := map[string]string{}
	got := genericParams(ctx, s, params, names)
	list := "java.util.List<java.lang.String>"
	if got[0].Kind != body.Ref || got[0].Name != list || names[list] != "List!(string)" {
		t.Error(got[0], names)
	}
	if got[1].Kind != body.Void || got[2].Kind != body.Void || got[3] != body.TInt || params[0].Kind != body.Void {
		t.Error("the other parameters are kept, and the sibling's types aren't changed", got, params)
	}
	if len(ctx.scope.Used.Keys) != 0 {
		t.Error("the D spelling adds no import to the module", ctx.scope.Used.Keys)
	}
	if id, ok := javaTypeID(ctx, "List<? extends String>"); !ok || id != list {
		t.Error(id)
	}
}

// TestFluentResultsAreTheReceiver records StringBuilder.append(String) on the pinned Temurin: the result is the
// receiver itself, recorded as "self" and compared by identity.
func TestFluentResultsAreTheReceiver(t *testing.T) {
	p := pinnedTemurin(t)
	module, pkg := "java.base", "java.lang"
	p.U.Types["java.lang.StringBuilder"] = &TypeEntry{T: &ManifestType{Module: &module, Package: &pkg}}
	maker := &classMember{element: "java.lang.StringBuilder#<init>()", name: "<init>"}
	appendS := &oracleInfo{element: "java.lang.StringBuilder#append(String)", typeID: "java.lang.StringBuilder",
		name: "append", params: []body.JType{body.TString}, returns: body.JType{Kind: body.Ref,
			Name: "java.lang.StringBuilder"}, maker: maker}
	out, why := p.runJava([]*oracleInfo{appendS}, t.TempDir(), func(string) {})
	r := results(out[appendS.element])
	if len(r) == 0 || r["s:61"] != body.SelfResult {
		t.Error(r, why)
	}
	text, err := body.DReplay(appendS.element, body.ReplayTarget{Call: "append", New: "StringBuilder",
		CtorParams: []body.JType{}}, appendS.params, appendS.returns, out[appendS.element][:1],
		func(string) (string, error) { return "", nil })
	if err != nil || !strings.Contains(text, "assert(receiver.append(") || !strings.Contains(text, " is receiver);") {
		t.Error(text, err)
	}
}

// TestNativeFlagsComeFromTheBlocksOrLocalNatives: native versions are spelled per compiler and the archives grouped;
// a replay needing a version neither the applied blocks nor tools/local_natives.py flags give stops the run with an
// EnvironmentProblem naming it, never a body's failure.
func TestNativeFlagsComeFromTheBlocksOrLocalNatives(t *testing.T) {
	flags := nativeFlags("/x/ldc2", []string{"FlintNativeOpenssl", "FlintNativeOpenssl"}, []string{"/l/libssl.a", "-lm"})
	if strings.Join(flags, " ") != "-d-version=FlintNativeOpenssl -L--start-group -L/l/libssl.a -L-lm -L--end-group" {
		t.Error(flags)
	}
	if f := nativeFlags("dmd", []string{"FlintNativeOpenssl"}, nil); f[0] != "-version=FlintNativeOpenssl" {
		t.Error(f)
	}
	if nativeFlags("dmd", nil, []string{"-lm"}) != nil {
		t.Error("no native version, no native flags")
	}
	if m := missingVersions([]string{"A", "B"}, []string{"B"}); len(m) != 1 || m[0] != "A" {
		t.Error(m)
	}
	repo := NewRepo(t.TempDir()) // no checkout: neither dub nor tools/local_natives.py can answer
	if f := repo.NativeLinkFlags("java-security", "dmd", nil); f != nil {
		t.Error("a replay that needs no version gets nothing", f)
	}
	defer func() {
		problem, ok := recover().(*EnvironmentProblem)
		if !ok || !strings.Contains(problem.Msg, "FlintNativeOpenssl") || !strings.Contains(problem.Msg, "local_natives") {
			t.Error("a missing native environment is an EnvironmentProblem", problem)
		}
	}()
	repo.NativeLinkFlags("java-security", "dmd", []string{"FlintNativeOpenssl"})
	t.Error("no EnvironmentProblem")
}

// TestRoundFiveInputsRunOnTemurin: a receiver a static factory makes (LocalDate.of), a receiver advanced once before
// the body (ByteArrayInputStream.skip(1), then mark: the mark moves where a fresh stream's doesn't), and an array argument
// read back after the call (Arrays.fill over a range inside it).
func TestRoundFiveInputsRunOnTemurin(t *testing.T) {
	p := pinnedTemurin(t)
	ints := body.JType{Kind: body.Array, Elem: &body.TInt}
	bytes := body.JType{Kind: body.Array, Elem: &body.TByte}
	mark := []body.FieldProbe{{Owner: "java.io.ByteArrayInputStream", Name: "mark", Type: body.TInt, Kind: "value"}}
	calls := []body.OracleBody{
		{Element: "java.time.LocalDate#getDayOfMonth()", Type: "java.time.LocalDate", Name: "getDayOfMonth",
			Returns: body.TInt, Ctor: []body.JType{body.TInt, body.TInt, body.TInt}, Factory: "of",
			Inputs: [][]body.Value{{"2024", "3", "7"}}},
		{Element: "java.io.ByteArrayInputStream#mark(int)", Type: "java.io.ByteArrayInputStream", Name: "mark",
			Params: []body.JType{body.TInt}, Returns: body.TVoid, Ctor: []body.JType{bytes}, Fields: mark,
			Inputs: [][]body.Value{{"[1,2,3]", "5"}, {"[1,2,3]", "5"}}, Prep: "skip", PrepFrom: 1},
		{Element: "java.util.Arrays#fill(int[],int,int,int)", Type: "java.util.Arrays", Name: "fill", Static: true,
			Params: []body.JType{ints, body.TInt, body.TInt, body.TInt}, Returns: body.TVoid, ArgEffects: true,
			Inputs: [][]body.Value{{"[0,0,0,0]", "1", "3", "9"}}},
	}
	stdout, _, err := p.javaOnce(calls, []string{"java.base/java.io"}, t.TempDir()) // the mark field is read by reflection
	if err != nil {
		t.Fatal(err)
	}
	out, why := map[string][]body.Case{}, map[string]string{}
	parseJava(calls, stdout, out, why, func(string) {})
	if c := out[calls[0].Element]; len(c) != 1 || c[0].Result == nil || *c[0].Result != "7" {
		t.Errorf("LocalDate.of(2024, 3, 7).getDayOfMonth(): %+v %v", c, why)
	}
	if c := out[calls[1].Element]; len(c) != 2 || len(c[0].Fields) != 1 || len(c[1].Fields) != 1 ||
		c[0].Fields[0] != "0" || c[1].Fields[0] != "1" || !c[1].Prepared {
		t.Errorf("mark on a fresh stream is 0, on one read once 1: %+v %v", c, why)
	}
	if c := out[calls[2].Element]; len(c) != 1 || len(c[0].ArgsAfter) != 4 || c[0].ArgsAfter[0] != "[0,9,9,0]" {
		t.Errorf("Arrays.fill(a, 1, 3, 9) leaves [0,9,9,0]: %+v %v", c, why)
	}
}

// TestRoundSixSamplesRunOnTemurin: object samples built from their parts by the driver's reflective helpers (a
// constructor, a static field), and a thrown exception's message recorded (OracleBody.Messages).
func TestRoundSixSamplesRunOnTemurin(t *testing.T) {
	p := pinnedTemurin(t)
	object := body.JType{Kind: body.Ref, Name: "java.lang.Object"}
	builder := body.ExprValue("java.lang.StringBuilder",
		`newObj("java.lang.StringBuilder", new Class<?>[] {String.class}, "ab")`, "x")
	root := body.ExprValue("java.util.Locale", `getStatic("java.util.Locale", "ROOT")`, "x")
	calls := []body.OracleBody{
		{Element: "java.lang.String#valueOf(Object)", Type: "java.lang.String", Name: "valueOf", Static: true,
			Params: []body.JType{object}, Returns: body.TString, Inputs: [][]body.Value{{builder}, {root}}},
		{Element: "java.lang.Integer#parseInt(String)", Type: "java.lang.Integer", Name: "parseInt", Static: true,
			Params: []body.JType{body.TString}, Returns: body.TInt, Messages: true,
			Inputs: [][]body.Value{{body.StringValue(utf16Of("x"))}}},
	}
	stdout, _, err := p.javaOnce(calls, nil, t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	out, why := map[string][]body.Case{}, map[string]string{}
	parseJava(calls, stdout, out, why, func(string) {})
	if r := results(out[calls[0].Element]); r[builder] != "s:61 62" || r[root] != "s:" {
		t.Errorf("String.valueOf of a built StringBuilder and of Locale.ROOT: %v %v", r, why)
	}
	if c := out[calls[1].Element]; len(c) != 1 || c[0].Throws != "java.lang.NumberFormatException" ||
		c[0].ThrowsMessage != body.StringValue(utf16Of(`For input string: "x"`)) {
		t.Errorf("Integer.parseInt(\"x\") throws with its message: %+v %v", c, why)
	}
}
