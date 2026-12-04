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

// CL87: a for's several declarations are one D declaration of their D type, and several expression initializers a
// comma expression; both keep Java's left-to-right order.
func TestForWithSeveralInitializersPrints(t *testing.T) {
	lit := func(v string) *ir.Node { return &ir.Node{K: "Lit", T: "I", C: v} }
	i := &ir.Node{K: "Var", Name: "i", DName: "i", DType: "int", Local: "L1", Init: lit("0")}
	n := &ir.Node{K: "Var", Name: "n", DName: "n", DType: "int", Local: "L2", Init: lit("10")}
	loop := &ir.Node{K: "For", Inits: []*ir.Node{i, n},
		Cond: &ir.Node{K: "Binary", Op: "<", L: &ir.Node{K: "Local", Local: "L1", T: "I"}, R: &ir.Node{K: "Local",
			Local: "L2", T: "I"}, T: "Z"},
		Body: &ir.Node{K: "Block"}}
	m := &ir.Node{K: "Method", Element: "p.C#f()", Body: &ir.Node{K: "Block", Stmts: []*ir.Node{loop}}}
	text := (&Printer{}).functionBody(m, (&locals{}).method(m))
	if !strings.Contains(text, "for (int i = 0, n = 10; i < n; )") {
		t.Fatalf("declarations:\n%s", text)
	}
	a := &ir.Node{K: "ExprStmt", X: &ir.Node{K: "Assign", Lhs: &ir.Node{K: "Local", Local: "L1", T: "I"}, Rhs: lit("1"),
		T: "I"}}
	b := &ir.Node{K: "ExprStmt", X: &ir.Node{K: "Assign", Lhs: &ir.Node{K: "Local", Local: "L2", T: "I"}, Rhs: lit("2"),
		T: "I"}}
	loop.Inits = []*ir.Node{a, b}
	m.Body.Stmts = []*ir.Node{i, n, loop}
	text = (&Printer{}).functionBody(m, (&locals{}).method(m))
	if !strings.Contains(text, "for (i = 1, n = 2; i < n; )") {
		t.Fatalf("expressions:\n%s", text)
	}
}

// CL88: the runtime's javaStore(array, index, value) stores in Java's order (JLS 15.26.1): the index expression's
// effect and the value's happen before the index check, so an out-of-bounds store still evaluated both; on DMD and LDC.
func TestArrayStoreRunsInJavasOrder(t *testing.T) {
	var compilers []string
	for _, c := range []string{"dmd", "ldc2"} {
		if _, err := exec.LookPath(c); err == nil {
			compilers = append(compilers, c)
		}
	}
	if len(compilers) == 0 {
		t.Skip("neither dmd nor ldc2 is on PATH")
	}
	if !strings.Contains(arrayStoreText("t.internal."), "void javaStore(T, V)(T[] array, int index, V value)") {
		t.Fatal("javaStore's signature")
	}
	dir := t.TempDir()
	files := map[string]string{
		"t/internal/arraystore.d": arrayStoreText("t.internal."),
		"t/internal/arrays.d": "module t.internal.arrays;\n@safe:\nclass AIOOBE : Exception\n{\n    this() pure nothrow\n" +
			"    {\n        super(\"index\");\n    }\n}\nint checkIndex(int index, size_t length) pure\n{\n" +
			"    if (cast(uint) index >= length)\n        throw new AIOOBE;\n    return index;\n}\n",
		"t/use.d": "module t.use;\nimport t.internal.arraystore : javaStore;\nimport t.internal.arrays : AIOOBE;\n" +
			"@safe unittest\n{\n    int calls;\n    int value() { calls++; return 7; }\n    auto a = new int[2];\n" +
			"    int j = 1;\n    javaStore(a, j++, value());\n    assert(a == [0, 7] && j == 2 && calls == 1);\n" +
			"    bool thrown;\n    try\n        javaStore(a, j++, value());\n    catch (AIOOBE)\n        thrown = true;\n" +
			"    assert(thrown && j == 3 && calls == 2 && a == [0, 7]);\n" +
			"    class B\n    {\n    }\n    class C : B\n    {\n    }\n    auto bs = new B[1];\n" +
			"    javaStore(bs, 0, new C);\n    assert(cast(C) bs[0] !is null);\n}\n",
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
		cmd := exec.Command(c, "-I.", "-i=t", "-preview=dip1000", "-unittest", "-main", "-run", "t/use.d")
		cmd.Dir = dir
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Errorf("%s: %v\n%s", c, err, out)
		}
	}
}

// CL86: another compiled class's instance field is read through its D storage when D lets the reader's module see
// it: public from anywhere, package from its D package, private or protected from its own module; a static, a
// pending or an atomic field stays refused.
func TestOtherClassFieldIsVisibleFromTheReader(t *testing.T) {
	plain := &ir.Node{K: "Field", Name: "precision", DName: "precision", Sym: "F:a.b.Ctx.precision:I",
		Element: "a.b.Ctx#precision", Storage: ir.StoragePlain, Mods: []string{"final"}, DMods: []string{"package"}}
	private := &ir.Node{K: "Field", Name: "next", DName: "next", Sym: "F:a.b.Ctx.next:La/b/Ctx;",
		Element: "a.b.Ctx#next", Storage: ir.StoragePlain, Mods: []string{"private"}, DMods: []string{"private"}}
	static := &ir.Node{K: "Field", Name: "ZERO", DName: "ZERO", Sym: "F:a.b.Ctx.ZERO:I", Element: "a.b.Ctx#ZERO",
		Storage: ir.StoragePlain, Mods: []string{"static"}}
	atomic := &ir.Node{K: "Field", Name: "state", DName: "state", Sym: "F:a.b.Ctx.state:I", Element: "a.b.Ctx#state",
		Storage: ir.StorageAtomic}
	ctx := g9Type("Ctx", "class", nil, nil, plain, private, static, atomic)
	ctx.Sym = "T:a.b.Ctx"
	user := g9Type("User", "class", nil, nil)
	user.Sym = "T:a.b.User"
	l := g9Library(ctx, user)
	l.types["a.b.Ctx"].module, l.types["a.b.User"].module = "flint.jdk.a.b.ctx", "flint.jdk.a.b.user"
	if f, r := l.calls.OtherField(user, plain.Sym); r != nil || f.DName != "precision" || !f.Final {
		t.Fatalf("package field from its package: %+v %+v", f, r)
	}
	for _, sym := range []string{private.Sym, static.Sym, atomic.Sym} {
		if f, r := l.calls.OtherField(user, sym); r == nil || r.Form != "field of a reference" {
			t.Fatalf("%s: %+v %+v", sym, f, r)
		}
	}
	l.types["a.b.User"].module = "flint.jdk.a.b.ctx" // a nested class's reader: the same module
	if _, r := l.calls.OtherField(user, private.Sym); r != nil {
		t.Fatalf("private field from its module: %+v", r)
	}
	l.types["a.b.User"].module = "flint.jdk.a.c.user"
	if _, r := l.calls.OtherField(user, plain.Sym); r == nil {
		t.Fatal("package field from another package")
	}
}

// CL94: a throwable constructor without R8's file and line (CL6, CL40) records no position, as CL82's no-argument
// constructor: its super(...) passes null and size_t.max, never its own module's __FILE__ and __LINE__.
func TestConstructorWithoutFileAndLineRecordsNoPosition(t *testing.T) {
	file := &ir.Node{K: "DSym", Callee: "file"}
	line := &ir.Node{K: "DSym", Callee: "line"}
	m := &ir.Node{K: "Method", Role: "ctor", Params: []*ir.Node{{K: "Param", Name: "detail"}, {K: "Param", Name: "code"}},
		Body: &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "CtorCall", Kind: "super",
			Args: []*ir.Node{{K: "Local", Local: "L1"}, file, line}}}}}
	fileLineWords(m)
	if file.Callee != "null" || line.Callee != "size_t.max" {
		t.Fatalf("super(detail, %s, %s)", file.Callee, line.Callee)
	}
	// a constructor that takes the caller's file and line passes them on
	file.Callee, line.Callee = "file", "line"
	m.Params = append(m.Params, &ir.Node{K: "Param", Implicit: true, Local: "F"})
	fileLineWords(m)
	if file.Callee != "file" || line.Callee != "line" {
		t.Fatal("its own parameters")
	}
}
