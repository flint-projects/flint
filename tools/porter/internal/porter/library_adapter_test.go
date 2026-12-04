// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"encoding/json"
	"strings"
	"testing"
	"unicode/utf16"

	"flint/tools/porter/internal/ir"
)

// Round 2's analysis rules on the combined tree: Object_ instances under static if, and R3's interface adapters.

func objectCast(sig string) *ir.Node {
	return &ir.Node{K: "DynCast", T: "Ljava/lang/Object;", DType: "Object_",
		X: &ir.Node{K: "Conv", Implicit: true, X: &ir.Node{K: "Local", T: sig}}}
}

func TestObjectConditionCoversLambdaClassBodies(t *testing.T) {
	// a type variable's value converted to the root class compiles for a class or interface argument only (R23): a
	// String, an array or a Throwable instance takes the stub; a lambda's class declared in the body counts too
	lambda := &ir.Node{K: "Type", Members: []*ir.Node{{K: "Method", Body: &ir.Node{K: "Block",
		Stmts: []*ir.Node{{K: "Return", X: objectCast("TK;")}}}}}}
	body := &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "ExprStmt", X: objectCast("TE;")},
		{K: "LocalClass", Decl: lambda}, {K: "ExprStmt", X: objectCast("TE;")}}}
	got := objectCondition(body)
	want := "(is(E : Object_) || is(E == interface)) && (is(K : Object_) || is(K == interface))"
	if got != want {
		t.Fatalf("condition %q, want %q", got, want)
	}
	if c := objectCondition(&ir.Node{K: "Block", Stmts: []*ir.Node{{K: "ExprStmt",
		X: objectCast("Ljava/util/List;")}}}); c != "" {
		t.Fatalf("an interface's cast needs no condition: %q", c)
	}
}

func TestObjectConditionPrintsTheStubInOtherInstances(t *testing.T) {
	m := &ir.Node{K: "Method", Element: "java.util.AbstractCollection#contains(Object)",
		Facts: map[string]string{objectIfFact: "is(E : Object_) || is(E == interface)"},
		Body:  &ir.Node{K: "Block"}}
	text := (&Printer{}).functionBody(m, nil)
	for _, want := range []string{"    static if (is(E : Object_) || is(E == interface))\n    {\n    }\n    else\n",
		`throw compilerStub("CL55: a type argument with no D conversion to Object_`} {
		if !strings.Contains(text, want) {
			t.Fatalf("missing %q in\n%s", want, text)
		}
	}
}

func TestInterfaceAdapterRules(t *testing.T) {
	// an adapter for default methods (R3) or a redeclared Object method D doesn't take from the base class
	equals := &ir.Node{K: "Method", Name: "equals", Params: []*ir.Node{{K: "Param", Type: "Ljava/lang/Object;"}}}
	compare := &ir.Node{K: "Method", Name: "compare", Params: []*ir.Node{{K: "Param"}, {K: "Param"}}}
	reversed := &ir.Node{K: "Method", Name: "reversed", Mods: []string{"default"}}
	staticEquals := &ir.Node{K: "Method", Name: "equals", Mods: []string{"static"},
		Params: []*ir.Node{{K: "Param", Type: "Ljava/lang/Object;"}}}
	if !needsAdapter(&ir.Node{Members: []*ir.Node{compare, reversed}}) {
		t.Fatal("a default method needs the adapter")
	}
	if !needsAdapter(&ir.Node{Members: []*ir.Node{compare, equals}}) || !objectMethod(equals) {
		t.Fatal("a redeclared equals(Object) needs the adapter's forwarder")
	}
	if needsAdapter(&ir.Node{Members: []*ir.Node{compare, staticEquals}}) {
		t.Fatal("a static equals is no Object method")
	}
	// printed Defaults: a stub default body is still in the mixin, a refused one isn't declared
	if !printsDefaults(&ir.Node{Members: []*ir.Node{{K: "Method", Mods: []string{"default"},
		Body: &ir.Node{K: "Block", Kind: "stub"}}}}) {
		t.Fatal("a stub default body is printed in Defaults")
	}
	if printsDefaults(&ir.Node{Members: []*ir.Node{{K: "Refused", Mods: []string{"default"}}}}) {
		t.Fatal("a refused default isn't printed")
	}
}

func TestLocalClassExtendingAnAdapterIsNotMixedAgain(t *testing.T) {
	// CL45 beside CL56: a lambda class whose base is P's adapter gets CL44's @safe, but neither P's Defaults mixin
	// (the adapter mixes it in once) nor an equals of its own (the adapter forwards the root class's)
	and := g9Method("P", "and", "P!T", "P!T")
	and.Mods, and.Body = []string{"default"}, &ir.Node{K: "Block"}
	test := g9Method("P", "test", "bool", "T")
	eq := g9Method("P", "equals", "bool", "Object")
	p := g9Type("P", "interface", []string{"T"}, nil, test, and, eq)
	own := &ir.Node{K: "Method", Role: "method", Name: "test", DName: "test", DType: "bool",
		Params: []*ir.Node{{K: "Param", DType: "E"}}}
	lambda := &ir.Node{K: "Type", DKind: "class", DName: "Lambda1", Bases: []string{"P_Adapter!(E)", "P!E"},
		Members: []*ir.Node{own}, Facts: map[string]string{ir.AdapterFact: "P_Adapter!(E)"}}
	host := g9Type("Q", "class", []string{"E"}, nil)
	m := &ir.Node{K: "Method", Role: "method", Element: "a.Q#clear()", Body: &ir.Node{K: "Block",
		Stmts: []*ir.Node{{K: "LocalClass", Decl: lambda}}}}
	l := g9Library(p, host)
	if why := l.localClasses(host, m); why != "" {
		t.Fatal(why)
	}
	if !hasWord(own.Attrs, "@safe") {
		t.Fatal("CL44: @safe")
	}
	if len(lambda.Mixins) != 0 || len(lambda.Members) != 1 {
		t.Fatalf("mixed in again: mixins %v, members %d", lambda.Mixins, len(lambda.Members))
	}
	// without the adapter, CL45 still mixes P's Defaults in (the case the fact separates)
	plain := &ir.Node{K: "Type", DKind: "class", DName: "Lambda2", Bases: []string{"P!E"},
		Members: []*ir.Node{{K: "Method", Role: "method", Name: "test", DName: "test", DType: "bool",
			Params: []*ir.Node{{K: "Param", DType: "E"}}}}}
	m.Body.Stmts = []*ir.Node{{K: "LocalClass", Decl: plain}}
	if why := l.localClasses(host, m); why != "" || len(plain.Mixins) != 1 {
		t.Fatalf("CL45 without an adapter: %q %v", why, plain.Mixins)
	}
}

func TestRootClassMethodsAreMembersNotBindings(t *testing.T) {
	// CL50: Object's own equals is Object_'s member in the compiled library; the hand engine binding main gives
	// translated bodies (javaObjectEquals, D's Object only) isn't consulted. A binding of a member Object_ doesn't
	// declare (monitorenter) still is.
	eq := &ir.Node{K: "Method", Role: "method", Name: "equals", DName: "equals", DType: "bool",
		Sym: "M:java.lang.Object.equals(Ljava/lang/Object;)Z", Element: "java.lang.Object#equals(Object)",
		Params: []*ir.Node{{K: "Param", Type: "Ljava/lang/Object;", DType: "Object_"}}}
	root := &ir.Node{K: "Type", Sym: "T:java.lang.Object", Name: "java.lang.Object", DKind: "class",
		DName: "Object_", Element: "java.lang.Object", Members: []*ir.Node{eq}, JavaKind: "class"}
	l := g9Library(root)
	broken := &Binding{D: "flint.java.lang.objectmethods.javaObjectEquals", Module: "flint.java.lang.objectmethods"}
	l.u = &Universe{Bindings: map[string]*Binding{"java.lang.Object#equals(Object)": broken,
		"java.lang.Object#monitorenter()": broken}}
	l.calls.texts = map[string]string{}
	l.calls.elements = map[string]string{eq.Sym: eq.Element,
		"M:java.lang.Object.monitorenter()V": "java.lang.Object#monitorenter()"}
	owner := &ir.Node{K: "Type", Sym: "T:a.Q"}
	f, r := l.calls.Callee(owner, eq.Sym, "Ljava/lang/Object;")
	if r != nil || f == nil || f.D != "equals" || f.Member != eq.Element {
		t.Fatalf("Object_'s equals: %+v %+v", f, r)
	}
	if _, r := l.calls.Callee(owner, "M:java.lang.Object.monitorenter()V", "Ljava/lang/Object;"); r == nil ||
		r.Form != "engine binding" {
		t.Fatalf("monitorenter's binding is still consulted: %+v", r)
	}
}

func TestInterfaceOverloadAliases(t *testing.T) {
	// CL20 for interfaces: BlockingQueue's poll(long, TimeUnit) hides Queue's poll() in D, so the interface aliases
	// Queue's overloads in; offer(E), redeclared with Queue's parameters, needs none
	poll := g9Method("Q", "poll", "E")
	offer := g9Method("Q", "offer", "bool", "E")
	q := g9Type("Q", "interface", []string{"E"}, nil, poll, offer)
	timed := g9Method("BQ", "poll", "E", "long", "TimeUnit")
	offer2 := g9Method("BQ", "offer", "bool", "E")
	bq := g9Type("BQ", "interface", []string{"E"}, []string{"Q!E"}, timed, offer2)
	bq.Interfaces = []string{"La/Q;"}
	l := g9Library(q, bq)
	l.interfaceOverloadAliases()
	var aliases []string
	for _, m := range bq.Members {
		if m.K == "Alias" {
			aliases = append(aliases, m.Name+"="+m.Target)
		}
	}
	if len(aliases) != 1 || aliases[0] != "poll=Q!E.poll" {
		t.Fatalf("aliases: %v", aliases)
	}
	if g9Noted(l, "CL20") != 1 {
		t.Fatal("CL20 finding")
	}
}

func TestStaticDNameAvoidsAFunctionOfTheName(t *testing.T) {
	// Pattern's static final Node accept beside its accept(int, String): the snapshot getter and its readers
	// spell accept_
	decl := &ir.Node{K: "Type", Members: []*ir.Node{{K: "Method", Role: "method", Name: "accept", DName: "accept"}}}
	if d := staticDName(decl, "accept"); d != "accept_" {
		t.Fatalf("accept: %q", d)
	}
	if d := staticDName(decl, "lastAccept"); d != "lastAccept" {
		t.Fatalf("lastAccept: %q", d)
	}
}

func TestDefaultsAliasesArePrivate(t *testing.T) {
	// a generic Defaults' aliases of the interface's type parameters are private: D searches a class's inherited
	// members before its own template parameters, so a public alias shadowed a subclass's parameter of the name
	second := &ir.Node{K: "Method", Role: "method", Name: "second", DName: "second", DType: "V",
		Mods: []string{"default"}, Element: "a.I#second()", Body: &ir.Node{K: "Block", Kind: "lines",
			Names: []string{"return first();"}}}
	first := &ir.Node{K: "Method", Role: "method", Name: "first", DName: "first", DType: "V", Element: "a.I#first()"}
	i := &ir.Node{K: "Type", Sym: "T:a.I", Name: "a.I", DName: "I", DKind: "interface", Element: "a.I",
		TypeParams: []*ir.Node{{K: "TypeParam", Name: "V", DName: "V"}}, Members: []*ir.Node{first, second}}
	text, err := (&Printer{DefaultsParams: true}).RegionText(&ir.Unit{Name: "a.I", DModule: "flint.jdk.a.i",
		Decls: []*ir.Node{i}})
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(text, "mixin template Defaults(R3_0)") || !strings.Contains(text, "private alias V = R3_0;") {
		t.Fatalf("Defaults:\n%s", text)
	}
}

func TestExplicitDefaultConstructorTakesTheBaseAttributes(t *testing.T) {
	// CL54 beside CL9: Pattern.LastNode's written-out default constructor calls Node's, which reads a snapshot
	// getter (no pure): it says nothrow @nogc, not pure
	base := &ir.Node{K: "Method", Role: "ctor", Name: "<init>", Attrs: []string{"nothrow", "@nogc"},
		Body: &ir.Node{K: "Block"}}
	node := g9Type("Node", "class", nil, nil, base)
	last := g9Type("LastNode", "class", nil, []string{"Node"})
	last.Super = "La/Node;"
	l := g9Library(node, last)
	if got := l.explicitDefaultCtor(last); got != "this() nothrow @nogc\n{\n}" {
		t.Fatalf("got %q", got)
	}
	base.Attrs = []string{"pure", "nothrow", "@nogc"}
	if got := l.explicitDefaultCtor(last); got != "this() pure nothrow @nogc\n{\n}" {
		t.Fatalf("pure base: %q", got)
	}
}

func TestLibraryIntrinsicIsTheTreeRuntime(t *testing.T) {
	// library.json: System.arraycopy is the compiled tree's runtime arraycopy (CL58), its arrays any arrays
	sys := &ir.Node{K: "Type", Sym: "T:java.lang.System", Name: "java.lang.System", DName: "System", DKind: "class",
		Element: "java.lang.System", JavaKind: "class"}
	l := g9Library(sys)
	sym := "M:java.lang.System.arraycopy(Ljava/lang/Object;ILjava/lang/Object;II)V"
	l.calls.elements = map[string]string{sym: "java.lang.System#arraycopy(Object,int,Object,int,int)"}
	f, r := l.calls.Callee(&ir.Node{K: "Type", Sym: "T:a.Q"}, sym, "")
	if r != nil || f.D != "arraycopy" || !f.Static || len(f.Params) != 5 || f.Params[0] != ir.AnyArray ||
		f.Imports[0] != "arraycopy=flint.jdk.internal.arrays.arraycopy" {
		t.Fatalf("arraycopy: %+v %+v", f, r)
	}
	if !strings.Contains(arraycopyText("X"), `"arraycopy: last destination index "`) {
		t.Fatal("HotSpot's messages")
	}
}

func TestDanglingElseGetsABlock(t *testing.T) {
	// D rejects `if (a) if (b) x; else y;`: the inner if-else is braced
	inner := &ir.Node{K: "If", Cond: &ir.Node{K: "Lit", T: "Z", C: "false"},
		Then: &ir.Node{K: "Return", X: &ir.Node{K: "Lit", T: "I", C: "1"}},
		Else: &ir.Node{K: "Return", X: &ir.Node{K: "Lit", T: "I", C: "2"}}}
	m := &ir.Node{K: "Method", Element: "p.C#f()", Body: &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "If",
		Cond: &ir.Node{K: "Lit", T: "Z", C: "true"}, Then: inner}, {K: "Return", X: &ir.Node{K: "Lit", T: "I", C: "0"}}}}}
	text := (&Printer{}).functionBody(m, nil)
	if !strings.Contains(text, "if (true)\n    {\n        if (false)") {
		t.Fatalf("no block:\n%s", text)
	}
}

func TestLibraryErrorCatchAndEndlessLoops(t *testing.T) {
	// CL59: a catch of an Error subclass is stubbed; a labeled endless loop ending a function gets assert(0)
	errT := g9Type("Error", "class", nil, nil)
	errT.Sym, errT.Element = "T:java.lang.Error", "java.lang.Error"
	oome := g9Type("OutOfMemoryError", "class", nil, nil)
	oome.Super = "Ljava/lang/Error;"
	l := g9Library(errT, oome)
	try := &ir.Node{K: "Try", Body: &ir.Node{K: "Block"}, Catches: []*ir.Node{{K: "Catch",
		Types: []string{"La/OutOfMemoryError;"}, Body: &ir.Node{K: "Block"}}}}
	if why := l.errorCatch(&ir.Node{K: "Block", Stmts: []*ir.Node{try}}); !strings.HasPrefix(why, "CL59") {
		t.Fatalf("catch: %q", why)
	}
	loop := &ir.Node{K: "Labeled", Label: "again", Body: &ir.Node{K: "While", Cond: &ir.Node{K: "Lit", T: "Z", C: "true"},
		Body: &ir.Node{K: "Block"}}}
	if !endsInLabeledEndlessLoop(&ir.Node{K: "Block", Stmts: []*ir.Node{loop}}) {
		t.Fatal("labeled while (true)")
	}
	loop.Body.Cond = &ir.Node{K: "Local", T: "Z"}
	if endsInLabeledEndlessLoop(&ir.Node{K: "Block", Stmts: []*ir.Node{loop}}) {
		t.Fatal("a conditional loop")
	}
}

func TestAdapterDefaultsAreOverridden(t *testing.T) {
	// a local class over Iterator's adapter declaring forEachRemaining overrides the adapter's Defaults function
	each := g9Method("I", "each", "void", "E")
	each.Mods, each.Body = []string{"default"}, &ir.Node{K: "Block"}
	next := g9Method("I", "next", "E")
	i := g9Type("I", "interface", []string{"E"}, nil, next, each)
	l := g9Library(i)
	l.adapters.add("a.I")
	own := &ir.Node{K: "Method", Role: "method", Name: "each", DName: "each", DType: "void",
		Params: []*ir.Node{{K: "Param", DType: "MatchResult"}}}
	other := &ir.Node{K: "Method", Role: "method", Name: "next", DName: "next", DType: "MatchResult"}
	d := &ir.Node{K: "Type", DKind: "class", Members: []*ir.Node{own, other}}
	l.overrideAdapterDefaults(d, "I_Adapter!(MatchResult)")
	if !hasWord(own.DMods, "override") || hasWord(other.DMods, "override") {
		t.Fatalf("each %v, next %v", own.DMods, other.DMods)
	}
}

func TestThrowableCauseConstructorCompletes(t *testing.T) {
	// R8: super(cause) to druntime's Exception passes Java's message, the cause's toString (the tree's runtime)
	thr := g9Type("Throwable", "class", nil, nil)
	thr.Sym, thr.Element = "T:java.lang.Throwable", "java.lang.Throwable"
	l := g9Library(thr)
	l.types["java.lang.Throwable"].lang = "Throwable"
	f, r := l.calls.Delegation(&ir.Node{K: "Type", Sym: "T:a.E"}, "M:java.lang.Throwable.<init>(Ljava/lang/Throwable;)V",
		false, 1)
	if r != nil || strings.Join(f.Complete, " ") != "causeMessage($1) file line $1" ||
		f.Imports[0] != "causeMessage=flint.jdk.internal.throwables.causeMessage" {
		t.Fatalf("%+v %+v", f, r)
	}
}

func TestCharAtIsUTF16(t *testing.T) {
	// R14: the runtime's charAt walks UTF-8 by UTF-16 units and throws Java 21's message past the end
	text := charAtText("m", "StringIndexOutOfBoundsException")
	for _, want := range []string{"wchar javaCharAt(string s, int index) pure", "0xD800 + ((c - 0x10000) >> 10)",
		`" out of bounds for length "`} {
		if !strings.Contains(text, want) {
			t.Fatalf("missing %q", want)
		}
	}
}

func TestEngineExceptionsCrossTheBoundary(t *testing.T) {
	// M2: the boundary rethrows the compiled class of an engine exception's Java name
	l := g9Library()
	l.u = &Universe{Bindings: map[string]*Binding{"java.lang.Object#notify()": {Throws: []json.RawMessage{
		json.RawMessage(`{"java": "java.lang.IllegalMonitorStateException"}`)}}}}
	cls := func(id string) (string, string, bool) { return "m.imse", "IllegalMonitorStateException", true }
	text := l.boundaryText("flint.jdk.internal.", cls)
	for _, want := range []string{"import m.imse : X0 = IllegalMonitorStateException;",
		`case "java.lang.IllegalMonitorStateException":`, "auto javaBoundary(alias call, Args...)(auto ref Args args)"} {
		if !strings.Contains(text, want) {
			t.Fatalf("missing %q in\n%s", want, text)
		}
	}
}

func TestFillInStackTraceCallFollowsTheSuperCall(t *testing.T) {
	// CL61: after super(...), first when D calls super() implicitly, none in a this(...) constructor
	l := g9Library()
	npe := &ir.Node{K: "Type", Sym: "T:java.lang.NullPointerException"}
	l.fillRoots = map[*ir.Node]bool{npe: true}
	withSuper := &ir.Node{K: "Method", Role: "ctor", Body: &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "CtorCall", Kind: "super"}}}}
	implicit := &ir.Node{K: "Method", Role: "ctor", Body: &ir.Node{K: "Block"}}
	delegating := &ir.Node{K: "Method", Role: "ctor", Body: &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "CtorCall", Kind: "this"}}}}
	for _, m := range []*ir.Node{withSuper, implicit, delegating} {
		l.fillInStackTraceCall(npe, m, "fillInStackTraceUnlocked")
	}
	if len(withSuper.Body.Stmts) != 2 || withSuper.Body.Stmts[1].X.Callee != "fillInStackTraceUnlocked" ||
		withSuper.Body.Stmts[1].X.Sym != "M:java.lang.NullPointerException.fillInStackTraceUnlocked()Ljava/lang/Throwable;" {
		t.Fatalf("after super: %+v", withSuper.Body.Stmts)
	}
	if len(implicit.Body.Stmts) != 1 || len(delegating.Body.Stmts) != 1 {
		t.Fatalf("implicit %d, this(...) %d", len(implicit.Body.Stmts), len(delegating.Body.Stmts))
	}
}

func TestRuntimeJavaNamesUseTheTreePrefix(t *testing.T) {
	// the runtime modules are <prefix>.internal.*, the compiled classes <prefix>.*: Java names strip the latter
	text := namesText("flint.jdk.internal.", "flint.jdk.", "flint.jdk.java.lang.object", "Object_")
	if !strings.Contains(text, `string prefix = "flint.jdk.";`) || strings.Contains(text, "\nimport ") {
		t.Fatal("names: the tree's prefix, and no module-level import (C1)")
	}
	l := g9Library()
	l.u = &Universe{}
	if text := l.boundaryText("flint.jdk.internal.", nil); !strings.Contains(text, "cast(JavaThrowable) e !is null") {
		t.Fatal("boundary: a compiled throwable passes by its root class (its name may be a hand one, C7)")
	}
}

func TestCutOverTypesTakeTheHandModuleNames(t *testing.T) {
	// C7: a type policy/compiled-packages.json lists is flint.<package>.<leaf>; the rest keep flint.jdk
	callable := &ir.Node{K: "Type", Sym: "T:java.util.concurrent.Callable", DKind: "interface", DName: "Callable"}
	future := &ir.Node{K: "Type", Sym: "T:java.util.concurrent.Future", DKind: "interface", DName: "Future"}
	l := &library{types: map[string]*libType{}, opts: LibraryOptions{Prefix: "flint.jdk"},
		cutOver: map[string]bool{"java.util.concurrent.Callable": true}}
	l.base = &ir.State{Corpus: &ir.Corpus{Units: []*ir.Unit{
		{Name: "java.util.concurrent.Callable", Package: "java.util.concurrent", Decls: []*ir.Node{callable}},
		{Name: "java.util.concurrent.Future", Package: "java.util.concurrent", Decls: []*ir.Node{future}}}}}
	l.index()
	if m := l.types["java.util.concurrent.Callable"].module; m != "flint.java.util.concurrent.callable" {
		t.Fatalf("Callable: %s", m)
	}
	if m := l.types["java.util.concurrent.Future"].module; m != "flint.jdk.java.util.concurrent.future" {
		t.Fatalf("Future: %s", m)
	}
	if !l.treeModule("flint.java.util.concurrent.callable") || l.treeModule("flint.java.util.concurrent.future") {
		t.Fatal("treeModule")
	}
}

func TestThrowableMembersOnCompiledClasses(t *testing.T) {
	// C2: Throwable#getMessage() is the runtime's dispatch with the receiver; CL81: a root class over druntime's
	// extends the runtime's JavaThrowable, which declares the members, and declares none itself
	l := g9Library()
	sym := "M:java.lang.Throwable.getMessage()Ljava/lang/String;"
	l.calls.elements = map[string]string{sym: "java.lang.Throwable#getMessage()"}
	f, r := l.calls.Callee(&ir.Node{K: "Type", Sym: "T:a.Q"}, sym, "La/E;")
	if r != nil || f.Template != "javaGetMessage($0)" || f.Static {
		t.Fatalf("getMessage: %+v %+v", f, r)
	}
	thr := g9Type("Throwable", "class", nil, nil)
	thr.Sym, thr.Element = "T:java.lang.Throwable", "java.lang.Throwable"
	own := g9Method("Root", "getCause", "Throwable")
	own.Name = "getCause"
	root := g9Type("Root", "class", nil, []string{"Exception"}, own)
	root.Super = "Ljava/lang/Throwable;"
	l = g9Library(thr, root)
	l.types["java.lang.Throwable"].lang = "Throwable"
	l.throwableRoots = map[*ir.Node]bool{}
	l.throwableMembersRoots()
	names := map[string]int{}
	for _, m := range root.Members {
		names[m.Name]++
	}
	if names["getMessage"] != 0 || names["getCause"] != 1 || names["initCause"] != 0 || root.Bases[0] != "JavaThrowable" ||
		hasWord(root.Bases, "ThrowableMembers") || !hasWord(root.Imports, "!JavaThrowable=flint.jdk.internal.throwables.JavaThrowable") {
		t.Fatalf("members %v, bases %v, imports %v", names, root.Bases, root.Imports)
	}
	if f.Attrs == nil || strings.Join(f.Attrs, " ") != "nothrow" {
		t.Fatalf("getMessage's attributes (library.json, CL81): %v", f.Attrs)
	}
}

func TestR8NoArgumentConstructorInLibraryMode(t *testing.T) {
	// C3: the protected (line, file) constructor carries the inferred attributes; CL82: the no-argument constructor is
	// plain and out of line, so a throw site passes no file and line (size_t.max fits no other overload's int)
	ctor := &ir.Node{K: "Method", Role: "ctor", Name: "<init>", Element: "a.E#<init>()", Attrs: []string{"pure", "nothrow", "@nogc"},
		Params: []*ir.Node{{K: "Param", Local: "F", DName: "file", DType: "string", Implicit: true},
			{K: "Param", Local: "N", DName: "line", DType: "size_t", Implicit: true}},
		Body: &ir.Node{K: "Block"}}
	text, _ := (&Printer{Library: true}).method(ctor, nil, nil)
	for _, want := range []string{"pragma(inline, false) this() pure nothrow @nogc\n{\n    this(size_t.max, null);\n}",
		"protected this(size_t line, string file) pure nothrow @nogc"} {
		if !strings.Contains(text, want) {
			t.Fatalf("missing %q in\n%s", want, text)
		}
	}
}

func TestJavadocBeforeADeclaration(t *testing.T) {
	// C5: the /** */ comment right before the declaration (positions in UTF-16 units), never a plain /* one
	src := "/** Café \U0001F600 docs. */\n    @Override\n    public int f() {}\n/* plain */ int g;\n/** a */ x; int h;"
	units := utf16.Encode([]rune(src))
	at := func(s string) int { return len(utf16.Encode([]rune(src[:strings.Index(src, s)]))) }
	if got := javadocBefore(units, at("@Override")); got != "/** Café \U0001F600 docs. */" {
		t.Fatalf("f: %q", got)
	}
	if got := javadocBefore(units, at("int g")); got != "" {
		t.Fatalf("plain comment: %q", got)
	}
	if got := javadocBefore(units, at("int h")); got != "" {
		t.Fatalf("not right before: %q", got)
	}
}

func TestThrowableFamilyForTheCutover(t *testing.T) {
	// cutover-2 items 2, 3, 4: Error extends D's Exception; the cause is the class's own field, moved out of D's next
	// after a druntime super(..., cause); Throwable's four-argument form records enableSuppression; a (String,
	// Throwable) constructor gets the typeof(null) template
	thr := g9Type("Throwable", "class", nil, nil)
	thr.Sym, thr.Element = "T:java.lang.Throwable", "java.lang.Throwable"
	mk := func(sym string) *ir.Node {
		return &ir.Node{K: "CtorCall", Kind: "super", Sym: sym}
	}
	ctor := &ir.Node{K: "Method", Role: "ctor", Body: &ir.Node{K: "Block", Stmts: []*ir.Node{
		mk("M:java.lang.Throwable.<init>(Ljava/lang/String;Ljava/lang/Throwable;ZZ)V")}},
		Params: []*ir.Node{{K: "Param", DName: "message", Local: "L1"}, {K: "Param", DName: "cause", Local: "L2"},
			{K: "Param", DName: "enableSuppression", Type: "Z", Local: "L3"}, {K: "Param", Type: "Z", Local: "L4"}}}
	causeCtor := &ir.Node{K: "Method", Role: "ctor", Element: "a.Error#<init>(String,Throwable)",
		Params: []*ir.Node{{K: "Param", DName: "message", DType: "string"}, {K: "Param", DName: "cause",
			Type: "Ljava/lang/Throwable;", DType: "Throwable"},
			{K: "Param", Local: "F", DName: "file", DType: "string", Implicit: true},
			{K: "Param", Local: "N", DName: "line", DType: "size_t", Implicit: true}},
		Body: &ir.Node{K: "Block"}}
	errT := g9Type("Error", "class", nil, []string{"Throwable"}, ctor, causeCtor)
	errT.Super = "Ljava/lang/Throwable;"
	l := g9Library(thr, errT)
	l.types["java.lang.Throwable"].lang = "Throwable"
	l.throwableRoots = map[*ir.Node]bool{}
	l.throwableMembersRoots()
	// CL81: JavaThrowable (a D Exception) holds the cause and the suppressed list
	if errT.Bases[0] != "JavaThrowable" || hasWord(errT.Bases, "ThrowableMembers") {
		t.Fatalf("bases %v", errT.Bases)
	}
	for _, m := range errT.Members {
		if m.K == "Field" {
			t.Fatalf("a field of its own: %s", m.Name)
		}
	}
	l.rootThrowableCtors()
	if len(ctor.Body.Stmts) != 3 || ctor.Body.Stmts[1].X.Callee != "takeCause_" ||
		ctor.Body.Stmts[2].X.Callee != "setSuppression_" || ctor.Body.Stmts[2].X.Args[0].DName != "enableSuppression" {
		t.Fatalf("four-argument constructor: %+v", ctor.Body.Stmts)
	}
	l.nullCauseCtors()
	found := false
	for _, m := range errT.Members {
		if m.Role == "ctor" && len(m.Params) == 4 && m.Params[1].DType == "typeof(null)" && ir.IsLazy(m) {
			found = true
		}
	}
	if !found {
		t.Fatal("no typeof(null) template constructor")
	}
}

func TestMostVisibleOverloadIsPrintedFirst(t *testing.T) {
	// oracle-coverage-3: StringConcatHelper.prepend(2L, buf, false) from another module skipped the private boolean
	// head and ran the char overload; CL64 prints a most visible member first, CL65 counts the calls it affected
	head := g9Method("H", "prepend", "long", "long", "byte[]", "bool")
	head.Sym, head.DMods = "M:a.H.prepend(J[BZ)J", []string{"private", "static"}
	pkg := g9Method("H", "prepend", "long", "long", "byte[]", "bool", "string")
	pkg.Sym, pkg.DMods = "M:a.H.prepend(J[BZLjava/lang/String;)J", []string{"package", "static"}
	char := g9Method("H", "prepend", "long", "long", "byte[]", "wchar")
	char.Sym, char.DMods = "M:a.H.prepend(J[BC)J", []string{"private", "static"}
	same := g9Method("H", "mix", "long")
	same.DMods = []string{"private", "static"}
	h := g9Type("H", "class", nil, nil, head, same, pkg, char)
	call := &ir.Node{K: "DCall", Sym: head.Sym, Callee: "H.prepend"}
	own := &ir.Node{K: "DCall", Sym: head.Sym, Callee: "prepend"}
	caller := g9Method("U", "use", "long")
	caller.Body = &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "Return", X: call}, {K: "Expr", X: own}}}
	l := g9Library(h, g9Type("U", "class", nil, nil, caller))
	sets, sites := l.visibleHeads()
	if sets != 1 || sites != 1 || g9Noted(l, "CL64") != 1 || g9Noted(l, "CL65") != 1 {
		t.Fatalf("sets %d, sites %d", sets, sites)
	}
	if h.Members[0] != pkg || h.Members[2] != head || h.Members[1] != same || h.Members[3] != char {
		t.Fatalf("order %s %s %s %s", h.Members[0].Sym, h.Members[1].Sym, h.Members[2].Sym, h.Members[3].Sym)
	}
	if sets, sites := l.visibleHeads(); sets != 0 || sites != 0 {
		t.Fatalf("printed again: %d sets, %d sites", sets, sites)
	}
	// a protected head before a package member: inside the package, package counts as public, so DMD starts at the
	// package member (the order a rank of protected over package would keep)
	prot := g9Method("P", "g", "string", "bool")
	prot.Sym, prot.DMods = "M:a.P.g(Z)Ljava/lang/String;", []string{"protected", "static"}
	pk := g9Method("P", "g", "string", "wchar")
	pk.Sym, pk.DMods = "M:a.P.g(C)Ljava/lang/String;", []string{"package", "static"}
	p := g9Type("P", "class", nil, nil, prot, pk)
	sub := g9Method("Q", "use", "string")
	sub.Body = &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "Return", X: &ir.Node{K: "DCall", Sym: prot.Sym, Callee: "P.g"}}}}
	l = g9Library(p, g9Type("Q", "class", nil, []string{"P"}, sub))
	if sets, sites := l.visibleHeads(); sets != 1 || sites != 1 || p.Members[0] != pk || p.Members[1] != prot {
		t.Fatalf("protected head: %d sets, %d sites", sets, sites)
	}
	// from outside the package the package member is private: DMD starts at the protected one, which is first
	// among the members that caller can reach
	if got := skippedFrom(p.Members, "flint.jdk.a.p", "flint.jdk.b.q"); got != 1 {
		t.Fatalf("outside the package DMD starts at %d", got)
	}
}
