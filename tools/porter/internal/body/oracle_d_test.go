// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

import (
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"testing"

	"flint/tools/porter/internal/tables"
)

// dCompilers are the pinned compilers on PATH, or the test skips.
func dCompilers(t *testing.T) []string {
	var out []string
	for _, c := range []string{"dmd", "ldc2"} {
		if _, err := exec.LookPath(c); err == nil {
			out = append(out, c)
		}
	}
	if len(out) == 0 {
		t.Skip("neither dmd nor ldc2 is on PATH")
	}
	return out
}

// replayFixture is a D module the replays below exercise: an array function, an abstract class whose body reads its
// object, and a value-like result.
const replayFixture = `module fixture;

@safe:

int sum(const(byte)[] a)
{
    int s;
    foreach (x; a)
        s += x;
    return s;
}

string[] twice(string[] a)
{
    return a ~ a;
}

double[] halves(int n)
{
    return n < 0 ? null : [n / 2.0, double.nan];
}

abstract class Shape
{
    private int sides;

    this(int sides)
    {
        if (sides < 0)
            throw new Exception("negative");
        this.sides = sides;
    }

    abstract double area();

    package int corners() const
    {
        return sides;
    }
}

final class Builder
{
    private int n;

    this(int n)
    {
        this.n = n;
    }

    Builder add(int k)
    {
        if (k < 0)
            throw new Exception("negative");
        n += k;
        return this;
    }
}

final class OptionalInt
{
    private bool present;
    private int value;

    static OptionalInt of(int v)
    {
        auto o = new OptionalInt;
        o.present = true;
        o.value = v;
        return o;
    }

    bool isPresent() const
    {
        return present;
    }

    int getAsInt() const
    {
        if (!present)
            throw new Exception("No value present");
        return value;
    }
}
`

// TestReplaysOfArraysAbstractReceiversAndAccessorsRunInD generates replays for the new sampling and comparison rules
// and runs them on each compiler: the D they spell compiles and asserts what Temurin recorded.
func TestReplaysOfArraysAbstractReceiversAndAccessorsRunInD(t *testing.T) {
	compilers := dCompilers(t)
	bytes := JType{Kind: Array, Elem: &TByte}
	strs := JType{Kind: Array, Elem: &TString}
	doubles := JType{Kind: Array, Elem: &TDouble}
	r := func(v string) *Value { return &v }
	exception := func(string) (string, error) { return "Exception", nil }
	var replays []string
	add := func(element string, target ReplayTarget, params []JType, returns JType, cases []Case) {
		text, err := DReplay(element, target, params, returns, cases, exception)
		if err != nil {
			t.Fatal(element, err)
		}
		replays = append(replays, text)
	}
	add("p.F#sum(byte[])", ReplayTarget{Call: "sum"}, []JType{bytes}, TInt, []Case{
		{Args: []Value{"null"}, Throws: "java.lang.NullPointerException"}, {Args: []Value{"[]"}, Result: r("0")},
		{Args: []Value{"[0,1,-1]"}, Result: r("0")}, {Args: []Value{"[127,-128]"}, Result: r("-1")}})
	add("p.F#twice(String[])", ReplayTarget{Call: "twice"}, []JType{strs}, strs, []Case{
		{Args: []Value{"[]"}, Result: r("[]")}, {Args: []Value{"[s:61]"}, Result: r("[s:61,s:61]")}})
	add("p.F#halves(int)", ReplayTarget{Call: "halves"}, []JType{TInt}, doubles, []Case{
		{Args: []Value{"-1"}, Result: r("null")}, {Args: []Value{"3"}, Result: r("[" + doubles1(1.5) + ",d:9221120237041090560]")}})
	add("p.Shape#corners()", ReplayTarget{Call: "corners", New: "Shape", CtorParams: []JType{TInt}, Abstract: true},
		nil, TInt, []Case{{Ctor: []Value{"4"}, Result: r("4")}, {Ctor: []Value{"-1"}, Throws: "java.lang.Exception"}})
	add("p.Shape#<init>(int)", ReplayTarget{New: "Shape", Abstract: true}, []JType{TInt}, TVoid, []Case{
		{Args: []Value{"3"}, Observed: []Value{}}, {Args: []Value{"-2"}, Throws: "java.lang.Exception"}})
	add("p.OptionalInt#of(int)", ReplayTarget{Call: "OptionalInt.of"}, []JType{TInt},
		JType{Kind: Ref, Name: "java.util.OptionalInt"}, []Case{{Args: []Value{"7"}, Result: r("val:true|7")}})
	add("p.Builder#add(int)", ReplayTarget{Call: "add", New: "Builder", CtorParams: []JType{TInt}}, []JType{TInt},
		JType{Kind: Ref, Name: "p.Builder"}, []Case{{Ctor: []Value{"1"}, Args: []Value{"2"}, Result: r(SelfResult)},
			{Ctor: []Value{"1"}, Args: []Value{"-2"}, Throws: "java.lang.Exception"}})
	dir := t.TempDir()
	source := replayFixture + "\n" + strings.Join(replays, "\n\n") + "\n"
	if err := os.WriteFile(filepath.Join(dir, "fixture.d"), []byte(source), 0o644); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(dir, "main.d"), []byte("import fixture;\nvoid main() {}\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	for _, c := range compilers {
		out, err := exec.Command(c, "-unittest", "-preview=dip1000", "-of="+filepath.Join(dir, c),
			filepath.Join(dir, "fixture.d"), filepath.Join(dir, "main.d")).CombinedOutput()
		if err != nil {
			t.Fatalf("%s: %s\n%s", c, out, source)
		}
		if out, err := exec.Command(filepath.Join(dir, c)).CombinedOutput(); err != nil {
			t.Fatalf("%s run: %s\n%s", c, out, source)
		}
	}
}

func doubles1(v float64) Value { return doubles(v)[0] }

// TestInterfaceMenuCompilesInD instantiates every oracle.json "interfaces" construction with the type arguments it
// fits and passes it to a parameter of its D type, against flint:java's own List, Map and functional interfaces.
func TestInterfaceMenuCompilesInD(t *testing.T) {
	compilers := dCompilers(t)
	describe := exec.Command("dub", "describe", ":java", "--import-paths")
	describe.Dir = tables.Root()
	paths, err := describe.Output()
	if err != nil {
		t.Skip("dub describe :java failed: ", err)
	}
	modules := map[string]string{"java.util.List": "flint.java.util.list", "java.util.Collection": "flint.java.util.collection",
		"java.util.Set": "flint.java.util.set", "java.util.Map": "flint.java.util.map",
		"java.util.function.Function":   "flint.java.util.function_.function_",
		"java.util.function.BiFunction": "flint.java.util.function_",
		"java.util.function.Supplier":   "flint.java.util.function_.supplier",
		"java.util.function.Predicate":  "flint.java.util.function_",
		"java.util.Comparator":          "flint.java.util.comparator",
		"java.util.function.Consumer":   "flint.java.util.function_.consumer",
		"java.util.function.BiConsumer": "flint.java.util.function_"}
	dOf := map[string]string{"java.lang.String": "string", "java.lang.Integer": "int", "*": "string"}
	var b strings.Builder
	b.WriteString("module menu;\n\n@safe:\n\n")
	n := 0
	for _, row := range tables.T().Oracle.Interfaces {
		module := modules[row.Java]
		if module == "" {
			t.Fatalf("no D module for %s: add it to the test", row.Java)
		}
		simple := row.Java[strings.LastIndex(row.Java, ".")+1:]
		for _, sample := range row.Samples {
			when := sample.When
			if len(when) == 0 {
				when = make([]string, row.Arity)
				for i := range when {
					when[i] = "*"
				}
			}
			var java, d []string
			for _, w := range when {
				arg := w
				if w == "*" {
					arg = "java.lang.String"
				}
				java, d = append(java, arg), append(d, dOf[w])
			}
			name := GenericName(row.Java, java)
			dType := simple + "!(" + strings.Join(d, ", ") + ")"
			value := InterfaceValue(name, sample.Java)
			expr, err := interfaceD(value, dType)
			if err != nil {
				t.Fatal(err)
			}
			n++
			b.WriteString("void take" + strconv.Itoa(n) + "(" + dType + " x)\n{\n}\n\nunittest\n{\n")
			b.WriteString("    import " + module + " : " + simple + ";\n")
			b.WriteString(sampleImports([]Case{{Args: []Value{value}}}))
			b.WriteString("    take" + strconv.Itoa(n) + "(" + expr + ");\n}\n\n")
		}
	}
	var imports strings.Builder
	for java, module := range modules {
		imports.WriteString("import " + module + " : " + java[strings.LastIndex(java, ".")+1:] + ";\n")
	}
	text := strings.Replace(b.String(), "@safe:\n", imports.String()+"\n@safe:\n", 1)
	dir := t.TempDir()
	if err := os.WriteFile(filepath.Join(dir, "menu.d"), []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
	for _, c := range compilers {
		args := []string{"-o-", "-unittest", "-preview=dip1000"}
		for _, p := range strings.Fields(string(paths)) {
			args = append(args, "-I"+p)
		}
		out, err := exec.Command(c, append(args, filepath.Join(dir, "menu.d"))...).CombinedOutput()
		if err != nil {
			t.Fatalf("%s: %s\n%s", c, out, text)
		}
	}
}
