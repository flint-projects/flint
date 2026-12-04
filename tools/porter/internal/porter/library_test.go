// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"strings"
	"testing"

	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/buildinit"
	"flint/tools/porter/internal/ir"
)

// The whole-library compile's analysis rules (library_analysis.go): each D compile error class the first builds hit
// is a rule here, and these tests pin the rule's decision so the class can't recur.

func TestLibrarySubstituteParenthesizesTemplateArguments(t *testing.T) {
	// CL15's substitution: Collection!E with E = MapEntry!(K, V) is Collection!(MapEntry!(K, V)), never
	// Collection!MapEntry!(K, V) ("multiple ! arguments are not allowed")
	got := substitute("Collection!E", map[string]string{"E": "MapEntry!(K, V)"})
	if got != "Collection!(MapEntry!(K, V))" {
		t.Fatalf("substitute: %q", got)
	}
	if got := substitute("E[]", map[string]string{"E": "K"}); got != "K[]" {
		t.Fatalf("substitute a single token: %q", got)
	}
	// a member named like a parameter after a dot is not the parameter
	if got := substitute("Outer.E", map[string]string{"E": "int"}); got != "Outer.E" {
		t.Fatalf("substitute after a dot: %q", got)
	}
}

func TestLibraryNormTypeIgnoresQualificationAndSpacing(t *testing.T) {
	// CL18 spells a clashing name through its module; the override and interface checks compare the type itself
	a := normType("flint.jdk.java.util.map.Map!(K,V)")
	b := normType("Map!(K, V)")
	if a != b {
		t.Fatalf("normType: %q != %q", a, b)
	}
}

func TestLibraryTemplateArgsOf(t *testing.T) {
	name, args := templateArgsOf("AbstractMap!(K, List!(V))")
	if name != "AbstractMap" || len(args) != 2 || args[1] != "List!(V)" {
		t.Fatalf("templateArgsOf: %q %q", name, args)
	}
	name, args = templateArgsOf("List!E")
	if name != "List" || len(args) != 1 || args[0] != "E" {
		t.Fatalf("templateArgsOf single: %q %q", name, args)
	}
}

func TestLibraryMixinBase(t *testing.T) {
	for mixin, want := range map[string]string{"List!E.Defaults": "List!E", "Future!(V).Defaults!(V)": "Future!(V)",
		"Iterable.Defaults": "Iterable"} {
		got, ok := mixinBase(mixin)
		if !ok || got != want {
			t.Fatalf("mixinBase(%q) = %q, %v", mixin, got, ok)
		}
	}
	if _, ok := mixinBase("JavaObject"); ok {
		t.Fatal("JavaObject is no Defaults mixin")
	}
}

func TestLibraryEngineBindingVisibility(t *testing.T) {
	// CL8: an engine function the module declares `package` can't be a compiled body's callee
	text := "module m;\n\npackage void enterSynchronized(Object o) @trusted\n{\n}\n\n" +
		"void exitSynchronized(Object o)\n{\n}\n"
	if got := hiddenIn(text, "enterSynchronized"); got != "package" {
		t.Fatalf("hiddenIn package: %q", got)
	}
	if got := hiddenIn(text, "exitSynchronized"); got != "" {
		t.Fatalf("hiddenIn public: %q", got)
	}
}

func TestLibraryStubAndForwarderBodies(t *testing.T) {
	p := &Printer{}
	stub := &ir.Node{K: "Method", Role: "ctor", Element: "a.B#<init>(int)",
		Params: []*ir.Node{{K: "Param", Name: "x", DName: "x", DType: "int"}},
		Body:   stubBody(`calls a pending member [facts]: a "quoted" detail`)}
	stub.Body.Names = []string{"super(defaultOf!(string)());"}
	text := p.functionBody(stub, nil)
	for _, want := range []string{"// compiler:stub a.B#<init>(int)", "super(defaultOf!(string)());",
		`throw compilerStub("calls a pending member [facts]: a \"quoted\" detail");`} {
		if !strings.Contains(text, want) {
			t.Fatalf("stub body lacks %q:\n%s", want, text)
		}
	}
	fwd := &ir.Node{K: "Method", Role: "method", Element: "a.I#f()@a.C",
		Body: &ir.Node{K: "Block", Kind: "lines", Names: []string{"return super.f();"}}}
	if text := p.functionBody(fwd, nil); !strings.Contains(text, "return super.f();") ||
		!strings.Contains(text, "// compiler:forward a.I#f()@a.C") {
		t.Fatalf("forwarder body:\n%s", text)
	}
}

func TestLibraryEmptyLoopBodyIsABlock(t *testing.T) {
	// `while (poll() != null);` printed as D's `while (...)` with nothing after it was the first build's parse error
	p := &Printer{}
	loop := &ir.Node{K: "While", Cond: &ir.Node{K: "Lit", T: "Z", C: "true"}, Body: &ir.Node{K: "Empty"}}
	text := p.statements(&ir.Node{K: "Block", Stmts: []*ir.Node{loop}}, nil, "")
	if !strings.Contains(text, "{\n}") {
		t.Fatalf("empty loop body:\n%s", text)
	}
}

func TestLibraryReservedNames(t *testing.T) {
	// druntime's object.d reserves Error: the compiled java.lang.Error is Error_
	if reservedName("Error") != "Error_" || reservedName("ArrayList") != "ArrayList" {
		t.Fatal("reservedName")
	}
}

func TestLibraryInterfaceText(t *testing.T) {
	// the build's cache key reads a dependency's text without its bodies (tools/compile_library.py mirrors this
	// split; the markers are the printer's)
	for _, marker := range []string{Translated_, "// compiler:stub ", "// compiler:forward "} {
		if !strings.HasPrefix(strings.TrimSpace(marker), "//") {
			t.Fatalf("marker %q", marker)
		}
	}
}

func TestLibraryOracleTypes(t *testing.T) {
	if got := jtypeOf("[I"); got.Kind != body.Array || got.Elem == nil || got.Elem.Name != "int" {
		t.Fatalf("jtypeOf int[]: %+v", got)
	}
	if got := jtypeOf("Ljava/util/HashMap$Node;"); got.Kind != body.Ref || got.Name != "java.util.HashMap.Node" {
		t.Fatalf("jtypeOf nested: %+v", got)
	}
	if !simple(jtypeOf("[Ljava/lang/String;")) || simple(jtypeOf("Ljava/util/List;")) {
		t.Fatal("simple")
	}
	if failForm("dmd: module.d(12): core.exception.AssertError@x: Assertion failure") != "dmd: a result differs from Temurin's" {
		t.Fatal("failForm")
	}
}

func TestLibraryRuntimeHelpersAreTheTreesOwn(t *testing.T) {
	// CL29: a compiled body's ArithmeticException, ArrayIndexOutOfBoundsException and NullPointerException are the
	// compiled classes, so the helpers that throw them are the tree's
	l := &library{opts: LibraryOptions{Prefix: "flint.jdk"}}
	if got := l.runtimeSymbol("flint.java.internal.division.idiv"); got != "flint.jdk.internal.division.idiv" {
		t.Fatalf("runtimeSymbol: %q", got)
	}
	if got := l.runtimeSymbol("flint.java.internal.primitives.d2i"); got != "flint.java.internal.primitives.d2i" {
		t.Fatalf("an exception-free helper stays: %q", got)
	}
}

func TestLibraryEnumsAreClasses(t *testing.T) {
	// CL30 (R15/R18 for compiled code): a Java enum is the class javac compiles it to; its constants are public
	// static final fields initialized by its constructor
	e := &ir.Node{K: "Type", Sym: "T:p.Color", JavaKind: "enum", Members: []*ir.Node{
		{K: "EnumConstant", Sym: "F:p.Color.RED:Lp/Color;", Name: "RED",
			Init: &ir.Node{K: "New", Sym: "M:p.Color.<init>()V", T: "Lp/Color;"}}}}
	l := &library{}
	if n := l.enumsAsClasses(&ir.Corpus{Units: []*ir.Unit{{Decls: []*ir.Node{e}}}}); n != 1 {
		t.Fatalf("enums: %d", n)
	}
	f := e.Members[0]
	if e.JavaKind != "class" || f.K != "Field" || f.Type != "Lp/Color;" || !hasWord(f.Mods, "static") ||
		f.Init == nil || e.Facts["compile-library"] != "enum" {
		t.Fatalf("enum as a class: %+v %+v", e, f)
	}
}

func TestLibrarySnapshotSlotsAreIdentifiers(t *testing.T) {
	mf := &buildinit.ModuleForms{Members: map[string]string{"T:p.A$B": "static int[] X() @property\n{\n    return snapshot_.A.B_X;\n}\n"},
		Holder: "private struct Snapshot_\n{\n    int[] A.B_X;\n}\n"}
	fixSlots(mf)
	if !strings.Contains(mf.Members["T:p.A$B"], "snapshot_.A_B_X;") || !strings.Contains(mf.Holder, " A_B_X;") {
		t.Fatalf("slots: %+v", mf)
	}
}
