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

func TestLongSignaturesWrapAsDfmtDoes(t *testing.T) {
	// 317848a1b8: dfmt's layout of a signature the porter wrote over 120 columns.
	line := "    protected abstract ClientHttpRequest createRequest(URI uri, HttpMethod httpMethod, " +
		"ClientHttpRequestFactory requestFactory);"
	want := "    protected abstract ClientHttpRequest createRequest(URI uri, HttpMethod httpMethod,\n" +
		"            ClientHttpRequestFactory requestFactory);"
	if got := WrapLongLines("{\n" + line + "\n}"); got != "{\n"+want+"\n}" {
		t.Fatalf("WrapLongLines =\n%s", got)
	}
	short := "    void f(int a, int b);"
	if got := WrapLongLines(short); got != short {
		t.Fatalf("a short line changed: %q", got)
	}
}

func TestR8NullCauseOverload(t *testing.T) {
	pair := "/// Create a new BeanExpressionException with the specified message and root cause.\n" +
		"this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow\n{\n" +
		"    super(msg, cause, file, line);\n}"
	want := "/// Selects the cause overload for a `null` literal, as Java's overload resolution does.\n" +
		"this(string msg, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow\n{\n" +
		"    this(msg, cast(Throwable) null, file, line);\n}"
	if got := r8NullText(pair); got != want {
		t.Fatalf("r8NullText =\n%s", got)
	}
	// Only R8's file, line family takes the overload: a plain (String, Throwable) constructor is not ambiguous.
	if got := r8NullText("this(string message, Throwable cause)\n{\n    super(message, cause);\n}"); got != "" {
		t.Fatalf("a non-R8 constructor got an overload:\n%s", got)
	}
	msg, cause := "String", "Throwable"
	one := &Callable{Parameters: []Param{{Name: "msg", Type: &msg}}}
	two := &Callable{Parameters: []Param{{Name: "msg", Type: &msg}, {Name: "cause", Type: &cause}}}
	if got := r8NullOverloads([]*Callable{one, two}, map[*Callable]string{one: "x", two: pair}); got[two] != want || len(got) != 1 {
		t.Fatalf("overloads = %v", got)
	}
	// Without its message-only sibling, Java's (String, Throwable) alone has no null ambiguity to resolve.
	if got := r8NullOverloads([]*Callable{two}, map[*Callable]string{two: pair}); len(got) != 0 {
		t.Fatalf("a lone cause constructor got an overload: %v", got)
	}
}

func TestPlanAttributesReplaceConstructorAttributes(t *testing.T) {
	text := "/// Doc.\nthis(Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow\n{\n}"
	if got := withCtorAttributes(text, nil); !strings.Contains(got, "size_t line = __LINE__)\n{") {
		t.Fatalf("an empty attribute list kept R8's default:\n%s", got)
	}
	if got := withCtorAttributes("deprecated this(double bucket, double count)\n{\n}", []string{"nothrow", "@nogc"}); got !=
		"deprecated this(double bucket, double count) nothrow @nogc\n{\n}" {
		t.Fatalf("withCtorAttributes = %q", got)
	}
}
