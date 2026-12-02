// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"reflect"
	"strings"
	"testing"

	"flint/tools/porter/internal/py"
)

// The gate's splice and comparison helpers, against the cases tools/port-spring/tests pin for the Python gate.

func TestScanSkipsCommentsAndKeepsLiterals(t *testing.T) {
	source := "/+ nested /+ inner +/ still +/ a // line\n/* block */ \"x // y\" r\"raw\\\" 'c' `w` b"
	var got []string
	for _, tok := range Scan(source) {
		got = append(got, tok.Text)
	}
	want := []string{"a", `"x // y"`, `r"raw\"`, "'c'", "`w`", "b"}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("Scan = %q, want %q", got, want)
	}
	// An unterminated string is one punctuation token, as Python's `\S` alternative makes it.
	if toks := Scan(`"open`); toks[0].Text != `"` || toks[1].Text != "open" {
		t.Fatalf("unterminated literal: %v", toks)
	}
}

func TestSpliceKeepsNestedTypesTheSkeletonCannotEmit(t *testing.T) {
	hand := "module flint.example;\n\n@safe:\n\ninterface Outer\n{\n    Builder mutate();\n\n" +
		"    enum SYSTEM = \"system\";\n\n    interface Builder\n    {\n        Outer build();\n    }\n}\n"
	generated := "interface Outer\n{\n    enum SYSTEM = \"system\";\n\n    int getValue();\n}"
	text, err := SpliceOne(hand, "Outer", generated)
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{"    int getValue();", "    interface Builder\n    {\n        Outer build();\n    }"} {
		if !strings.Contains(text, want) {
			t.Fatalf("spliced text lacks %q:\n%s", want, text)
		}
	}
	if strings.Count(text, "interface Builder") != 1 || strings.Count(text, "enum SYSTEM") != 1 {
		t.Fatalf("nested declarations duplicated or lost:\n%s", text)
	}
	withNested := "interface Outer\n{\n    enum SYSTEM = \"system\";\n\n    int getValue();\n\n    interface Builder\n    {\n    }\n}"
	text, err = SpliceOne(hand, "Outer", withNested)
	if err != nil || strings.Count(text, "interface Builder") != 1 {
		t.Fatalf("a declared nested type is duplicated (%v):\n%s", err, text)
	}
	if _, err := SpliceOne(hand, "Missing", generated); err == nil {
		t.Fatal("splicing a type the module lacks succeeded")
	}
}

func TestSpliceMembersReplacesOnlyTheMatchingMember(t *testing.T) {
	hand := `module flint.example;
@safe:
class Holder : Base
{
    private string name_;
public:
    /// The name.
    @Marker string getName() const { return name_; }
    string getName(int index) => name_[index .. $];
    void setName(string name)
    {
        name_ = name;
    }
    final class Nested { string getName() { return ""; } }
}
`
	out, err := SpliceMembers(hand, "Holder", []MemberChange{{"getName", 0, "public string getName()\n{\n    return x;\n}"}})
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{"    /// The name.\n    public string getName()\n    {\n        return x;\n    }\n",
		"string getName(int index) => name_[index .. $];", `class Nested { string getName() { return ""; } }`} {
		if !strings.Contains(out, want) {
			t.Fatalf("spliced text lacks %q:\n%s", want, out)
		}
	}
	if spans, err := MemberSpans(hand, "Holder", "setName", 1); err != nil || len(spans) != 1 {
		t.Fatalf("setName spans = %v, %v", spans, err)
	}
	_, err = SpliceMembers(hand, "Holder", []MemberChange{{"missing", 0, "void missing() {}"}})
	if u := AsUnsupported(err); u == nil || !strings.Contains(u.Msg, "0 members") {
		t.Fatalf("a missing member: %v", err)
	}
}

func TestAPIComparisonIgnoresOverloadOrderPrivateMembersAndAttributes(t *testing.T) {
	hand := "A visibility public\nA.f#0 public void(int x)\nA.f#1 public void()\nA.x private field int\n"
	spliced := "A visibility public\nA.f#0 public void()\nA.f#1 public void(int x)\n"
	if !reflect.DeepEqual(APIByName(hand), APIByName(spliced)) {
		t.Fatalf("%v != %v", APIByName(hand), APIByName(spliced))
	}
	got := WithoutAttributes([]string{"A.f public pure nothrow @nogc @safe void(int x) pure nothrow @nogc @safe static final"})
	if want := []string{"A.f public void(int x) static final"}; !reflect.DeepEqual(got, want) {
		t.Fatalf("WithoutAttributes = %q, want %q", got, want)
	}
	line := "Holder.getName#0 public const pure nothrow @nogc @safe string() const pure nothrow @nogc @safe virtual"
	if got, want := AttributesOf(line), []string{"const", "pure", "nothrow", "@nogc"}; !reflect.DeepEqual(got, want) {
		t.Fatalf("AttributesOf = %q, want %q", got, want)
	}
}

func TestReasonsNormaliseAsPythonDoes(t *testing.T) {
	// re.sub(r'(type(?! variable)|generic type|annotation|parameter annotation) \S+', r'\1 X', reason)
	cases := map[string]string{
		"type java.util.Foo is not mapped":     "type X is not mapped",
		"a type variable T":                    "a type variable T",
		"generic type Map<K,V> and type Bar x": "generic type X and type X x",
		"parameter annotation @NonNull":        "parameter annotation X",
	}
	for in, want := range cases {
		if got := subReason(in); got != want {
			t.Errorf("subReason(%q) = %q, want %q", in, got, want)
		}
	}
	if got := Normalise("Foo.java: org.x.Foo: mapping conflict at org.x.Foo#bar(): hand row ported"); got != "mapping conflict" {
		t.Errorf("Normalise = %q", got)
	}
}

func TestBaselineKeepsKeyOrder(t *testing.T) {
	d, err := LoadOrdered("testdata/baseline-order.json")
	if err != nil {
		t.Fatal(err)
	}
	if got := strings.Join(d.Keys(), ","); got != "schema,zeta,alpha" {
		t.Fatalf("keys = %s", got)
	}
	if out := py.Dumps(d, 1, false, false); !strings.Contains(out, "\"zeta\": {\n  \"elements\": 3,\n  \"reason\": \"z\"\n }") {
		t.Fatalf("dump:\n%s", out)
	}
}
