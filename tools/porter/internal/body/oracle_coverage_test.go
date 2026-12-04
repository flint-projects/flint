// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

import (
	"strings"
	"testing"

	"flint/tools/porter/internal/tables"
)

var (
	byteArray   = JType{Kind: Array, Elem: &TByte}
	stringArray = JType{Kind: Array, Elem: &TString}
	doubleArray = JType{Kind: Array, Elem: &TDouble}
	certArray   = JType{Kind: Array, Elem: &JType{Kind: Ref, Name: "java.security.cert.Certificate"}}
)

func noException(string) (string, error) { return "IllegalArgumentException", nil }

// TestArraysAreSampledByTheTableShapes: an array of primitives or Strings is null and each oracle.json shape over the
// element's own samples; an array of references is null and empty only.
func TestArraysAreSampledByTheTableShapes(t *testing.T) {
	rules := tables.ArraySampling()
	got := Samples(byteArray)
	want := []Value{"null", "[]", "[1]", "[0,1,-1]", "[127,-128]"}
	if !rules.Null || len(rules.Shapes) != 4 || strings.Join(got, " ") != strings.Join(want, " ") {
		t.Errorf("byte[] samples %v, want %v", got, want)
	}
	if s := Samples(stringArray); s[2] != "[s:61]" || s[3] != "[s:,s:61,s:61 62 63]" {
		t.Errorf("String[] samples %v", s)
	}
	if s := Samples(certArray); strings.Join(s, " ") != "null []" {
		t.Errorf("Certificate[] samples %v", s)
	}
	nested := JType{Kind: Array, Elem: &byteArray}
	if Sampleable(nested) || Samples(nested) != nil || !Sampleable(byteArray) || !Comparable(certArray) {
		t.Error("only one-dimensional arrays are sampled")
	}
	if elems, ok := ParseArray("[s:,s:61 62]"); !ok || len(elems) != 2 || elems[1] != "s:61 62" {
		t.Error(elems)
	}
	if elems, ok := ParseArray("[]"); !ok || len(elems) != 0 {
		t.Error("an empty array")
	}
}

// TestArraysSpellInJavaAndD: a sampled array is one Object in the driver's varargs and a typed literal in D.
func TestArraysSpellInJavaAndD(t *testing.T) {
	if j := JavaValue("[1,-1]", byteArray); j != "(Object) new byte[] {(byte)1, (byte)-1}" {
		t.Error(j)
	}
	if j := JavaValue("[s:61]", stringArray); j != "(Object) new String[] {\"\\u0061\"}" {
		t.Error(j)
	}
	if j := JavaValue("[]", certArray); j !=
		`(Object) java.lang.reflect.Array.newInstance(load("java.security.cert.Certificate"), 0)` {
		t.Error(j)
	}
	for typ, want := range map[*JType]string{&byteArray: "byte[].class", &stringArray: "String[].class",
		&certArray: `load("java.security.cert.Certificate").arrayType()`} {
		if got := JavaClassLiteral(*typ); got != want {
			t.Errorf("%s: %s", typ, got)
		}
	}
	args, err := dArgs([]Value{"[1,-1]", "[s:,s:61]", "[]"}, []JType{byteArray, stringArray, certArray},
		map[string]string{"java.security.cert.Certificate": "Certificate"}, nil)
	if err != nil || strings.Join(args, " | ") !=
		`cast(byte[]) [1, -1] | cast(string[]) ["", "a"] | cast(Certificate[]) null` {
		t.Error(args, err)
	}
}

// TestArrayResultsCompareElementByElement: integral and String arrays with ==, floating ones bit by bit, a null or
// empty one by its length (R26), and one holding an object not at all.
func TestArrayResultsCompareElementByElement(t *testing.T) {
	for _, c := range []struct {
		r    Value
		t    JType
		want string
	}{
		{"[1,-1]", byteArray, "assert(f() == cast(byte[]) [1, -1]);"},
		{"null", byteArray, "assert(f().length == 0);"},
		{"[]", stringArray, "assert(f().length == 0);"},
		{"[d:0,d:9221120237041090560]", doubleArray, "{ auto elements = f(); assert(elements.length == 2); " +
			"assert(isIdentical(elements[0], 0x0p+00)); assert(isNaN(elements[1])); }"},
		{"[null]", certArray, "{ auto elements = f(); assert(elements.length == 1); assert(elements[0] is null); }"},
	} {
		line, _, err := expectation("f()", c.r, c.t, noException)
		if err != nil || line != c.want {
			t.Errorf("%s %s: %s %v", c.t, c.r, line, err)
		}
	}
	if !floatingIn(doubleArray) || floatingIn(byteArray) {
		t.Error("a double[] result imports std.math")
	}
}

// TestNullArraysAreRecordedButNotReplayed: D can't tell a null array from an empty one (R26), so a case passing
// null is left out, said once, and a NullPointerException marks the row as R26's.
func TestNullArraysAreRecordedButNotReplayed(t *testing.T) {
	npe, zero, one := "java.lang.NullPointerException", "0", "1"
	cases := []Case{{Args: []Value{"null"}, Throws: npe}, {Args: []Value{"[]"}, Result: &zero},
		{Args: []Value{"[1]"}, Result: &one}}
	if n, threw := NullStrings(cases, []JType{byteArray}, nil); n != 1 || !threw {
		t.Error(n, threw)
	}
	text, err := DReplay("p.S#f(byte[])", ReplayTarget{Call: "S.f"}, []JType{byteArray}, TInt, cases, noException)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(text, "null String or array argument") || strings.Contains(text, "collectException") ||
		!strings.Contains(text, "assert(S.f(cast(byte[]) [1]) == 1);") {
		t.Error(text)
	}
}

// TestResultsCompareThroughTheirAccessors: a result oracle.json's "results" lists is compared through each accessor's
// value or what it throws.
func TestResultsCompareThroughTheirAccessors(t *testing.T) {
	optional := JType{Kind: Ref, Name: "java.util.OptionalInt"}
	if tables.ResultRow(optional.Name) == nil {
		t.Fatal("oracle.json lists OptionalInt")
	}
	line, _, err := expectation("OptionalInt.of(5)", "val:true|5", optional, noException)
	if err != nil || line != "{ auto value = OptionalInt.of(5); assert(value.isPresent()); "+
		"assert(value.getAsInt() == 5); }" {
		t.Error(line, err)
	}
	line, _, err = expectation("OptionalInt.empty()", "val:false|!java.util.NoSuchElementException", optional,
		func(string) (string, error) { return "NoSuchElementException", nil })
	if err != nil || !strings.Contains(line, "assert(threw!NoSuchElementException(collectException(value.getAsInt())));") {
		t.Error(line, err)
	}
	if _, _, err := expectation("f()", "val:true", optional, noException); err == nil {
		t.Error("an observation must have one value per accessor")
	}
	if !floatingIn(JType{Kind: Ref, Name: "java.util.OptionalDouble"}) {
		t.Error("OptionalDouble's getAsDouble needs std.math")
	}
	driver := JavaDriver([]OracleBody{{Element: "java.util.OptionalInt#of(int)", Type: "java.util.OptionalInt",
		Name: "of", Static: true, Params: []JType{TInt}, Returns: optional, Inputs: [][]Value{{"5"}}}})
	if !strings.Contains(driver, `observed.put("java.util.OptionalInt", new String[] {"isPresent", "getAsInt"});`) {
		t.Error("the driver observes the table's accessors")
	}
}

// TestGenericInterfacesSampleTheMenu: a generic interface parameter gets the table's constructions that fit its type
// arguments, spelled in Java as written and in D through the parameter's D type.
func TestGenericInterfacesSampleTheMenu(t *testing.T) {
	list := GenericName("java.util.List", []string{"java.lang.String"})
	raw, args := SplitGeneric(GenericName("java.util.function.BiFunction",
		[]string{"javax.net.ssl.SSLEngine", list, "java.lang.String"}))
	if raw != "java.util.function.BiFunction" || len(args) != 3 || args[1] != list {
		t.Fatal(raw, args)
	}
	samples := InterfaceSamples(list)
	if len(samples) != 3 || samples[1] != `iface:java.util.List<java.lang.String>#java.util.List.of("a")` {
		t.Fatal(samples)
	}
	if n := len(InterfaceSamples(GenericName("java.util.List", []string{"java.security.cert.Certificate"}))); n != 1 {
		t.Errorf("a List of another type gets only the empty list, not %d", n)
	}
	if j := JavaValue(samples[1], JType{Kind: Ref, Name: list}); j != `(Object) (java.util.List.of("a"))` {
		t.Error(j)
	}
	if c := JavaClassLiteral(JType{Kind: Ref, Name: list}); c != `load("java.util.List")` {
		t.Error(c)
	}
	names := map[string]string{list: "List!(string)"}
	got, err := dArgs([]Value{samples[1], "null"}, []JType{{Kind: Ref, Name: list}, {Kind: Ref, Name: list}}, names,
		nil)
	if err != nil || got[0] != `List!(string).of("a")` || got[1] != "cast(List!(string)) null" {
		t.Error(got, err)
	}
	selector := GenericName("java.util.function.BiFunction", []string{"javax.net.ssl.SSLEngine", list,
		"java.lang.String"})
	bi := InterfaceSamples(selector)
	d, err := interfaceD(bi[0], "BiFunction!(SSLEngine, List!(string), string)")
	if len(bi) != 1 || err != nil || d != `BiFunction!(SSLEngine, List!(string), string).of((SSLEngine a, List!(string) b) => "a")` {
		t.Error(bi, d, err)
	}
	if _, err := interfaceD(bi[0], "BiFunction!(SSLEngine)"); err == nil {
		t.Error("a D type without the row's arity")
	}
}

// TestAbstractReceiversAreBlackHoles: an abstract class's object is std.typecons.BlackHole of it, typed as the class;
// made only for its constructor's effects, it is not cast.
func TestAbstractReceiversAreBlackHoles(t *testing.T) {
	r := "true"
	text, err := DReplay("p.A#f()", ReplayTarget{Call: "f", New: "A", CtorParams: []JType{TInt}, Abstract: true},
		nil, TBoolean, []Case{{Ctor: []Value{"1"}, Result: &r}}, noException)
	if err != nil || !strings.Contains(text, "import std.typecons : BlackHole;") ||
		!strings.Contains(text, "assert((cast(A) new BlackHole!(A)(1)).f());") {
		t.Error(text, err)
	}
	text, err = DReplay("p.A#<init>(int)", ReplayTarget{New: "A", Abstract: true}, []JType{TInt}, TVoid,
		[]Case{{Args: []Value{"1"}, Observed: []Value{}}}, noException)
	if err != nil || !strings.Contains(text, "    new BlackHole!(A)(1);\n") {
		t.Error(text, err)
	}
	driver := JavaDriver([]OracleBody{{Element: "p.A#f()", Type: "p.A", Name: "f", Returns: TBoolean,
		Ctor: []JType{TInt}, Abstract: true, SkipUnmade: true, Inputs: [][]Value{{"1"}}}})
	if !strings.Contains(driver, "Constructor<?> k = concreteWith(c, int.class);") ||
		!strings.Contains(driver, "make(0, 0, k, new Object[] {1}, true, m);") {
		t.Error("the driver makes the subclass and skips unmade receivers")
	}
}

// TestEmptyArraysJavaTellsFromNullAreNotReplayed: an empty array whose Java outcome differs from null's is R26's
// ambiguity (B32's `x is null` follows null), so its case isn't replayed; one whose outcome agrees is.
func TestEmptyArraysJavaTellsFromNullAreNotReplayed(t *testing.T) {
	zero := "0"
	iae, npe := "java.lang.IllegalArgumentException", "java.lang.NullPointerException"
	cases := []Case{{Args: []Value{"null", "1"}, Throws: iae}, {Args: []Value{"[]", "1"}, Result: &zero},
		{Args: []Value{"null", "2"}, Throws: npe}, {Args: []Value{"[]", "2"}, Throws: npe}}
	params := []JType{byteArray, TInt}
	if !r26Empty(cases[1], cases, params, nil) || r26Empty(cases[3], cases, params, nil) {
		t.Error("only the empty case whose outcome differs from null's is R26's")
	}
	text, err := DReplay("p.S#f(byte[],int)", ReplayTarget{Call: "S.f"}, params, TInt, cases,
		func(string) (string, error) { return "NullPointerException", nil })
	if err != nil || !strings.Contains(text, "1 recorded case(s) with an empty array") ||
		strings.Contains(text, "== 0") || !strings.Contains(text, "S.f(cast(byte[]) [], 2)") {
		t.Error(text, err)
	}
	sampled := InputsOf("p.S#g(byte[],long,long,int)", []JType{byteArray, TLong, TLong, TInt}, nil)
	keys := map[string]bool{}
	for _, c := range sampled {
		keys[strings.Join(c, " ")] = true
	}
	for _, c := range sampled {
		if c[0] == "[]" && !keys["null "+strings.Join(c[1:], " ")] {
			t.Error("a sampled empty array has its null twin:", c)
		}
	}
}

// TestLoneSurrogatesReplayThroughTheirR14Twin: an input passing a String with a lone surrogate is also recorded with
// U+FFFD in its place, what D receives (R14, oracle.json "r14"); the replay holds D to that twin and leaves the
// lone-surrogate case to it, while a golden without twins replays as before.
func TestLoneSurrogatesReplayThroughTheirR14Twin(t *testing.T) {
	lone, pair := StringValue([]uint16{'a', 0xd800}), StringValue([]uint16{0xd83d, 0xde00})
	if r14Value(lone) != "s:61 fffd" || r14Value(pair) != pair || loneSurrogates(pair) {
		t.Error(r14Value(lone), r14Value(pair))
	}
	twins := R14Twins([]JType{TString, TInt}, [][]Value{{lone, "1"}, {pair, "1"}, {"s:61", "2"}})
	if len(twins) != 1 || twins[0][0] != "s:61 fffd" || twins[0][1] != "1" {
		t.Error(twins)
	}
	inputs := RecordedInputs("p.S#h(String)", []JType{TString}, nil)
	found := false
	for _, in := range inputs {
		found = found || in[0] == "s:fffd"
	}
	if !found {
		t.Error("the sampled lone surrogate gets its twin")
	}
	hash, twinHash := "55296", "65533"
	cases := []Case{{Args: []Value{"s:d800"}, Result: &hash}, {Args: []Value{"s:fffd"}, Result: &twinHash}}
	text, err := DReplay("p.S#h(String)", ReplayTarget{Call: "S.h"}, []JType{TString}, TInt, cases, noException)
	if err != nil || strings.Contains(text, "55296") || !strings.Contains(text, "assert(S.h(\"\\uFFFD\") == 65_533);") ||
		!strings.Contains(text, "R14: 1 recorded case(s)") {
		t.Error(text, err)
	}
	text, err = DReplay("p.S#h(String)", ReplayTarget{Call: "S.h"}, []JType{TString}, TInt, cases[:1], noException)
	if err != nil || !strings.Contains(text, "== 55_296") {
		t.Error("a golden without the twin replays as it did:", text, err)
	}
}

// TestNativeSamplesAreGatedByTheirVersion: a case that builds a sample whose objects call native code (oracle.json
// "natives": a real SecureRandom) is written inside `version (FlintNativeOpenssl)`, so a build without OpenSSL skips
// it instead of failing it, and the runner reads the version the replay needs.
func TestNativeSamplesAreGatedByTheirVersion(t *testing.T) {
	random := JType{Kind: Ref, Name: "java.security.SecureRandom"}
	sample := NewValue{Type: random.Name}.Value()
	if tables.NativeVersion(random.Name) != "FlintNativeOpenssl" || nativeVersion(Case{Args: []Value{sample}}) == "" {
		t.Fatal("oracle.json gates SecureRandom samples on FlintNativeOpenssl")
	}
	void := "void"
	cases := []Case{{Args: []Value{"null"}, Result: &void}, {Args: []Value{sample}, Result: &void}}
	text, err := DReplay("p.G#init(SecureRandom)", ReplayTarget{Call: "G.init",
		Names: map[string]string{random.Name: "SecureRandom"}}, []JType{random}, TVoid, cases, noException)
	if err != nil {
		t.Fatal(err)
	}
	before, gated, ok := strings.Cut(text, "version (FlintNativeOpenssl)")
	if !ok || !strings.Contains(before, "G.init(cast(SecureRandom) null);") ||
		!strings.Contains(gated, "        G.init(new SecureRandom());") || strings.Contains(before, "new SecureRandom()") {
		t.Error(text)
	}
	if v := NativeVersions(text); len(v) != 1 || v[0] != "FlintNativeOpenssl" {
		t.Error(v)
	}
	if v := NativeVersions("unittest {}"); len(v) != 0 {
		t.Error("a replay without native samples needs no version", v)
	}
}
