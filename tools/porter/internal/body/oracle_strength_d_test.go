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

// strengthRuntime stands in for the compiled tree's runtime (<prefix>.internal.throwables and .names).
var strengthRuntime = map[string]string{
	"rt/throwables.d": `module rt.throwables;

@safe:

interface ThrowableMembers
{
    string getMessage();
    Throwable getCause();
}

string javaGetMessage(Throwable t)
{
    if (auto j = cast(ThrowableMembers) t)
        return j.getMessage();
    return t.msg;
}

Throwable javaGetCause(Throwable t)
{
    if (auto j = cast(ThrowableMembers) t)
        return j.getCause();
    return t.next;
}
`,
	"rt/names.d": `module rt.names;

@safe:

string javaClassName(string d) pure nothrow
{
    return d.length > 9 && d[0 .. 9] == "strength." ? "p." ~ d[9 .. $] : d;
}

/// The tree's javaNameOf (CL70) reads javac's binary name; here the D class name's Java form stands in for it.
string javaNameOf(Object o) pure nothrow
{
    return javaClassName(typeid(o).name);
}
`,
}

// strengthFixture has what the stronger evidence reads: a throwable's message and cause, an array a void body fills,
// and a static a static body counts with.
const strengthFixture = `module strength;

@safe:

class Failure : Exception
{
    this(string message, Throwable cause = null, string file = __FILE__, size_t line = __LINE__)
    {
        super(message is null ? null : message ~ (MUTATE_MESSAGE ? "!" : ""), file, line, cause);
    }
}

enum MUTATE_MESSAGE = false;
enum MUTATE_FILL = false;
enum MUTATE_COUNT = false;

final class Arrays
{
    static void halve(double[] a)
    {
        foreach (ref x; a)
            x /= 2;
    }

    static void fill(int[] a, int v)
    {
        foreach (i; 0 .. a.length)
            a[i] = MUTATE_FILL && i == a.length - 1 ? v + 1 : v;
    }
}

enum MUTATE_MARK = false;
enum MUTATE_INNER = false;
enum MUTATE_THROW = false;

final class Holder
{
    private Point point;

    void set(int x)
    {
        point = Point.of(MUTATE_INNER ? x + 1 : x);
    }

    static int refuse()
    {
        throw new Exception(MUTATE_THROW ? "nope" : "no");
    }
}

final class Point
{
    private int x;

    private this(int x)
    {
        this.x = x;
    }

    static Point of(int x)
    {
        return new Point(x);
    }

    int getX()
    {
        return x;
    }

    static int twice(Point p)
    {
        return 2 * p.x;
    }
}

final class Stream
{
    private int pos;
    private int mark;

    this(int offset)
    {
        pos = offset;
        mark = offset;
    }

    int read()
    {
        return pos++;
    }

    void markHere(int limit)
    {
        if (!MUTATE_MARK)
            mark = pos;
    }
}

final class Counter
{
    private static int count;

    static void bump()
    {
        if (!MUTATE_COUNT)
            count++;
    }
}
`

// TestStrongerEvidenceRunsInD: a constructed throwable's message, cause and class, an array a void body writes and a
// static a static body writes compare on DMD and LDC, and the mutations coordinator round 4 names fail: a dropped
// message, a wrong array element, a skipped static write.
func TestStrongerEvidenceRunsInD(t *testing.T) {
	compilers := dCompilers(t)
	r := func(v string) *Value { return &v }
	str := func(s string) Value { return StringValue(utf16Units(s)) }
	exception := func(string) (string, error) { return "Exception", nil }
	ints := JType{Kind: Array, Elem: &TInt}
	doubles := JType{Kind: Array, Elem: &TDouble}
	throwable := []FieldProbe{
		{Owner: ThrowableState, Name: "message", DName: "rt", Type: TString, Kind: "string"},
		{Owner: ThrowableState, Name: "cause", DName: "rt", Type: JType{Kind: Ref, Name: "java.lang.Throwable"}, Kind: "ref"},
		{Owner: ThrowableState, Name: "class", DName: "rt", Type: TString, Kind: "string"},
	}
	count := []FieldProbe{{Owner: "p.Counter", Name: "count", DName: "count", Type: TInt, Kind: "value",
		DClass: "Counter"}}
	replays := func() string {
		var out []string
		add := func(element string, target ReplayTarget, params []JType, returns JType, cases []Case) {
			text, err := DReplay(element, target, params, returns, cases, exception)
			if err != nil {
				t.Fatal(element, err)
			}
			out = append(out, text)
		}
		add("p.Failure#<init>(String)", ReplayTarget{New: "Failure", Fields: throwable}, []JType{TString}, TVoid,
			[]Case{{Args: []Value{str("m")}, Observed: []Value{}, Fields: []Value{str("m"), "null", str("p.Failure")}}})
		add("p.Arrays#fill(int[],int)", ReplayTarget{Call: "Arrays.fill", ArgEffects: true}, []JType{ints, TInt}, TVoid,
			[]Case{{Args: []Value{"[0,0,0]", "7"}, Result: r("void"), ArgsAfter: []Value{"[7,7,7]", "-"}}})
		add("p.Arrays#halve(double[])", ReplayTarget{Call: "Arrays.halve", ArgEffects: true}, []JType{doubles}, TVoid,
			[]Case{{Args: []Value{"[" + doubles1(2) + "]"}, Result: r("void"), ArgsAfter: []Value{"[" + doubles1(1) + "]"}}})
		// a receiver advanced once first (Prep): mark then moves, where on a fresh object it equals what it was
		marks := []FieldProbe{{Owner: "p.Stream", Name: "mark", DName: "mark", Type: TInt, Kind: "value"}}
		add("p.Stream#markHere(int)", ReplayTarget{New: "Stream", Call: "markHere", CtorParams: []JType{TInt},
			Fields: marks, Prep: "read()"}, []JType{TInt}, TVoid, []Case{
			{Ctor: []Value{"1"}, Args: []Value{"5"}, Result: r("void"), Fields: []Value{"1"}},
			{Ctor: []Value{"1"}, Args: []Value{"5"}, Result: r("void"), Fields: []Value{"2"}, Prepared: true}})
		// a receiver a static factory makes, and an object sample passed as an argument
		add("p.Point#getX()", ReplayTarget{New: "Point", Factory: "of", Call: "getX", CtorParams: []JType{TInt}}, nil,
			TInt, []Case{{Ctor: []Value{"5"}, Result: r("5")}})
		point := JType{Kind: Ref, Name: "p.Point"}
		add("p.Point#twice(Point)", ReplayTarget{Call: "Point.twice", Names: map[string]string{"p.Point": "Point"}},
			[]JType{point}, TInt, []Case{{Args: []Value{NewValue{Type: "p.Point", Params: []JType{TInt},
				Args: []Value{"3"}}.Value()}, Result: r("6")}})
		// a field of the object a reference field holds (FieldProbe.Parent)
		pointField := FieldProbe{Owner: "p.Holder", Name: "point", DName: "point", Type: point, Kind: "ref"}
		add("p.Holder#set(int)", ReplayTarget{New: "Holder", Call: "set", CtorParams: []JType{},
			Fields: []FieldProbe{pointField, {Owner: "p.Point", Name: "x", DName: "x", Type: TInt, Kind: "value",
				Parent: &pointField}}}, []JType{TInt}, TVoid,
			[]Case{{Ctor: []Value{}, Args: []Value{"4"}, Result: r("void"), Fields: []Value{"ref", "4"}}})
		// a sole throw: class and message (ReplayTarget.MessageRuntime)
		add("p.Holder#refuse()", ReplayTarget{Call: "Holder.refuse", MessageRuntime: "rt"}, nil, TInt,
			[]Case{{Throws: "java.lang.Exception", ThrowsMessage: str("no")}})
		// an object sample built from its parts (ExprValue)
		add("p.Point#twice(Point) (expr)", ReplayTarget{Call: "Point.twice"}, []JType{point}, TInt,
			[]Case{{Args: []Value{ExprValue("p.Point", "x", "Point.of(5)")}, Result: r("10")}})
		add("p.Counter#bump()", ReplayTarget{Call: "Counter.bump", Statics: count}, nil, TVoid,
			[]Case{{Result: r("void"), StaticsBefore: []Value{"41"}, Statics: []Value{"42"}}})
		return strings.Join(out, "\n\n")
	}()
	run := func(mutation string) map[string]string {
		dir := t.TempDir()
		source := strings.Replace(strengthFixture, "enum "+mutation+" = false;", "enum "+mutation+" = true;", 1) +
			"\n" + replays + "\n"
		files := map[string]string{"strength.d": source, "main.d": "import strength;\nvoid main() {}\n"}
		for name, text := range strengthRuntime {
			files[name] = text
		}
		var paths []string
		for name, text := range files {
			path := filepath.Join(dir, name)
			os.MkdirAll(filepath.Dir(path), 0o755)
			if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
				t.Fatal(err)
			}
			paths = append(paths, path)
		}
		out := map[string]string{}
		for _, c := range compilers {
			args := append([]string{"-unittest", "-preview=dip1000", "-I" + dir, "-of=" + filepath.Join(dir, c)}, paths...)
			if build, err := exec.Command(c, args...).CombinedOutput(); err != nil {
				t.Fatalf("%s: %s\n%s", c, build, source)
			}
			ran, err := exec.Command(filepath.Join(dir, c)).CombinedOutput()
			if out[c] = ""; err != nil {
				out[c] = string(ran) + " "
			}
		}
		return out
	}
	for c, failed := range run("NONE") {
		if failed != "" {
			t.Fatalf("%s: Temurin's state must compare equal: %s\n%s", c, failed, replays)
		}
	}
	for mutation, want := range map[string]string{
		"MUTATE_MESSAGE": "oracle: field #throwable.message",
		"MUTATE_FILL":    "strength.d",
		"MUTATE_COUNT":   "oracle: field p.Counter.count",
		"MUTATE_MARK":    "oracle: field p.Stream.mark differs from Temurin's 2",
		"MUTATE_INNER":   "oracle: field p.Point.x differs from Temurin's 4",
		"MUTATE_THROW":   "oracle: the message differs from Temurin's",
	} {
		for c, failed := range run(mutation) {
			if !strings.Contains(failed, want) {
				t.Fatalf("%s: %s must fail its replay (%s): %q", c, mutation, want, failed)
			}
		}
	}
}

// TestEvidenceClassifiesWhatAReplayCompared: a result, an object's or argument's state, only exceptions, or only a
// constructor not throwing.
func TestEvidenceClassifiesWhatAReplayCompared(t *testing.T) {
	r := func(v string) *Value { return &v }
	ints := JType{Kind: Array, Elem: &TInt}
	for _, tc := range []struct {
		target  ReplayTarget
		params  []JType
		returns JType
		cases   []Case
		want    string
	}{
		{ReplayTarget{Call: "f"}, []JType{TInt}, TInt, []Case{{Args: []Value{"1"}, Result: r("2")}}, "result"},
		{ReplayTarget{Call: "f"}, []JType{TInt}, TInt, []Case{{Args: []Value{"1"}, Throws: "java.lang.Exception"}},
			"exception"},
		{ReplayTarget{Call: "f"}, []JType{TInt}, TVoid, []Case{{Args: []Value{"1"}, Result: r("void")}}, "exception"},
		{ReplayTarget{Call: "f", ArgEffects: true}, []JType{ints}, TVoid,
			[]Case{{Args: []Value{"[1]"}, Result: r("void"), ArgsAfter: []Value{"[2]"}}}, "effects"},
		{ReplayTarget{New: "C"}, []JType{TInt}, TVoid, []Case{{Args: []Value{"1"}, Observed: []Value{}}}, "construction"},
		{ReplayTarget{New: "C", Fields: []FieldProbe{{Kind: "value", Type: TInt}}}, []JType{TInt}, TVoid,
			[]Case{{Args: []Value{"1"}, Observed: []Value{}, Fields: []Value{"1"}}}, "effects"},
	} {
		if got, _ := Evidence(tc.target, tc.params, tc.returns, tc.cases); got != tc.want {
			t.Errorf("%+v: got %s, want %s", tc.target, got, tc.want)
		}
	}
}
