// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"flint/tools/porter/internal/ir"
)

// round11Compilers are the D compilers on PATH.
func round11Compilers(t *testing.T) []string {
	var compilers []string
	for _, c := range []string{"dmd", "ldc2"} {
		if _, err := exec.LookPath(c); err == nil {
			compilers = append(compilers, c)
		}
	}
	if len(compilers) == 0 {
		t.Skip("neither dmd nor ldc2 is on PATH")
	}
	return compilers
}

// round11Run writes files into a scratch directory and runs t/use.d's unittests on each compiler.
func round11Run(t *testing.T, files map[string]string) {
	compilers := round11Compilers(t)
	dir := t.TempDir()
	for path, text := range files {
		if err := os.MkdirAll(filepath.Join(dir, filepath.Dir(path)), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(dir, path), []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	for _, c := range compilers {
		cmd := exec.Command(c, "-I.", "-i=t", "-preview=dip1000", "-unittest", "-main", "-run", "t/use.d")
		cmd.Dir = dir
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Errorf("%s: %v\n%s", c, err, out)
		}
	}
}

// round11Exception is a compiled-style exception class module.
func round11Exception(name string) string {
	return "module t." + strings.ToLower(name) + ";\n@safe:\nclass " + name + " : Exception\n{\n    this(string m) pure nothrow\n" +
		"    {\n        super(m);\n    }\n}\n"
}

// round11Strings is the runtime strings module's javaString for the integral types the checks print.
const round11Strings = "module t.internal.strings;\n@safe:\nstring javaString(long v) pure nothrow\n{\n" +
	"    if (v == 0)\n        return \"0\";\n    char[24] d;\n    size_t at = d.length;\n    bool neg = v < 0;\n" +
	"    ulong u = neg ? -v : v;\n    while (u > 0)\n    {\n        d[--at] = cast(char)('0' + u % 10);\n        u /= 10;\n    }\n" +
	"    if (neg)\n        d[--at] = '-';\n    return d[at .. $].idup;\n}\n"

// CL100: the runtime's Preconditions checks give OpenJDK 21's results and outOfBoundsMessage texts, the exception
// class the formatter's template argument names; on DMD and LDC.
func TestPreconditionsChecksRunInD(t *testing.T) {
	text := preconditionsText("t.internal.", [2]string{"t.aioobe", "AIOOBE"}, [2]string{"t.sioobe", "SIOOBE"},
		[2]string{"t.ioobe", "IOOBE"})
	if !strings.Contains(text, "T javaCheckFromIndexSize(string kind, T)(T fromIndex, T size, T length) pure") {
		t.Fatal("javaCheckFromIndexSize's signature")
	}
	use := `module t.use;
import t.internal.preconditions;
import t.aioobe : AIOOBE;
import t.sioobe : SIOOBE;
import t.ioobe : IOOBE;
@safe unittest
{
    assert(javaCheckIndex!"IOOBE"(2, 3) == 2);
    assert(javaCheckFromToIndex!"AIOOBE"(1, 3, 3) == 1);
    assert(javaCheckFromIndexSize!"AIOOBE"(0, 0, 0) == 0);
    assert(javaCheckFromIndexSize!"AIOOBE"(3L, 4L, 7L) == 3);
    string caught(E)(void delegate() @safe f)
    {
        try
            f();
        catch (E e)
            return e.msg;
        return null;
    }
    assert(caught!AIOOBE({ javaCheckFromIndexSize!"AIOOBE"(2, 5, 3); }) == "Range [2, 2 + 5) out of bounds for length 3");
    assert(caught!AIOOBE({ javaCheckFromIndexSize!"AIOOBE"(-1, 0, 3); }) == "Range [-1, -1 + 0) out of bounds for length 3");
    assert(caught!AIOOBE({ javaCheckFromIndexSize!"AIOOBE"(1, int.max, 3); }) == "Range [1, 1 + 2147483647) out of bounds for length 3");
    assert(caught!SIOOBE({ javaCheckFromToIndex!"SIOOBE"(2, 1, 3); }) == "Range [2, 1) out of bounds for length 3");
    assert(caught!IOOBE({ javaCheckIndex!"IOOBE"(3, 3); }) == "Index 3 out of bounds for length 3");
    assert(caught!IOOBE({ javaCheckIndex!"IOOBE"(-1L, 3L); }) == "Index -1 out of bounds for length 3");
}
`
	round11Run(t, map[string]string{
		"t/internal/preconditions.d": text,
		"t/internal/strings.d":       round11Strings,
		"t/aioobe.d":                 round11Exception("AIOOBE"),
		"t/sioobe.d":                 round11Exception("SIOOBE"),
		"t/ioobe.d":                  round11Exception("IOOBE"),
		"t/use.d":                    use,
	})
}

// CL97: the runtime's javaCast is the value itself for an upcast (an erased field read where the instance is the
// erasure: no dynamic cast, nothing thrown, nothrow inferred) and still Java's checked downcast otherwise; CL101's
// MemorySegment is a class nothing outside its module can make.
func TestCastUpcastAndSegments(t *testing.T) {
	casts := castsText("t.internal.", "t.cce", "CCE")
	if !strings.Contains(casts, "static if (is(S : T))") {
		t.Fatal("no upcast path")
	}
	use := `module t.use;
import t.internal.casts : javaCast;
import t.internal.segments : MemorySegment;
import t.object : Object_;
import t.cce : CCE;
class A : Object_
{
}
class B : Object_
{
}
@safe unittest
{
    Object_ o = new A;
    assert(javaCast!(Object_)(o, "java.lang.Object") is o);
    static assert(__traits(compiles, () nothrow @nogc { cast(void) javaCast!(Object_)(o, "java.lang.Object"); }));
    assert(javaCast!(A)(o, "a.A") is o);
    assert(javaCast!(B)(cast(Object_) null, "a.B") is null);
    bool threw;
    try
        javaCast!(B)(o, "a.B");
    catch (CCE)
        threw = true;
    assert(threw);
    static assert(!__traits(compiles, new MemorySegment()));
    MemorySegment segment;
    assert(segment is null);
}
`
	round11Run(t, map[string]string{
		"t/internal/casts.d":    casts,
		"t/internal/segments.d": segmentsText("t.internal.", "t.object", "Object_"),
		"t/internal/names.d": "module t.internal.names;\n@safe:\nstring javaNameOf(Object o) pure nothrow\n{\n" +
			"    return typeid(o).name;\n}\n",
		"t/object.d": "module t.object;\n@safe:\nclass Object_\n{\n}\n",
		"t/cce.d":    round11Exception("CCE"),
		"t/use.d":    use,
	})
}

// CL55 with CL97: a constructor whose body converts a type variable is under static if, and its stub branch calls
// the base constructor after the throw (CL13's base call), as D wants on every path.
func TestObjectConditionalConstructorCallsItsBase(t *testing.T) {
	m := &ir.Node{K: "Method", Role: "ctor", Element: "a.View#<init>(Map,Object)",
		Facts: map[string]string{objectIfFact: "is(V : Object_) || is(V == interface)",
			objectIfBaseFact: "super(defaultOf!(Map!(K, V))());"},
		Body: &ir.Node{K: "Block"}}
	text := (&Printer{}).functionBody(m, (&locals{}).method(m))
	for _, want := range []string{"static if (is(V : Object_) || is(V == interface))", "auto stub_ = compilerStub(",
		"if (stub_ !is null) // always: D wants the base call on a path", "super(defaultOf!(Map!(K, V))());"} {
		if !strings.Contains(text, want) {
			t.Fatalf("missing %q:\n%s", want, text)
		}
	}
	delete(m.Facts, objectIfBaseFact)
	if text := (&Printer{}).functionBody(m, (&locals{}).method(m)); strings.Contains(text, "stub_") {
		t.Fatalf("a base callable without arguments:\n%s", text)
	}
}

// CL97: an erased read's condition is the variable converting to its erasure, as CL55's for a conversion to Object_.
func TestErasedReadCondition(t *testing.T) {
	read := &ir.Node{K: "DCall", Callee: "javaCast!(E)", T: "TE;",
		Facts: map[string]string{ir.ErasedFact: "Ljava/lang/Object;", ir.ErasedDFact: "Object_"}}
	b := &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "Return", X: read}}}
	if got := objectCondition(b); got != "is(E : Object_) || is(E == interface)" {
		t.Fatalf("condition %q", got)
	}
}
