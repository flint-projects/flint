// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// effectsBase is a base class in a module of its own, with a private field: the replay reads it through tupleof.
const effectsBase = `module effectsbase;

@safe:

class Base
{
    private int hidden;
    protected string label;
}
`

// effectsFixture is the module the whole-library oracle's new replays run against: a void body that changes its
// object, a constructor, an abstract class reached through a concrete subclass, and a box result.
const effectsFixture = `module effects;

import effectsbase : Base;

@safe:

class Counter : Base
{
    private long count;
    private int[] marks;
    private Object last;

    this(int start)
    {
        count = start;
        label = "c";
    }

    static Counter make(int start)
    {
        return start < 0 ? null : new Counter(start);
    }

    void bump(int by)
    {
        count += by;
        marks ~= by;
        last = this;
    }
}

abstract class Shape
{
    int corners()
    {
        return sides() * 2;
    }

    abstract int sides();
}

class Square : Shape
{
    this()
    {
    }

    override int sides()
    {
        return 4;
    }
}

int[] squares(int n)
{
    int[] a;
    foreach (i; 0 .. n)
        a ~= i * i;
    return a;
}

double[] thirds(int n)
{
    double[] a;
    foreach (i; 0 .. n)
        a ~= i / 3.0;
    a ~= double.nan;
    return a;
}

final class Integer
{
    private int v;

    this(int v)
    {
        this.v = v;
    }

    static Integer valueOf(int v)
    {
        return v == 0 ? null : new Integer(v);
    }

    int intValue() const
    {
        return v;
    }
}
`

// effectsReplays are the replays of the fixture's bodies with the given recorded field values for bump.
func effectsReplays(t *testing.T, bumped []Value, made string, arrays ...string) string {
	squares, thirds := "[0,1,4,9,16,25]", "["+strings.Join(doubles(0, 1/3.0, 2/3.0, 1, 4/3.0), ",")+
		",d:9221120237041090560]"
	if len(arrays) == 2 {
		squares, thirds = arrays[0], arrays[1]
	}
	r := func(v string) *Value { return &v }
	exception := func(string) (string, error) { return "Exception", nil }
	long := JType{Kind: Prim, Name: "long"}
	ints := JType{Kind: Array, Elem: &TInt}
	fields := []FieldProbe{
		{Owner: "p.Counter", Name: "count", DName: "count", Depth: 0, Type: long, Kind: "value"},
		{Owner: "p.Counter", Name: "marks", DName: "marks", Depth: 0, Type: ints, Kind: "array"},
		{Owner: "p.Counter", Name: "last", DName: "last", Depth: 0, Type: JType{Kind: Ref, Name: "java.lang.Object"},
			Kind: "ref"},
		{Owner: "p.Base", Name: "hidden", DName: "hidden", Depth: 1, Type: TInt, Kind: "value"},
		{Owner: "p.Base", Name: "label", DName: "label", Depth: 1, Type: TString, Kind: "string"},
	}
	var out []string
	add := func(element string, target ReplayTarget, params []JType, returns JType, cases []Case) {
		text, err := DReplay(element, target, params, returns, cases, exception)
		if err != nil {
			t.Fatal(element, err)
		}
		out = append(out, text)
	}
	add("p.Counter#bump(int)", ReplayTarget{New: "Counter", Call: "bump", CtorParams: []JType{TInt}, Fields: fields},
		[]JType{TInt}, TVoid, []Case{{Ctor: []Value{"1"}, Args: []Value{"2"}, Result: r("void"), Fields: bumped}})
	add("p.Counter#<init>(int)", ReplayTarget{New: "Counter", Fields: fields}, []JType{TInt}, TVoid,
		[]Case{{Args: []Value{"5"}, Observed: []Value{}, Fields: []Value{"5", "null", "null", "0", "s:63"}}})
	add("p.Shape#corners()", ReplayTarget{New: "Shape", Via: "Square", Call: "corners", CtorParams: []JType{}},
		nil, TInt, []Case{{Ctor: []Value{}, Result: r("8")}})
	add("p.Integer#valueOf(int)", ReplayTarget{Call: "Integer.valueOf",
		Unbox: &Unboxing{Accessor: "intValue", Type: TInt}}, []JType{TInt}, JType{Kind: Ref, Name: "java.lang.Integer"},
		[]Case{{Args: []Value{"5"}, Result: r("5")}, {Args: []Value{"0"}, Result: r("null")}})
	add("p.Counter#make(int)", ReplayTarget{Call: "Counter.make", ResultFields: fields[:1],
		ResultClass: func(java string) string {
			return map[string]string{"p.Counter": "effects.Counter", "p.Other": "effects.Other"}[java]
		}}, []JType{TInt}, JType{Kind: Ref, Name: "p.Counter"}, []Case{
		{Args: []Value{"7"}, Result: r("obj:" + made), Fields: []Value{"7"}}, {Args: []Value{"-1"}, Result: r("null")}})
	// a long array result by its length and digest (LongArrays): here past 4 elements
	add("p.F#squares(int)", ReplayTarget{Call: "squares", LongArrays: 4}, []JType{TInt}, JType{Kind: Array, Elem: &TInt},
		[]Case{{Args: []Value{"6"}, Result: r(squares)}})
	add("p.F#thirds(int)", ReplayTarget{Call: "thirds", LongArrays: 4}, []JType{TInt},
		JType{Kind: Array, Elem: &TDouble}, []Case{{Args: []Value{"5"}, Result: r(thirds)}})
	return strings.Join(out, "\n\n")
}

// TestEffectsConcreteReceiversAndBoxesRunInD runs the whole-library oracle's field snapshots, concrete receivers and
// box results on each compiler: the replays pass with Temurin's values, and a replay whose recorded field differs from
// what D's body leaves fails, naming the field (no false agreement).
func TestEffectsConcreteReceiversAndBoxesRunInD(t *testing.T) {
	compilers := dCompilers(t)
	run := func(bumped []Value, made ...string) map[string]string {
		dir := t.TempDir()
		class := "p.Counter"
		if len(made) > 0 && made[0] != "" {
			class = made[0]
		}
		var arrays []string
		if len(made) == 3 {
			arrays = made[1:]
		}
		source := effectsFixture + "\n" + effectsReplays(t, bumped, class, arrays...) + "\n"
		files := map[string]string{"effects.d": source, "effectsbase.d": effectsBase,
			"main.d": "import effects;\nvoid main() {}\n"}
		for name, text := range files {
			if err := os.WriteFile(filepath.Join(dir, name), []byte(text), 0o644); err != nil {
				t.Fatal(err)
			}
		}
		out := map[string]string{}
		for _, c := range compilers {
			build, err := exec.Command(c, "-unittest", "-preview=dip1000", "-of="+filepath.Join(dir, c),
				filepath.Join(dir, "effects.d"), filepath.Join(dir, "effectsbase.d"),
				filepath.Join(dir, "main.d")).CombinedOutput()
			if err != nil {
				t.Fatalf("%s: %s\n%s", c, build, source)
			}
			ran, err := exec.Command(filepath.Join(dir, c)).CombinedOutput()
			out[c] = string(ran)
			if err == nil {
				out[c] = ""
			}
		}
		return out
	}
	for c, failed := range run([]Value{"3", "[2]", "ref", "0", "s:63"}) {
		if failed != "" {
			t.Fatalf("%s: the replays with Temurin's values fail: %s", c, failed)
		}
	}
	// a mutated body (or a wrong compile) that leaves count at 1 instead of 3
	for c, failed := range run([]Value{"1", "[2]", "ref", "0", "s:63"}) {
		if !strings.Contains(failed, "oracle: field p.Counter.count differs from Temurin's 1") {
			t.Fatalf("%s: a differing field must fail its replay: %q", c, failed)
		}
	}
	for c, failed := range run([]Value{"3", "[2]", "ref", "0", "s:63"}, "p.Other") {
		if !strings.Contains(failed, "oracle: the result differs from Temurin's p.Other") {
			t.Fatalf("%s: a result of another class must fail its replay: %q", c, failed)
		}
	}
	digests := run([]Value{"3", "[2]", "ref", "0", "s:63"}, "", "[0,1,4,9,16,26]",
		"["+strings.Join(doubles(0, 1/3.0, 2/3.0, 1, 4/3.0), ",")+",d:9221120237041090560]")
	for c, failed := range digests {
		if !strings.Contains(failed, "squares") && !strings.Contains(failed, "unittest failure") &&
			!strings.Contains(failed, "Assertion failure") {
			t.Fatalf("%s: a long array whose last element differs must fail: %q", c, failed)
		}
	}
	for c, failed := range run([]Value{"3", "[2]", "null", "0", "s:63"}) {
		if !strings.Contains(failed, "oracle: field p.Counter.last") {
			t.Fatalf("%s: a reference field null on Temurin must be null in D: %q", c, failed)
		}
	}
}
