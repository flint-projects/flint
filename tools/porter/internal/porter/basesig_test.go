// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"os"
	"reflect"
	"strings"
	"testing"
)

const inputStreamDescription = `InputStream visibility public
InputStream class abstract
InputStream base object.Object
InputStream.__ctor#0 public @safe InputStream() @safe
InputStream.read#0 public @safe int() @safe virtual abstract
InputStream.read#1 public @safe int(scope ubyte[] buffer) @safe virtual
InputStream.read#2 public @safe int(scope ubyte[] buffer, int offset, int length) @safe virtual
InputStream.readAllBytes#0 public @safe ubyte[]() @safe virtual
InputStream.peek#0 public @safe const(ubyte)[](int n) const @safe virtual
InputStream.secret#0 private @safe int() @safe
`

func TestDescribedSignaturesReadTypesAndStorageClasses(t *testing.T) {
	got := describedSignatures(inputStreamDescription)
	if !reflect.DeepEqual(got["read"], []DSig{{"int", nil}, {"int", []string{"scope ubyte[] buffer"}},
		{"int", []string{"scope ubyte[] buffer", "int offset", "int length"}}}) {
		t.Error(got["read"])
	}
	if !reflect.DeepEqual(got["readAllBytes"], []DSig{{"ubyte[]", nil}}) {
		t.Error(got["readAllBytes"])
	}
	if !reflect.DeepEqual(got["peek"], []DSig{{"const(ubyte)[]", []string{"int n"}}}) {
		t.Error(got["peek"])
	}
	if _, ok := got["secret"]; ok {
		t.Error("private members are not inherited")
	}
	if _, ok := got["__ctor"]; ok {
		t.Error("constructors are not overridden")
	}
}

func TestOverridesTakeTheBaseSignature(t *testing.T) {
	base := describedSignatures(inputStreamDescription)
	r, p, ok := baseSignature(base["read"], "int", []string{"byte[] b", "int off", "int len"})
	if !ok || r != "int" || !reflect.DeepEqual(p, []string{"scope ubyte[] b", "int off", "int len"}) {
		t.Error(r, p, ok)
	}
	if r, _, ok := baseSignature(base["readAllBytes"], "byte[]", nil); !ok || r != "ubyte[]" {
		t.Error(r, ok)
	}
	write := []DSig{{"void", []string{"scope const(ubyte)[] b", "int off", "int len"}}}
	if _, p, ok := baseSignature(write, "void", []string{"byte[] b", "int off", "int len"}); !ok ||
		p[0] != "scope const(ubyte)[] b" {
		t.Error(p, ok)
	}
	// the same signature, or another overload, is left alone
	if _, _, ok := baseSignature(base["read"], "int", nil); ok {
		t.Error("an identical signature needs nothing")
	}
	if _, _, ok := baseSignature(base["read"], "int", []string{"long[] b"}); ok {
		t.Error("another parameter type is another overload")
	}
}

const pipedJava = `package org.springframework.example;

public class Piped extends Counter {

    public Piped() { super("p"); }

    @Override
    public int read(byte[] b, int off, int len) { return 0; }
}
`

func TestAGeneratedOverrideOfAUbyteBaseIsAnOverride(t *testing.T) {
	f := newSkeletonFixture(t)
	counter := f.u.Types["org.springframework.example.Counter"].T
	counter.Members = append(counter.Members, Member{Kind: "method", Name: "read",
		Signature: sp("read(byte[],int,int)"), Visibility: sp("public")})
	item := f.addJava(t, "org.springframework.example.Piped", "class", "class", pipedJava, []string{"Counter"})
	facts := Facts{Members: map[string]bool{"read": true}, Methods: describedSignatures(inputStreamDescription)}
	element := "org.springframework.example.Piped#read(byte[],int,int)"
	d, err := Derive(item, f.u, facts, map[string][]string{element: {"return 0;"}}, true)
	if err != nil {
		t.Fatal(err)
	}
	contains(t, d.Text, "override int read(scope ubyte[] b, int off, int len)")
	if got := d.Rows[element]; got.Status != "adapted" || !reflect.DeepEqual(got.Rules, []string{"R26"}) {
		t.Error(got)
	}
}

func TestTheCompileCheckKeepsConcreteJavaClassesConcrete(t *testing.T) {
	result := &EmitResult{Order: []string{"java.io.Piped", "java.io.Base"}, Items: map[string]*Item{
		"java.io.Piped": {Module: "flint.java.io.piped", Symbol: "flint.java.io.piped.Piped",
			Class: &TypeDecl{Kind: "class"}},
		"java.io.Base": {Module: "flint.java.io.piped", Symbol: "flint.java.io.piped.Base",
			Class: &TypeDecl{Kind: "class", Modifiers: []string{"abstract"}}},
	}, Derived: map[string]*Derived{"java.io.Piped": {}, "java.io.Base": {}}}
	path, at := instantiationProbe(result, "flint.java.io.piped", t.TempDir(), 0)
	text, _ := os.ReadFile(path)
	if !strings.Contains(string(text), "static assert(!__traits(isAbstractClass, flint.java.io.piped.Piped)") ||
		strings.Contains(string(text), "piped.Base)") || len(at) != 1 {
		t.Error(string(text), at)
	}
}

// TestAnOverrideTakesTheResultItsBaseNarrowsObjectTo: RuleBasedCollator.clone() returns Object in Java (R23's Any),
// but E2's D Collator declares `Collator clone()`, so only that result overrides it.
func TestAnOverrideTakesTheResultItsBaseNarrowsObjectTo(t *testing.T) {
	base := []DSig{{Returns: "Collator", Params: nil}}
	if r, _, ok := baseSignature(base, "Any", nil); !ok || r != "Collator" {
		t.Error(r, ok)
	}
	for _, other := range []string{"int", "Any", "string[]", "Nullable!Collator"} {
		if _, _, ok := baseSignature([]DSig{{Returns: other}}, "Any", nil); ok && other != "Any" {
			t.Error("narrowed to", other)
		}
	}
}

// TestOverridesTakeTheElementTypeParameter: R27's element signatures. A one-parameter generic type's base, described
// as its Object instance, spells Object where the hand port declares its type parameter (Collection!T.contains(T),
// T[] toArray()); the override takes our parameter where R23 would spell Any, and nothing else changes.
func TestOverridesTakeTheElementTypeParameter(t *testing.T) {
	collection := map[string][]DSig{
		"contains": {{"bool", []string{"Object o"}}},
		"toArray":  {{"Object[]", nil}},
		"indexOf":  {{"int", []string{"Object o"}}},
		"add":      {{"bool", []string{"Object e"}}},
	}
	described := map[string]map[string][]DSig{"flint.java.util.abstractlist.AbstractList!(Object)": collection,
		"flint.java.util.randomaccess.RandomAccess": {"size": {{"int", nil}}}}
	methods := map[string][]DSig{"size": {{"int", nil}}}
	for name, sigs := range collection {
		methods[name] = sigs
	}
	methods["isEmpty"] = []DSig{{"bool", nil}} // the chain's: an interface of a base (Collection!T under List!T)
	element := elementBaseMethods([]string{"E"}, []string{"AbstractList!E", "RandomAccess"},
		[]string{"flint.java.util.abstractlist.AbstractList!(Object)", "flint.java.util.randomaccess.RandomAccess"},
		methods, described)
	if len(element) != 5 || element["size"] != nil || element["isEmpty"] == nil {
		t.Fatal(element) // RandomAccess, not an instance of ours, declares size: its Object would be Object
	}
	if r, p, ok := elementSignature(element["contains"], "E", "bool", []string{"Any o"}); !ok || r != "bool" ||
		!reflect.DeepEqual(p, []string{"E o"}) {
		t.Error(r, p, ok)
	}
	if r, p, ok := elementSignature(element["toArray"], "E", "Any[]", nil); !ok || r != "E[]" || len(p) != 0 {
		t.Error(r, p, ok)
	}
	// already the parameter (add(E)), another arity, another type: left alone
	if _, _, ok := elementSignature(element["add"], "E", "bool", []string{"E e"}); ok {
		t.Error("add(E) already overrides")
	}
	if _, _, ok := elementSignature(element["indexOf"], "E", "int", []string{"Any o", "int from"}); ok {
		t.Error("another arity")
	}
	if _, _, ok := elementSignature(element["contains"], "E", "bool", []string{"string o"}); ok {
		t.Error("another type")
	}
	// two type parameters, or a base not instantiated with ours: no element rule
	if elementBaseMethods([]string{"K", "V"}, []string{"AbstractList!K"},
		[]string{"flint.java.util.abstractlist.AbstractList!(Object)"}, methods, described) != nil {
		t.Error("two type parameters")
	}
	if elementBaseMethods([]string{"E"}, []string{"AbstractList!String"},
		[]string{"flint.java.util.abstractlist.AbstractList!(Object)"}, methods, described) != nil {
		t.Error("a base instantiated with another type")
	}
	if elementBaseMethods([]string{"E"}, []string{"AbstractList!E", "Unknown"},
		[]string{"flint.java.util.abstractlist.AbstractList!(Object)", ""}, methods, described) != nil {
		t.Error("a base without a description")
	}
	rules := Rules{"R23": true}
	elementRules(rules, "bool", []string{"E o"})
	if rules["R23"] || !rules["R27"] {
		t.Error(rules)
	}
	rules = Rules{"R23": true}
	elementRules(rules, "bool", []string{"E o", "Any other"})
	if !rules["R23"] || !rules["R27"] {
		t.Error(rules)
	}
}
