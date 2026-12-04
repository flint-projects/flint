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

func TestLibraryReceiverMakerIsACompiledSampleableConstructor(t *testing.T) {
	// oracle.json "library" constructedReceivers: a compiled constructor without reference parameters, no arrays
	// first, then the most parameters; a stub or a reference parameter never makes the receiver
	block := func(kind string) *ir.Node { return &ir.Node{K: "Block", Kind: kind} }
	param := func(sig string) *ir.Node { return &ir.Node{K: "Param", Type: sig} }
	ctor := func(el string, body *ir.Node, params ...*ir.Node) *ir.Node {
		return &ir.Node{K: "Method", Role: "ctor", Element: el, Body: body, Params: params}
	}
	l := &library{}
	t1 := &ir.Node{K: "Type", DKind: "class", Element: "p.C", Members: []*ir.Node{
		ctor("p.C#<init>()", block("")),
		ctor("p.C#<init>(int,String)", block(""), param("I"), param("Ljava/lang/String;")),
		ctor("p.C#<init>(int,int,int)", block("stub"), param("I"), param("I"), param("I")),
		ctor("p.C#<init>(byte[],int,int)", block(""), param("[B"), param("I"), param("I")),
		ctor("p.C#<init>(List,int,int)", block(""), param("Ljava/util/List;"), param("I"), param("I")),
	}}
	if m := l.receiverMaker(t1); m == nil || m.element != "p.C#<init>(int,String)" || len(m.params) != 2 {
		t.Fatalf("maker: %+v", m)
	}
	t2 := &ir.Node{K: "Type", DKind: "class", Element: "p.D", Members: []*ir.Node{
		ctor("p.D#<init>(byte[])", block(""), param("[B"))}}
	if m := l.receiverMaker(t2); m == nil || m.element != "p.D#<init>(byte[])" {
		t.Fatalf("an array constructor when nothing else: %+v", m)
	}
	mandated := ctor("p.E#<init>()", nil)
	mandated.Origin = "mandated"
	t3 := &ir.Node{K: "Type", DKind: "class", Element: "p.E", Members: []*ir.Node{mandated}}
	if m := l.receiverMaker(t3); m == nil || m.element != "p.E#<init>()" || m.params == nil {
		t.Fatalf("javac's default constructor: %+v", m)
	}
	refused := &ir.Node{K: "Type", DKind: "class", Element: "p.G", Members: []*ir.Node{
		{K: "Refused", Form: "member", Element: "p.G#<init>(int)"}}}
	if m := l.receiverMaker(refused); m != nil {
		t.Fatalf("a class whose constructors are refused has no maker (no default constructor either): %+v", m)
	}
	enum := &ir.Node{K: "Type", DKind: "class", Element: "p.H", Facts: map[string]string{"compile-library": "enum"},
		Members: []*ir.Node{mandated}}
	if m := l.receiverMaker(enum); m != nil {
		t.Fatalf("an enum's receivers are never constructed: %+v", m)
	}
	t4 := &ir.Node{K: "Type", DKind: "class", Element: "p.F", Members: []*ir.Node{
		ctor("p.F#<init>(int)", block("stub"), param("I"))}}
	if m := l.receiverMaker(t4); m != nil {
		t.Fatalf("only a stubbed constructor: %+v", m)
	}
}

func TestLibraryRecordVerdictNamesTheFirstRealDifference(t *testing.T) {
	v := func(s body.Value) *body.Value { return &s }
	stub := "!flint.jdk.java.lang.unsupportedoperationexception.UnsupportedOperationException:compiler: volatile field [B4]: in"
	ob := &oracleBody{info: &oracleInfo{params: []body.JType{{Kind: body.Prim, Name: "int"}}},
		target: body.ReplayTarget{Call: "self.f"}, cases: []body.Case{
			{Args: []body.Value{"0"}, Throws: "java.lang.NullPointerException"}, // a null field: R26 when D returns
			{Args: []body.Value{"1"}, Throws: "java.io.IOException"},
			{Args: []body.Value{"2"}, Result: v("7")},
			{Args: []body.Value{"3"}, Result: v("8")}}}
	const verdict = "/s/module.d(12): unittest failure"
	got := recordVerdict(verdict, ob, map[string]string{"0": "0", "1": stub, "2": "7", "3": "9"})
	if got != verdict+"; case 3 (3): Temurin 8, D 9" {
		t.Fatalf("a real difference wins over a stub and a deviation: %q", got)
	}
	got = recordVerdict(verdict, ob, map[string]string{"0": "0", "1": stub, "2": "7", "3": "8"})
	if !strings.HasPrefix(got, "deviation: R26: ") || !strings.Contains(got, "case 0 (0): Temurin "+
		"!java.lang.NullPointerException, D 0") {
		t.Fatalf("the rest a deviation and a stub: the deviation: %q", got)
	}
	if v := bodyVerdict(&oracleBody{info: &oracleInfo{element: "e"}}, map[string]map[string]string{
		"dmd": {"e": got}, "ldc2": {"e": got}}); v.kind != "deviation" || v.form != "R26" || !v.definitive() {
		t.Fatalf("a deviation verdict: %+v", v)
	}
	got = recordVerdict(verdict, ob, map[string]string{"0": "!flint.jdk.java.lang.nullpointerexception.NullPointerException:",
		"1": stub, "2": "7", "3": "8"})
	if !strings.HasPrefix(got, "/s/module.d(12): compiler: volatile field [B4]: in (case 1 (1), where Temurin gave "+
		"!java.io.IOException)") || failForm("dmd: "+got) != "dmd: reaches a stub" {
		t.Fatalf("only stubs differ: the body reaches a stub: %q", got)
	}
	if failForm("dmd: "+verdict) != "dmd: a result differs from Temurin's" {
		t.Fatal("failForm of a replay assertion")
	}
	// LDC names the same failed assertion differently
	got = recordVerdict("/s/module.d(12): Assertion failure", ob, map[string]string{"0": "0", "1": stub, "2": "7",
		"3": "9"})
	if got != "/s/module.d(12): Assertion failure; case 3 (3): Temurin 8, D 9" {
		t.Fatalf("LDC's verdict: %q", got)
	}
	if _, ok := replayAssertion("/s/module.d(12): Assertion failure"); !ok {
		t.Fatal("LDC's assertion")
	}
}

func TestLibraryVerdictOfAConstructedReceiverFallsBack(t *testing.T) {
	// oracle.json "library" fallback: a constructed run that verifies or differs decides; a stub or no receiver
	// leaves the run on the object made without a constructor to decide (runOracle), when that run verifies or
	// differs, or, after no receiver, gives any verdict
	ob := &oracleBody{info: &oracleInfo{element: "p.C#f()"}}
	alt := &oracleBody{info: &oracleInfo{element: "p.C#f()" + unconstructedSuffix}}
	verdicts := map[string]map[string]string{"dmd": {"p.C#f()": "/m.d(3): compiler: volatile field [B4]: x",
		alt.info.element: ""}, "ldc2": {"p.C#f()": "/m.d(3): compiler: volatile field [B4]: x", alt.info.element: ""}}
	if v := bodyVerdict(ob, verdicts); v.kind != "fail" || v.definitive() {
		t.Fatalf("a stub is no verdict: %+v", v)
	}
	if a := bodyVerdict(alt, verdicts); !a.definitive() || a.kind != "verified" {
		t.Fatalf("the unconstructed run verifies: %+v", a)
	}
	verdicts["dmd"]["p.C#f()"] = "/m.d(3): unittest failure; case 0 (): Temurin 1, D 0"
	if v := bodyVerdict(ob, verdicts); !v.definitive() {
		t.Fatalf("a differing result decides: %+v", v)
	}
	if v := bodyVerdict(&oracleBody{info: ob.info, reason: "Temurin: no sampled receiver is made on Temurin"},
		verdicts); v.kind != "noOracle" || v.definitive() {
		t.Fatalf("no receiver is no verdict: %+v", v)
	}
}
