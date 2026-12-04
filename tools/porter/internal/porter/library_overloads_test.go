package porter

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"flint/tools/porter/internal/ir"
)

// lineMethod is a static method of owner returning ret through a lines body.
func lineMethod(owner, name, sym, vis, ret string, params ...string) *ir.Node {
	m := g9Method(owner, name, "long", params...)
	m.Sym, m.DMods = sym, []string{vis, "static"}
	m.Body = &ir.Node{K: "Block", Kind: "lines", Names: []string{"return " + ret + ";"}}
	return m
}

// TestVisibleHeadsRunInD prints oracle-coverage-3's overload set, with the boolean overload as its private head, and
// runs `H.f(2L, buf, false)` on each pinned compiler: as Java declared it, D runs the char overload (the premise of
// CL64); printed after visibleHeads, the boolean one. The same for a protected head before a package member, called
// from a subclass in another module of the package.
func TestVisibleHeadsRunInD(t *testing.T) {
	var compilers []string
	for _, c := range []string{"dmd", "ldc2"} {
		if _, err := exec.LookPath(c); err == nil {
			compilers = append(compilers, c)
		}
	}
	if len(compilers) == 0 {
		t.Skip("neither dmd nor ldc2 is on PATH")
	}
	module := func(reorder bool) string {
		h := g9Type("H", "class", nil, nil, lineMethod("H", "f", "M:a.H.f(J[BZ)J", "private", "5", "long", "byte[]", "bool"),
			lineMethod("H", "f", "M:a.H.f(J[BZLjava/lang/String;)J", "package", "6", "long", "byte[]", "bool", "string"),
			lineMethod("H", "f", "M:a.H.f(J[BC)J", "private", "1", "long", "byte[]", "wchar"))
		l := g9Library(h)
		if reorder {
			if sets, _ := l.visibleHeads(); sets != 1 {
				t.Fatalf("%d sets reordered", sets)
			}
		}
		u := l.final.Corpus.Units[0]
		u.DModule = "a.h"
		text, err := (&Printer{}).ModuleText([]*ir.Unit{u})
		if err != nil {
			t.Fatal(err)
		}
		return text + "\nunittest\n{\n    assert(H.f(2L, cast(byte[]) [0, 1, -1], false) == " +
			map[bool]string{false: "1", true: "5"}[reorder] + ");\n}\n"
	}
	for _, reorder := range []bool{false, true} {
		dir := t.TempDir()
		if err := os.MkdirAll(filepath.Join(dir, "a"), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(dir, "a", "h.d"), []byte(module(reorder)), 0o644); err != nil {
			t.Fatal(err)
		}
		// a protected head and a package member, called from a subclass in another module of the package
		k := g9Type("K", "class", nil, nil, lineMethod("K", "g", "M:a.K.g(Z)J", "protected", "5", "bool"),
			lineMethod("K", "g", "M:a.K.g(C)J", "package", "1", "wchar"))
		lk := g9Library(k)
		if reorder {
			lk.visibleHeads()
		}
		uk := lk.final.Corpus.Units[0]
		uk.DModule = "a.k"
		text, err := (&Printer{}).ModuleText([]*ir.Unit{uk})
		if err != nil {
			t.Fatal(err)
		}
		caller := "module a.u;\nimport a.k : K;\nclass U : K\n{\n    static long t() { return K.g(false); }\n}\n" +
			"unittest\n{\n    assert(U.t() == " + map[bool]string{false: "1", true: "5"}[reorder] + ");\n}\n"
		for path, body := range map[string]string{"a/k.d": text, "a/u.d": caller} {
			if err := os.WriteFile(filepath.Join(dir, path), []byte(body), 0o644); err != nil {
				t.Fatal(err)
			}
		}
		for _, c := range compilers {
			cmd := exec.Command(c, "-I.", "-i", "-unittest", "-main", "-run", "a/u.d")
			cmd.Dir = dir
			if out, err := cmd.CombinedOutput(); err != nil {
				t.Errorf("%s, protected head, reordered %v: %v\n%s", c, reorder, err, strings.TrimSpace(string(out)))
			}
		}
		for _, c := range compilers {
			cmd := exec.Command(c, "-I.", "-unittest", "-main", "-run", "a/h.d")
			cmd.Dir = dir
			if out, err := cmd.CombinedOutput(); err != nil {
				t.Errorf("%s, reordered %v: %v\n%s", c, reorder, err, strings.TrimSpace(string(out)))
			}
		}
	}
}

func TestThrowableSignaturesImportLazily(t *testing.T) {
	// cutover-2 item 8: NumberFormatException's package-private forCharSequence(CharSequence, ...) imported the
	// compiled CharSequence and through it ~500 core modules; CL66 spells it imported!"module".Name in a ()-template
	thr := g9Type("Throwable", "class", nil, nil)
	thr.Sym = "T:java.lang.Throwable"
	cs := g9Type("CS", "interface", nil, nil)
	static := g9Method("NFE", "forCS", "NFE", "CS", "int")
	static.DMods = []string{"package", "static"}
	static.Body = &ir.Node{K: "Block", Kind: "lines", Names: []string{"return null;"}}
	virtual := g9Method("NFE", "describe", "CS", "CS[]")
	virtual.Body = &ir.Node{K: "Block", Kind: "lines", Names: []string{"return null;"}}
	nfe := g9Type("NFE", "class", nil, []string{"Exception"}, static, virtual)
	nfe.Super = "Ljava/lang/Throwable;"
	nfe.Imports = []string{"CS=flint.jdk.a.cs.CS"}
	l := g9Library(thr, cs, nfe)
	if n := l.lazySignatures(); n != 1 || g9Noted(l, "CL66") != 1 {
		t.Fatalf("%d members", n)
	}
	if static.Params[0].DType != `imported!"flint.jdk.a.cs".CS` || !ir.IsLazy(static) {
		t.Fatalf("static member: %q, lazy %v", static.Params[0].DType, ir.IsLazy(static))
	}
	if virtual.DType != "CS" || virtual.Params[0].DType != "CS[]" {
		t.Fatal("a virtual member's signature changed")
	}
	if got := lazySpelling("List!(CS)[] x.CS", map[string]string{"CS": "L"}); got != "List!(L)[] x.CS" {
		t.Fatal(got)
	}
	if got := eagerSpelling(`List!(imported!"a.b".CS)[]`); got != "List!(CS)[]" {
		t.Fatal(got) // the oracle samples the parameter as the type it names
	}
	_, text, err := l.moduleText(&Printer{}, l.final.Corpus.Units[2])
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(text, "import flint.jdk.a.cs : CS;") || !strings.Contains(text, `forCS()(imported!"flint.jdk.a.cs".CS`) {
		t.Fatalf("the virtual member still imports CS at module level:\n%s", text)
	}
	virtual.DType, virtual.Params[0].DType = "void", "int"
	if _, text, _ = l.moduleText(&Printer{}, l.final.Corpus.Units[2]); strings.Contains(text, "import flint.jdk.a.cs") {
		t.Fatalf("a lazy spelling imports its module:\n%s", text)
	}
}

func TestFieldProbesLeaveTheCompilersOwnFields(t *testing.T) {
	// CL62's cause_ and suppressed_ have no Temurin counterpart: probing them made every exception result
	// uncomparable (Pattern#error lost its verdict)
	java := &ir.Node{K: "Field", Name: "index", DName: "index", DType: "int", Type: "I"}
	own := &ir.Node{K: "Field", Name: "causeSet_", DName: "causeSet_", DType: "bool", Type: "Z", Implicit: true,
		By: "compile-library", DMods: []string{"private"}}
	e := g9Type("E", "class", nil, nil, java, own)
	l := g9Library(e)
	probes := l.fieldProbes(e)
	if len(probes) != 1 || probes[0].Name != "index" {
		t.Fatalf("probes %+v", probes)
	}
}

// CL73 (C13b): a throwable's constructor converting a float to a String is a ()-template; a virtual member and a
// constructor without such a conversion stay as they are.
func TestThrowableFloatConversionsAreLazy(t *testing.T) {
	thr := g9Type("Throwable", "class", nil, nil)
	thr.Sym = "T:java.lang.Throwable"
	conv := func() *ir.Node {
		return &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "ExprStmt", X: &ir.Node{K: "DCall",
			Callee: ir.LibraryFloatingString, Args: []*ir.Node{{K: "Local", T: "F"}}}}}}
	}
	floatCtor := &ir.Node{K: "Method", Role: "ctor", Element: "a.E#<init>(float)", Body: conv()}
	intCtor := &ir.Node{K: "Method", Role: "ctor", Element: "a.E#<init>(int)", Body: &ir.Node{K: "Block"}}
	virtual := g9Method("E", "describe", "string")
	virtual.Body = conv()
	e := g9Type("E", "class", nil, []string{"Exception"}, floatCtor, intCtor, virtual)
	e.Super = "Ljava/lang/Throwable;"
	l := g9Library(thr, e)
	l.types["java.lang.Throwable"].lang = "Throwable"
	if n := l.lazyFloatStrings(); n != 1 || !ir.IsLazy(floatCtor) || ir.IsLazy(intCtor) || ir.IsLazy(virtual) ||
		g9Noted(l, "CL73") != 1 {
		t.Fatalf("%d lazy", n)
	}
}
