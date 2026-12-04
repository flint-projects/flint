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

// CL74: an enum constructor takes javac's synthetic name and ordinal first and passes them to Enum's constructor (its
// implicit super call) or to the constructor its this(..) delegates to; javac's mandated default constructor becomes
// an ordinary one; each constant's `new` passes its own name and ordinal; a constant with a class body is left alone.
func TestEnumConstructorsTakeNameAndOrdinal(t *testing.T) {
	super := &ir.Node{K: "CtorCall", Kind: "super", Sym: "M:java.lang.Enum.<init>(Ljava/lang/String;I)V", Implicit: true}
	mandated := &ir.Node{K: "Method", Role: "ctor", Origin: "mandated", Body: &ir.Node{K: "Block", Stmts: []*ir.Node{super}}}
	enumConstructor(mandated)
	if mandated.Origin != "" || len(mandated.Params) != 2 || mandated.Params[0].Name != enumNameParam ||
		mandated.Params[1].Type != "I" || len(super.Args) != 2 || super.Implicit ||
		super.Args[0].Local != mandated.Params[0].Local || super.Args[1].Local != mandated.Params[1].Local {
		t.Fatalf("mandated: %+v %+v", mandated.Params, super)
	}
	// a constructor with a parameter and a local: the synthetic locals come after every local it numbers
	this := &ir.Node{K: "CtorCall", Kind: "this", Args: []*ir.Node{{K: "Local", Local: "L1"}}}
	own := &ir.Node{K: "Method", Role: "ctor", Params: []*ir.Node{{K: "Param", Local: "L1", Name: "s", Type: "J"}},
		Body: &ir.Node{K: "Block", Stmts: []*ir.Node{this, {K: "Var", Local: "L2"}}}}
	enumConstructor(own)
	if len(own.Params) != 3 || own.Params[0].Local != "L3" || own.Params[1].Local != "L4" || own.Params[2].Name != "s" ||
		len(this.Args) != 3 || this.Args[0].Local != "L3" || this.Args[2].Local != "L1" {
		t.Fatalf("delegating: %+v %+v", own.Params, this.Args)
	}
	enumConstructor(own) // done once
	if len(own.Params) != 3 {
		t.Fatal("parameters added twice")
	}
	n := &ir.Node{K: "New", Args: []*ir.Node{{K: "Lit", T: "J", C: "1"}}}
	enumConstantArgs(n, "NANOSECONDS", 0)
	if len(n.Args) != 3 || n.Args[0].C != ir.StringConst("NANOSECONDS") || n.Args[1].C != "0" || n.Args[2].C != "1" {
		t.Fatalf("constant: %+v", n.Args)
	}
	body := &ir.Node{K: "New", Decl: &ir.Node{K: "Type"}}
	enumConstantArgs(body, "A", 1)
	if len(body.Args) != 0 {
		t.Fatal("a constant with a class body changed")
	}
}

// CL75: which pending reasons a run-time static lifts, and a static block that writes another class's static.
func TestRuntimeInitSelection(t *testing.T) {
	for why, want := range map[string]bool{
		"a constant whose initializer is not a literal (B45: the class has a static initializer block (O13's guard))": true,
		"a constant whose initializer is not a literal (B45: no initializer)":                                         true,
		"a constant whose initializer is not a literal (B45: a primitive or String (O13's guard))":                    true,
		"B45: its constructor isn't pure nothrow (CL17)":                                                              true,
		"mutable static state": true,
		"a constant whose initializer is not a literal (B45: an interface's field)": false,
		"type sun.util.locale.BaseLocale is not mapped to a D symbol":               false,
		"templated storage (jdk-port rule 3): a field over T":                       false,
	} {
		if got := clinitLifts(why); got != want {
			t.Errorf("clinitLifts(%q) = %v", why, got)
		}
	}
	self := &ir.Node{K: "Type", Sym: "T:a.A"}
	own := &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "ExprStmt", X: &ir.Node{K: "Assign",
		Lhs: &ir.Node{K: "GetStatic", Sym: "F:a.A.x:I"}}}}}
	if got := foreignStaticWrite(self, own); got != "" {
		t.Fatalf("own static: %q", got)
	}
	other := &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "ExprStmt", X: &ir.Node{K: "IncDec",
		X: &ir.Node{K: "GetStatic", Sym: "F:a.B.count:I"}}}}}
	if got := foreignStaticWrite(self, other); got != "a.B.count" {
		t.Fatalf("another class's static: %q", got)
	}
}

// The runtime's classinit, with a class printed in CL75's form, runs on DMD and LDC: the initializer runs once, in
// order, a read during it (the same thread's recursion) sees the statics as they are, the superclass initializes
// first, two threads that race see one initialization, and a failed initializer throws ExceptionInInitializerError,
// then NoClassDefFoundError on every later use, while a compiled Error passes as it is.
func TestClassInitRunsInD(t *testing.T) {
	var compilers []string
	for _, c := range []string{"dmd", "ldc2"} {
		if _, err := exec.LookPath(c); err == nil {
			compilers = append(compilers, c)
		}
	}
	if len(compilers) == 0 {
		t.Skip("neither dmd nor ldc2 is on PATH")
	}
	root := repoRoot(t)
	dir := t.TempDir()
	errors := "module t.errors;\n@safe:\nclass Error_ : Exception\n{\n    this(string m = null) pure nothrow\n    {\n" +
		"        super(m);\n    }\n}\nclass ExceptionInInitializerError : Error_\n{\n    Throwable cause;\n\n" +
		"    this(Throwable cause) pure nothrow\n    {\n        this.cause = cause;\n    }\n}\n" +
		"class NoClassDefFoundError : Error_\n{\n    this(string m) pure nothrow\n    {\n        super(m);\n    }\n}\n" +
		"class UnsupportedOperationException : Exception\n{\n    this(string m) pure nothrow\n    {\n        super(m);\n    }\n}\n"
	// one class in the printed form: an initializer that records its order and reads its own static (recursion)
	class := func(name, super, body, attrs string, fields ...string) string {
		var decl, acc []string
		for _, f := range fields {
			decl = append(decl, "    int "+f+";")
			acc = append(acc, "static ref int "+f+"() @property"+attrs+"\n{\n    return statics_."+f+";\n}")
		}
		ext := ""
		if super != "" {
			ext = " : " + super
		}
		rc := &runtimeClass{lt: &libType{id: "t." + name}}
		text := runtimeFormText(rc, strings.Join(decl, "\n"), map[bool]string{true: super + ".javaInitialize_();\n", false: ""}[super != ""],
			attrs != "")
		return "class " + name + ext + "\n{\n" + Indented("    "+strings.Join(acc, "\n\n")+"\n\n"+text, "    ") +
			"\n\n    private static void clinit_()" + attrs + "\n    {\n" + body + "    }\n}\n"
	}
	use := "module t.use;\nimport flint.conc.slot : ProcessSlot;\nimport t.internal.classinit : ClassInit, ClassEntry, " +
		"javaCompilerStub, javaInitializerError, javaNoClassDefFoundError;\nimport t.errors;\n@safe:\n\n" +
		"shared int runs, order, stubRuns;\n\n" +
		class("Base", "", "        runs.atomicAdd(1);\n        first = order.atomicAdd(1);\n", " nothrow", "first") + "\n" +
		class("Derived", "Base", "        second = order.atomicAdd(1);\n        // recursion: the same thread's read sees 0\n"+
			"        seen = Derived.seen + second + 100;\n", " nothrow", "second", "seen") + "\n" +
		class("Broken", "", "        value = 1;\n        throw new Exception(\"boom\");\n", "", "value") + "\n" +
		class("Fatal", "", "        throw new Error_(\"fatal\");\n", "", "value") + "\n" +
		class("Stubbed", "", "        if (stubRuns.atomicAdd(1) == 0)\n            throw new UnsupportedOperationException(\"compiler: x\");\n"+
			"        value = 7;\n", "", "value") + "\n" +
		"int atomicAdd(ref shared int x, int d) @trusted nothrow\n{\n    import core.atomic : atomicOp;\n\n" +
		"    return atomicOp!\"+=\"(x, d) - d;\n}\n\n" +
		"@system unittest\n{\n    import core.thread : Thread;\n\n" +
		"    auto racer = new Thread({ cast(void) Derived.second; });\n    racer.start();\n" +
		"    const second = Derived.second;\n    racer.join();\n" +
		"    assert(runs == 1);\n    assert(Base.first == 0 && second == 1 && Derived.second == 1);\n" +
		"    assert(Derived.seen == 101);\n" +
		"    try\n    {\n        cast(void) Broken.value;\n        assert(0);\n    }\n" +
		"    catch (ExceptionInInitializerError e)\n        assert(e.cause.msg == \"boom\");\n" +
		"    foreach (i; 0 .. 2)\n    {\n        try\n        {\n            Broken.value = 2;\n            assert(0);\n        }\n" +
		"        catch (NoClassDefFoundError e)\n            assert(e.msg == \"Could not initialize class t.Broken\");\n    }\n" +
		"    try\n    {\n        cast(void) Fatal.value;\n        assert(0);\n    }\n" +
		"    catch (ExceptionInInitializerError e)\n        assert(0);\n" +
		"    catch (Error_ e)\n        assert(e.msg == \"fatal\");\n" +
		"    // a compiler stub leaves the class uninitialized: the next use runs the initializer again\n" +
		"    try\n    {\n        cast(void) Stubbed.value;\n        assert(0);\n    }\n" +
		"    catch (UnsupportedOperationException e)\n        assert(e.msg == \"compiler: x\");\n" +
		"    assert(Stubbed.value == 7 && stubRuns == 2);\n}\n"
	files := map[string]string{
		"t/internal/classinit.d": classInitText("t.internal.", "t.errors", "Error_", "t.errors",
			"ExceptionInInitializerError", "t.errors", "NoClassDefFoundError", "t.errors",
			"UnsupportedOperationException"),
		"t/errors.d": errors,
		"t/use.d":    use,
	}
	for path, text := range files {
		if err := os.MkdirAll(filepath.Join(dir, filepath.Dir(path)), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(dir, path), []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	for _, c := range compilers {
		args := []string{"-I."}
		sources, _ := filepath.Glob(filepath.Join(root, "packages", "*", "source"))
		for _, s := range sources {
			args = append(args, "-I"+s)
		}
		cmd := exec.Command(c, append(args, "-i", "-preview=dip1000", "-unittest", "-main", "-run", "t/use.d")...)
		cmd.Dir = dir
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Errorf("%s: %v\n%s\n%s", c, err, out, use)
		}
	}
}

// CL80: an integral constant widened to float or double is cast in library mode: D converts one implicitly only when
// its value is exact, and otherwise resolves the call to another overload (Hashtable's Math.min(initialCapacity *
// loadFactor, MAX_ARRAY_SIZE + 1) took min(double, double), so the threshold was 2147483640, not Java's 2147483647).
func TestIntegralConstantWidenedToFloatIsCast(t *testing.T) {
	sum := &ir.Node{K: "Binary", Op: "+", T: "I", L: &ir.Node{K: "Lit", T: "I", C: "2147483639"},
		R: &ir.Node{K: "Lit", T: "I", C: "1"}}
	conv := &ir.Node{K: "Conv", Kind: "widen", T: "F", X: sum}
	if got := (&Printer{Library: true}).expr(conv, nil).text; !strings.HasPrefix(got, "cast(float) (") {
		t.Fatalf("library: %q", got)
	}
	if got := (&Printer{}).expr(conv, nil).text; strings.Contains(got, "cast") {
		t.Fatalf("emit mode changed: %q", got)
	}
	local := &ir.Node{K: "Conv", Kind: "widen", T: "D", X: &ir.Node{K: "Local", Local: "L1", T: "I"}}
	if integralConstant(local.X) {
		t.Fatal("a local is no constant")
	}
}
