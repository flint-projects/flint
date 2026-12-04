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

// minimalFixture holds what std.typecons.BlackHole can't make: constructors with default arguments (R8's file and
// line), R8's two-part no-argument constructor (a template forwarding to a protected one), a protected abstract method, a result class with a member named init, and a String result that holds an
// identity hash.
const minimalFixture = `module minimal;

@safe:

class Params
{
    void init(int x)
    {
    }
}

abstract class Base
{
    string message;

    // R8's two-part no-argument constructor, as the whole-library compile writes a throwable's (C3)
    this()(string file = __FILE__, size_t line = __LINE__)
    {
        this(line, file);
    }

    protected this(size_t line, string file)
    {
        this.line = line;
    }

    size_t line;

    this(string message, string file = __FILE__, size_t line = __LINE__)
    {
        this.message = message;
    }

    protected abstract void engineInit(int size);

    abstract Params engineParams();

    int twice(int x)
    {
        return 2 * x;
    }
}

final class Latch
{
    private int count;

    this(int count = 0)
    {
        this.count = count;
    }

    override string toString() const @trusted
    {
        import std.format : format;

        return format("p.Latch@%x[Count = %d]", cast(size_t) cast(void*) this & 0xffff_ffff, count);
    }

    static string describe()
    {
        return (new Latch).toString();
    }
}
`

// TestOwnMinimalSubclassAndIdentityMaskRunInD: the oracle's own minimal subclass forwards constructors with default
// arguments and implements protected abstract methods; a String result with an identity hash compares with the hash
// masked, and a different class name or text still fails.
func TestOwnMinimalSubclassAndIdentityMaskRunInD(t *testing.T) {
	compilers := dCompilers(t)
	r := func(v string) *Value { return &v }
	exception := func(string) (string, error) { return "Exception", nil }
	str := func(s string) Value {
		var units []uint16
		for _, c := range s {
			units = append(units, uint16(c))
		}
		return StringValue(units)
	}
	run := func(latch string) map[string]string {
		var replays []string
		add := func(element string, target ReplayTarget, params []JType, returns JType, cases []Case) {
			text, err := DReplay(element, target, params, returns, cases, exception)
			if err != nil {
				t.Fatal(element, err)
			}
			replays = append(replays, text)
		}
		add("p.Base#<init>(String)", ReplayTarget{New: "Base", Abstract: true, OwnMinimal: true}, []JType{TString},
			TVoid, []Case{{Args: []Value{str("m")}, Observed: []Value{}}})
		add("p.Base#<init>()", ReplayTarget{New: "Base", Abstract: true, OwnMinimal: true}, nil, TVoid,
			[]Case{{Args: []Value{}, Observed: []Value{}}})
		add("p.Base#twice(int)", ReplayTarget{New: "Base", Abstract: true, OwnMinimal: true, Call: "twice",
			CtorParams: []JType{}}, []JType{TInt}, TInt, []Case{{Ctor: []Value{}, Args: []Value{"3"}, Result: r("6")}})
		add("p.Latch#describe()", ReplayTarget{Call: "Latch.describe", MaskIdentity: true}, nil, TString,
			[]Case{{Result: r(str(latch))}})
		// the receiver-bound spelling (a case that also compares the object's fields) is masked too
		add("p.Latch#toString()", ReplayTarget{New: "Latch", Call: "toString", CtorParams: []JType{TInt},
			MaskIdentity: true, Fields: []FieldProbe{{Owner: "p.Latch", Name: "count", DName: "count", Type: TInt,
				Kind: "value"}}}, nil, TString, []Case{{Ctor: []Value{"0"}, Result: r(str(latch)), Fields: []Value{"0"}}})
		// R8's template records the line of the minimal subclass's super() call, not zero
		replays = append(replays, "unittest\n{\n    assert((new "+MinimalSubclass+"!(Base)()).line != 0);\n}")
		dir := t.TempDir()
		source := minimalFixture + MinimalSubclassD + "\n" + strings.Join(replays, "\n\n") + "\n"
		os.WriteFile(filepath.Join(dir, "minimal.d"), []byte(source), 0o644)
		os.WriteFile(filepath.Join(dir, "main.d"), []byte("import minimal;\nvoid main() {}\n"), 0o644)
		out := map[string]string{}
		for _, c := range compilers {
			build, err := exec.Command(c, "-unittest", "-preview=dip1000", "-of="+filepath.Join(dir, c),
				filepath.Join(dir, "minimal.d"), filepath.Join(dir, "main.d")).CombinedOutput()
			if err != nil {
				t.Fatalf("%s: %s\n%s", c, build, source)
			}
			ran, err := exec.Command(filepath.Join(dir, c)).CombinedOutput()
			if out[c] = ""; err != nil {
				out[c] = string(ran) + " "
			}
		}
		return out
	}
	for c, failed := range run("p.Latch@1b6d3586[Count = 0]") {
		if failed != "" {
			t.Fatalf("%s: another run's identity hash must compare equal: %s", c, failed)
		}
	}
	for _, latch := range []string{"p.Other@1b6d3586[Count = 0]", "p.Latch@1b6d3586[Count = 1]"} {
		for c, failed := range run(latch) {
			if failed == "" {
				t.Fatalf("%s: %q must still fail: only the hash is masked", c, latch)
			}
		}
	}
}

func TestMaskIdentityKeepsClassNamesAndPlainText(t *testing.T) {
	for in, want := range map[string]string{
		"java.util.concurrent.Semaphore@723df018[Permits = 0]": "java.util.concurrent.Semaphore@#[Permits = 0]",
		"a@b.c":            "", // an address: no qualified name before the '@', a dotted name after it
		"user@x.org":       "",
		"p.Q@b.c":          "",
		"p.X@1f":           "p.X@#",
		"X@1f":             "", // an unqualified name
		"x @12":            "", // no class name before '@'
		"p.X@123456789abc": "", // longer than an int's hex
		"p.A$B@0":          "p.A$B@#",
	} {
		v := StringValue(utf16Units(in))
		got, ok := maskedIdentity(v)
		if want == "" {
			if ok {
				t.Errorf("%q was masked: %q", in, got)
			}
			continue
		}
		if !ok || got != StringValue(utf16Units(want)) {
			t.Errorf("%q: got %q, want %q", in, got, want)
		}
	}
}

func utf16Units(s string) []uint16 {
	var out []uint16
	for _, c := range s {
		out = append(out, uint16(c))
	}
	return out
}
