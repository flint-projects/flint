// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"strings"
	"testing"

	"flint/tools/porter/internal/ir"
)

// G9's rules on instantiated templates and lowered bodies (library_instances.go, CL21a/r and CL26–CL42): each test
// pins the decision on the shape of the D error that motivated the rule, so the error class can't come back as a
// surprise of the whole-library build (tools/compile_library.py surprises).

// g9Type is a stage-L type for the fixtures: name `T:a.Name`, its D kind, type parameters, bases and members.
func g9Type(name, kind string, params []string, bases []string, members ...*ir.Node) *ir.Node {
	t := &ir.Node{K: "Type", Sym: "T:a." + name, Name: "a." + name, DKind: kind, DName: name, Element: "a." + name,
		Bases: bases, Members: members, JavaKind: kind}
	for _, p := range params {
		t.TypeParams = append(t.TypeParams, &ir.Node{K: "TypeParam", Name: p, DName: p, Sym: "V:" + p})
	}
	return t
}

// g9Method is a method with D parameter types and a result.
func g9Method(owner, name, ret string, params ...string) *ir.Node {
	m := &ir.Node{K: "Method", Role: "method", Name: name, DName: name, DType: ret, Sym: "M:a." + owner + "." + name + "()V",
		Element: "a." + owner + "#" + name + "(" + strings.Join(params, ",") + ")"}
	for i, p := range params {
		m.Params = append(m.Params, &ir.Node{K: "Param", Name: "p" + string(rune('0'+i)), DType: p, Local: "L" + string(rune('1'+i))})
	}
	return m
}

// g9Library is a library over one unit per top-level type, indexed as CompileLibrary indexes its declared corpus.
func g9Library(types ...*ir.Node) *library {
	l := &library{types: map[string]*libType{}, opts: LibraryOptions{Prefix: "flint.jdk"}, stubs: map[*ir.Node]string{}}
	c := &ir.Corpus{}
	l.calls = &libCalls{l: l, nodes: map[string]*ir.Node{}}
	var index func(u *ir.Unit, t *ir.Node, outer *libType)
	index = func(u *ir.Unit, t *ir.Node, outer *libType) {
		id := libCanonical(strings.TrimPrefix(t.Sym, "T:"))
		lt := &libType{id: id, binary: id, node: t, unit: u, outer: outer, dname: dNameOf(t), module: u.DModule,
			d: u.DModule + "." + dNameOf(t)}
		l.types[id], l.calls.nodes[id] = lt, t
		l.order = append(l.order, id)
		for _, m := range t.Members {
			if m.K == "Type" {
				index(u, m, lt)
			}
		}
	}
	for _, t := range types {
		u := &ir.Unit{Name: strings.TrimPrefix(t.Sym, "T:"), DModule: "flint.jdk.a." + strings.ToLower(t.DName),
			Decls: []*ir.Node{t}}
		c.Units = append(c.Units, u)
		index(u, t, nil)
	}
	l.final = &ir.State{Corpus: c}
	l.analysis = &analysis{l: l, findings: map[string]*AnalysisFinding{}}
	l.census = &LibraryCensus{perType: map[string]*[2]int{}}
	l.census.Bodies.StubbedBy, l.census.Bodies.StubbedBySlice = map[string]int{}, map[string]int{}
	return l
}

func g9Noted(l *library, rule string) int {
	if f := l.analysis.findings[rule]; f != nil {
		return f.Count
	}
	return 0
}

func TestG9TemplateUsesAndDeduction(t *testing.T) {
	uses := templateUses("Map!(K, List!V)")
	if len(uses) != 2 || uses[0] != "Map!(K, List!V)" || uses[1] != "List!V" {
		t.Fatalf("templateUses: %q", uses)
	}
	// CL27: Java's <U, T extends U> uniCopyStage(CompletableFuture<T>) has a D template parameter no argument names
	m := &ir.Node{K: "Method", Name: "uniCopyStage", TypeParams: []*ir.Node{{K: "TypeParam", Name: "U", DName: "U"}},
		Params: []*ir.Node{{K: "Param", DType: "CompletableFuture!T"}}}
	if got := uninferable(m); got != "U" {
		t.Fatalf("uninferable: %q", got)
	}
	// CL27: DMD doesn't deduce through a template instance spelled through its module (CL18's qualified spelling)
	m = &ir.Node{K: "Method", Name: "unmodifiableList", TypeParams: []*ir.Node{{K: "TypeParam", Name: "T", DName: "T"}},
		Params: []*ir.Node{{K: "Param", DType: "flint.jdk.java.util.list.List!T"}}}
	if got := uninferable(m); got != "T" {
		t.Fatalf("uninferable through a qualified instance: %q", got)
	}
	m.Params[0].DType = "List!T"
	if got := uninferable(m); got != "" {
		t.Fatalf("an imported instance deduces: %q", got)
	}
}

func TestG9CanonicalSpelling(t *testing.T) {
	if !sameSpelling("Spliterator!(int)", "Spliterator!int") ||
		!sameSpelling("flint.jdk.java.util.Collections.X!(E)", "X!E") || sameSpelling("List!int", "List!long") {
		t.Fatal("sameSpelling")
	}
}

// instanceFixture is PrimitiveIteratorOfInt : PrimitiveIterator!(int, IntConsumer), PrimitiveIterator(T, C) :
// Iterator!T, as the compiled java.util declares them.
func instanceFixture() *library {
	iter := g9Type("Iterator", "interface", []string{"T"}, nil, g9Method("Iterator", "next", "T"))
	prim := g9Type("PrimitiveIterator", "interface", []string{"T", "C"}, []string{"Iterator!T"})
	ofInt := g9Type("PrimitiveIteratorOfInt", "interface", nil, []string{"PrimitiveIterator!(int, IntConsumer)"})
	return g9Library(iter, prim, ofInt)
}

func TestG9CovarianceThroughInstances(t *testing.T) {
	// CL2c: IntPipeline's iterator() returns PrimitiveIteratorOfInt where AbstractPipeline declares Iterator!int
	l := instanceFixture()
	if !l.covariant("PrimitiveIteratorOfInt", "Iterator!int") {
		t.Fatal("PrimitiveIteratorOfInt is an Iterator!int through PrimitiveIterator!(int, IntConsumer)")
	}
	if l.covariant("PrimitiveIteratorOfInt", "Iterator!long") || l.covariant("Iterator!int", "PrimitiveIteratorOfInt") {
		t.Fatal("covariance holds only towards an instance the chain names")
	}
	if l.covariant("int", "Object") || !l.covariant("PrimitiveIteratorOfInt", "Object") {
		t.Fatal("covariance to Object is a class's")
	}
	// a type parameter is covariant through its Java bound (T_SPLITR extends Spliterator.OfPrimitive)
	l.bounds = map[string]string{"T_SPLITR": "PrimitiveIteratorOfInt"}
	if !l.covariant("T_SPLITR", "Iterator!int") {
		t.Fatal("a bounded type parameter")
	}
}

func TestG9InstanceMismatch(t *testing.T) {
	// CL37: D's instances are unrelated classes (a Java wildcard is the Object instance)
	l := instanceFixture()
	if got := l.instanceMismatch("PrimitiveIteratorOfInt", "Iterator!Object"); got == "" {
		t.Fatal("PrimitiveIteratorOfInt is no Iterator!Object")
	}
	if got := l.instanceMismatch("PrimitiveIteratorOfInt", "Iterator!(int)"); got != "" {
		t.Fatalf("PrimitiveIteratorOfInt is an Iterator!int: %s", got)
	}
	if got := l.instanceMismatch("Unrelated", "Iterator!Object"); got != "" {
		t.Fatalf("an unknown type isn't judged: %s", got)
	}
	if d := l.javaToD("Ljava/util/function/Supplier<!+La/Iterator<Ljava/lang/Integer;>;>;"); d != "" {
		t.Fatalf("Supplier isn't declared in the fixture: %q", d)
	}
	if d := l.javaToD("La/Iterator<!+Ljava/lang/Integer;>;"); d != "Iterator!(int)" {
		t.Fatalf("javaToD over a captured wildcard: %q", d)
	}
}

func TestG9SplitDefaults(t *testing.T) {
	// CL26: a class that declares one of an interface's defaults can't also mix the Defaults in (dispatch through the
	// interface reaches the mixin's copy); it takes the other defaults as its own members
	w := g9Method("C", "w", "C", "int")
	w.Mods, w.Body = []string{"default"}, &ir.Node{K: "Block"}
	z := g9Method("C", "z", "int")
	z.Mods, z.Body = []string{"default"}, &ir.Node{K: "Block"}
	iface := g9Type("C", "interface", nil, nil, w, z)
	own := g9Method("Impl", "w", "C", "int")
	impl := g9Type("Impl", "class", nil, []string{"C"}, own)
	l := g9Library(iface, impl)
	if !l.splitDefaults(impl, "C.Defaults", iface) {
		t.Fatal("the mixin is split")
	}
	var names []string
	for _, m := range impl.Members {
		names = append(names, m.Name+"@"+m.Element)
	}
	if len(impl.Members) != 2 || impl.Members[1].Name != "z" || !strings.HasSuffix(impl.Members[1].Element, "@a.Impl") {
		t.Fatalf("members: %v", names)
	}
	// V7: the generic Defaults' `alias T = R3_0;` would shadow the class's own T (ServiceLoader.ProviderSpliterator<T>
	// implements Spliterator<Provider<T>>)
	gw := g9Method("S", "each", "void", "Consumer!T")
	gw.Mods, gw.Body = []string{"default"}, &ir.Node{K: "Block"}
	gi := g9Type("S", "interface", []string{"T"}, nil, gw)
	gc := g9Type("P", "class", []string{"T"}, []string{"S!(Provider!T)"})
	l = g9Library(gi, gc)
	if !l.splitDefaults(gc, "S!(Provider!T).Defaults!(Provider!T)", gi) {
		t.Fatal("a parameter name clash splits the mixin")
	}
	if len(gc.Members) != 1 || gc.Members[0].Params[0].DType != "Consumer!(Provider!T)" {
		t.Fatalf("the copy takes the class's argument: %+v", gc.Members)
	}
	gc2 := g9Type("Q", "class", []string{"T"}, []string{"S!T"})
	l = g9Library(gi, gc2)
	if l.splitDefaults(gc2, "S!T.Defaults!T", gi) {
		t.Fatal("the same parameter as the argument doesn't clash")
	}
}

func TestG9InstanceCollisions(t *testing.T) {
	// CL29: FindSink(T, O)'s accept(T) and CL15a's accept(int) are one function in FindSink!(int, OptionalInt)
	accept := g9Method("F", "accept", "void", "T")
	declared := g9Method("F", "accept", "void", "int")
	declared.By, declared.Element, declared.DMods = "compile-library", "a.Sink#accept(int)@a.F", []string{"abstract"}
	f := g9Type("F", "class", []string{"T"}, nil, accept, declared)
	user := g9Type("U", "class", nil, []string{"F!int"})
	l := g9Library(f, user)
	l.checkInstanceCollisions()
	if declared.Facts[staticIfFact] != "!(is(int == T))" || accept.Facts != nil {
		t.Fatalf("static if: %v / %v", declared.Facts, accept.Facts)
	}
	text := (&Printer{}).instanceConditional(declared, f, 4, nil, "abstract void accept(int p0);")
	if !strings.HasPrefix(text, "static if (!(is(int == T)))\n{\n    abstract void accept(int p0);\n}") {
		t.Fatalf("printed:\n%s", text)
	}
}

func TestG9JavaObjectNeedsObjectEquals(t *testing.T) {
	// CL28: R11's mixin calls this.equals(other) with an Object (java.net.HostPortrange declares equals(HostPortrange))
	hash := g9Method("H", "hashCode", "int")
	eq := g9Method("H", "equals", "bool", "H")
	h := g9Type("H", "class", nil, nil, hash, eq)
	h.Mixins = []string{"JavaObject"}
	l := g9Library(h)
	l.checkJavaObject()
	if hasWord(h.Mixins, "JavaObject") || g9Noted(l, "CL28") != 1 {
		t.Fatal("JavaObject without equals(Object)")
	}
	eq.Params[0].DType = "Object"
	h.Mixins = []string{"JavaObject"}
	l.checkJavaObject()
	if !hasWord(h.Mixins, "JavaObject") {
		t.Fatal("JavaObject with equals(Object) stays")
	}
}

func TestG9ForwardersReachAConcreteCompatibleBase(t *testing.T) {
	// CL21a: super.get() can't call a base's abstract get(TemporalField); CL21r: `return super.f()` can't narrow
	abs := g9Method("B", "get", "int", "TemporalField")
	abs.DMods = []string{"abstract"}
	wide := g9Method("B", "child", "Iterator!int")
	wide.Body = &ir.Node{K: "Block"}
	base := g9Type("B", "class", nil, nil, abs, wide)
	derived := g9Type("D", "class", nil, []string{"B"})
	derived.Super = "La/B;"
	iter := instanceFixture()
	l := g9Library(append([]*ir.Node{base, derived}, iter.final.Corpus.Units[0].Decls[0],
		iter.final.Corpus.Units[1].Decls[0], iter.final.Corpus.Units[2].Decls[0])...)
	if !l.abstractInBase(derived, "get(TemporalField)") {
		t.Fatal("the base declares get abstract")
	}
	if l.abstractInBase(derived, "child()") {
		t.Fatal("child() is concrete")
	}
	if l.forwardable(derived, dsig{name: "child", ret: "PrimitiveIteratorOfInt"}) {
		t.Fatal("Iterator!int doesn't convert to PrimitiveIteratorOfInt")
	}
	if !l.forwardable(derived, dsig{name: "child", ret: "Iterator!int"}) {
		t.Fatal("the same result forwards")
	}
}

func TestG9BodyRefusals(t *testing.T) {
	jar := g9Type("JarEntry", "class", nil, nil)
	l := g9Library(jar)
	// CL34: JarEntry(JarEntry je) { this((ZipEntry) je); } resolves to itself once the upcast is gone
	self := &ir.Node{K: "Method", Role: "ctor", Sym: "M:a.JarEntry.<init>(La/JarEntry;)V", Element: "a.JarEntry#<init>(JarEntry)",
		Body: &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "CtorCall", Kind: "this", Sym: "M:a.JarEntry.<init>(La/ZipEntry;)V",
			Args: []*ir.Node{{K: "Local", Local: "L1", T: "La/JarEntry;"}}}}}}
	if why := l.bodyRefusal(jar, self); !strings.HasPrefix(why, "CL34") {
		t.Fatalf("CL34: %q", why)
	}
	// CL35: R23's Any is a struct: no `is null`
	isNull := &ir.Node{K: "Method", Role: "method", Sym: "M:a.JarEntry.n(Ljava/lang/Object;)Z",
		Params: []*ir.Node{{K: "Param", Local: "L1", DType: "Any"}},
		Body: &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "Return", X: &ir.Node{K: "Is",
			L: &ir.Node{K: "Local", Local: "L1", T: "Ljava/lang/Object;"}, R: &ir.Node{K: "Lit", T: "N"}}}}}}
	if why := l.bodyRefusal(jar, isNull); !strings.HasPrefix(why, "CL35") {
		t.Fatalf("CL35: %q", why)
	}
	// CL35: a string is no CharSequence
	assign := &ir.Node{K: "Method", Role: "method", Sym: "M:a.JarEntry.s()V", Body: &ir.Node{K: "Block",
		Stmts: []*ir.Node{{K: "ExprStmt", X: &ir.Node{K: "Assign", Lhs: &ir.Node{K: "Local", T: "Ljava/lang/CharSequence;"},
			Rhs: &ir.Node{K: "Lit", T: "Ljava/lang/String;", C: "s:6e"}}}}}}
	if why := l.bodyRefusal(jar, assign); !strings.HasPrefix(why, "CL35") {
		t.Fatalf("CL35 string: %q", why)
	}
	// CL36: Java's raw `new HashMap(properties)` names the template without arguments
	hm := g9Type("HashMap", "class", []string{"K", "V"}, nil)
	l = g9Library(jar, hm)
	raw := &ir.Node{K: "Method", Role: "method", Sym: "M:a.JarEntry.r()V", Body: &ir.Node{K: "Block",
		Stmts: []*ir.Node{{K: "ExprStmt", X: &ir.Node{K: "New", DType: "HashMap", Sym: "M:a.HashMap.<init>()V"}}}}}
	if why := l.bodyRefusal(jar, raw); !strings.HasPrefix(why, "CL36") {
		t.Fatalf("CL36: %q", why)
	}
	if why := l.bodyRefusal(hm, raw); why != "" {
		t.Fatalf("inside the template the bare name is the current instance: %q", why)
	}
}

func TestG9ValueParameters(t *testing.T) {
	// CL42: CountedCompleter's `return null` for T, which CountedCompleter!int binds to a value type
	get := g9Method("CC", "getRawResult", "T")
	get.Body = &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "Return", X: &ir.Node{K: "Lit", T: "N"}}}}
	cc := g9Type("CC", "class", []string{"T"}, nil, get)
	user := g9Type("Task", "class", nil, []string{"CC!int"})
	l := g9Library(cc, user)
	if why := l.valueRefusal(cc, get); !strings.HasPrefix(why, "CL42") {
		t.Fatalf("CL42: %q", why)
	}
	l = g9Library(cc, g9Type("Task", "class", nil, []string{"CC!Object"}))
	if why := l.valueRefusal(cc, get); why != "" {
		t.Fatalf("only class instances: %q", why)
	}
}

func TestG9ThrowableAmbiguity(t *testing.T) {
	// CL40: InvalidClassException(String) with R8's file and line answers (string, string) as (String, String) does
	fileLine := func() []*ir.Node {
		return []*ir.Node{{K: "Param", Local: "F", DType: "string", Implicit: true, Init: &ir.Node{K: "DSym"}},
			{K: "Param", Local: "N", DType: "size_t", Implicit: true, Init: &ir.Node{K: "DSym"}}}
	}
	one := &ir.Node{K: "Method", Role: "ctor", Element: "a.E#<init>(String)",
		Params: append([]*ir.Node{{K: "Param", DType: "string"}}, fileLine()...)}
	two := &ir.Node{K: "Method", Role: "ctor", Element: "a.E#<init>(String,String)",
		Params: append([]*ir.Node{{K: "Param", DType: "string"}, {K: "Param", DType: "string"}}, fileLine()...)}
	e := g9Type("E", "class", nil, nil, one, two)
	l := g9Library(e)
	l.throwableAmbiguity()
	if len(one.Params) != 1 || len(two.Params) != 4 || g9Noted(l, "CL40") != 1 {
		t.Fatalf("CL40: %d %d", len(one.Params), len(two.Params))
	}
}

func TestG9HelperShadowed(t *testing.T) {
	// CL41: StringUTF16 declares checkIndex(int, byte[]), which hides B31's checkIndex helper in its bodies
	own := g9Method("S", "checkIndex", "void", "int", "byte[]")
	body := &ir.Node{K: "Method", Role: "method", Body: &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "ExprStmt",
		X: &ir.Node{K: "CheckedIndex", X: &ir.Node{K: "Local"}, I: &ir.Node{K: "Lit", T: "I", C: "0"}}}}}}
	s := g9Type("S", "class", nil, nil, own)
	if why := g9Library(s).helperShadowed(s, body); !strings.HasPrefix(why, "CL41") {
		t.Fatalf("CL41: %q", why)
	}
	other := g9Type("O", "class", nil, nil)
	if why := g9Library(other).helperShadowed(other, body); why != "" {
		t.Fatalf("no shadow: %q", why)
	}
}

func TestG9HandTypesInEngineBindings(t *testing.T) {
	// CL32: the binding's D function returns the hand-written SecureRandom where the tree compiles its own
	sr := g9Type("SecureRandom", "class", nil, nil)
	l := g9Library(sr)
	l.types["a.SecureRandom"].module = "flint.jdk.java.security.securerandom"
	source := "module flint.java.security.internal.getinstance;\n\n" +
		"import flint.java.security.securerandom : SecureRandom;\n\n" +
		"SecureRandom defaultSecureRandom() pure nothrow @nogc\n{\n    return null;\n}\n"
	if got := l.handTypesIn(source, "defaultSecureRandom"); got != "flint.java.security.securerandom.SecureRandom" {
		t.Fatalf("CL32: %q", got)
	}
	if got := l.handTypesIn(strings.ReplaceAll(source, "SecureRandom defaultSecureRandom()", "int defaultSecureRandom()"),
		"defaultSecureRandom"); got != "" {
		t.Fatalf("a basic type: %q", got)
	}
}

func TestG9DefaultsImportsAreScoped(t *testing.T) {
	// CL14i inside the default method: a Defaults body's names are imported in the function body, neither at the
	// mixing module's level (which reordered DMD's analysis into the ForkJoinTask!Void / CompletableFuture cycle) nor in
	// the mixin template (processed while the mixing class is analysed: EntrySetView's "has forward references")
	iter := g9Type("Iterator", "interface", []string{"T"}, nil)
	iter.Imports = []string{"Iterator=flint.jdk.java.util.iterator.Iterator",
		"UnsupportedOperationException=flint.jdk.java.lang.unsupportedoperationexception.UnsupportedOperationException",
		"Unused=flint.jdk.a.unused.Unused"}
	got := withBodyImports(iter, nil, "void remove()\n{\n    throw new UnsupportedOperationException(\"remove\");\n}")
	want := "void remove()\n{\n    import flint.jdk.java.lang.unsupportedoperationexception : UnsupportedOperationException;\n" +
		"    throw new UnsupportedOperationException(\"remove\");\n}"
	if got != want {
		t.Fatalf("withBodyImports:\n%s", got)
	}
	if got := withBodyImports(iter, nil, "bool hasNext()\n{\n    return false;\n}"); strings.Contains(got, "import") {
		t.Fatalf("no names, no imports:\n%s", got)
	}
	if instanceSpelling(iter) != "Iterator!(T)" {
		t.Fatalf("instanceSpelling: %q", instanceSpelling(iter))
	}
}

func TestG9ValidateSwitch(t *testing.T) {
	// --validate off turns the refusing rules off for the surprises metric's other tree
	l := g9Library(g9Type("E", "class", nil, nil))
	l.opts.NoValidate = true
	m := &ir.Node{K: "Method", Name: "f", TypeParams: []*ir.Node{{K: "TypeParam", Name: "U", DName: "U"}}}
	if l.validating() || l.bodyRefusal(l.calls.nodes["a.E"], &ir.Node{K: "Method", Body: &ir.Node{K: "Block"}}) != "" ||
		uninferable(m) != "U" {
		t.Fatal("validate off")
	}
}

func TestG9DefaultsBodiesLeaveTheModuleImports(t *testing.T) {
	// CL14i: names only a Defaults body uses (it imports them itself) don't become module imports
	text := "interface I\n{\n    Sig f();\n\n    mixin template Defaults()\n    {\n        Sig f()\n        {\n" +
		"            import m.spined : Spined;\n            return new Spined();\n        }\n    }\n}\n"
	named := codeIdentifiers(withoutDefaultsBodies(text))
	if !named["Sig"] || named["Spined"] {
		t.Fatalf("names: Sig %v, Spined %v\n%s", named["Sig"], named["Spined"], withoutDefaultsBodies(text))
	}
}

func TestG9BodyOnlyImportsAreLocal(t *testing.T) {
	// CL48: an import only a function body needs is declared in it; a declaration's stays at module level
	region := "class C : Base\n{\n    Sig f(Arg a)\n    {\n        auto x = new Helper();\n        return null;\n    }\n\n" +
		"    static if (is(T == int))\n    {\n        abstract void g();\n    }\n}\n"
	imports := map[string]string{"Base": "m.base.Base", "Sig": "m.sig.Sig", "Arg": "m.arg.Arg", "Helper": "m.helper.Helper"}
	names, text := localizeImports(region, imports, nil)
	if !names["Base"] || !names["Sig"] || !names["Arg"] || names["Helper"] {
		t.Fatalf("module names: %v", names)
	}
	want := "    {\n        import m.helper : Helper;\n        auto x = new Helper();"
	if !strings.Contains(text, want) {
		t.Fatalf("body import:\n%s", text)
	}
	if strings.Count(text, "import") != 1 {
		t.Fatalf("one import:\n%s", text)
	}
}

func TestG9LocalClasses(t *testing.T) {
	// CL44/CL45: a lambda class (B50) says @safe on its functions, mixes its interface's Defaults in, and implements
	// Object's equals that the interface redeclares with identity
	and := g9Method("P", "and", "P!T", "P!T")
	and.Mods, and.Body = []string{"default"}, &ir.Node{K: "Block"}
	test := g9Method("P", "test", "bool", "T")
	eq := g9Method("P", "equals", "bool", "Object")
	p := g9Type("P", "interface", []string{"T"}, nil, test, and, eq)
	own := &ir.Node{K: "Method", Role: "method", Name: "test", DName: "test", DType: "bool",
		Params: []*ir.Node{{K: "Param", DType: "E"}}}
	lambda := &ir.Node{K: "Type", DKind: "class", DName: "Lambda1", Bases: []string{"P!E"}, Members: []*ir.Node{own}}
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
	if len(lambda.Mixins) != 1 || lambda.Mixins[0] != "P!(E).Defaults!(E)" {
		t.Fatalf("CL45 mixin: %v", lambda.Mixins)
	}
	var equals *ir.Node
	for _, x := range lambda.Members {
		if x.Name == "equals" {
			equals = x
		}
	}
	if equals == nil || equals.Body.Kind != "lines" || equals.Body.Names[0] != "return this is p0;" {
		t.Fatalf("CL45 equals: %+v", equals)
	}
	// CL47: two interface functions with one parameter list and incompatible results
	next1 := g9Method("I1", "next", "int")
	next2 := g9Method("I2", "next", "Nullable!int")
	i1 := g9Type("I1", "interface", nil, nil, next1)
	i2 := g9Type("I2", "interface", nil, nil, next2)
	adapter := &ir.Node{K: "Type", DKind: "class", DName: "Adapter", Bases: []string{"I1", "I2"}}
	m2 := &ir.Node{K: "Method", Role: "method", Element: "a.Q#it()", Body: &ir.Node{K: "Block",
		Stmts: []*ir.Node{{K: "LocalClass", Decl: adapter}}}}
	l = g9Library(i1, i2, host)
	if why := l.localClasses(host, m2); !strings.HasPrefix(why, "CL47") {
		t.Fatalf("CL47: %q", why)
	}
}

func TestG9AmbiguousCall(t *testing.T) {
	// CL46: a NodeBuilderOfInt is an IntConsumer and a Consumer!int, both forEachRemaining overloads' parameters
	ic := g9Type("IntConsumer", "interface", nil, nil)
	cons := g9Type("Consumer", "interface", []string{"T"}, nil)
	nb := g9Type("NodeB", "interface", nil, []string{"IntConsumer", "Consumer!int"})
	f1 := g9Method("Sp", "forEachRemaining", "void", "IntConsumer")
	f2 := g9Method("Sp", "forEachRemaining", "void", "Consumer!int")
	sp := g9Type("Sp", "interface", nil, nil, f1, f2)
	l := g9Library(ic, cons, nb, sp)
	call := &ir.Node{K: "Call", Sym: f1.Sym, Recv: &ir.Node{K: "Local", T: "La/Sp;"},
		Args: []*ir.Node{{K: "Local", T: "La/NodeB;"}}}
	if why := l.ambiguousCall(call, f1); !strings.HasPrefix(why, "CL46") {
		t.Fatalf("CL46: %q", why)
	}
	call.Args[0].T = "La/IntConsumer;"
	if why := l.ambiguousCall(call, f1); why != "" {
		t.Fatalf("an exact match resolves: %q", why)
	}
}

func TestG9OuterFromHoistedType(t *testing.T) {
	// CL43: R13 declares a member type of a generic type at module level, where `this.outer` doesn't exist
	itrs := g9Type("Itrs", "class", nil, nil)
	outer := g9Type("Queue", "class", []string{"E"}, nil, itrs)
	l := g9Library(outer)
	l.types["a.Itrs"].hoisted = true
	m := &ir.Node{K: "Method", Role: "method", Body: &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "ExprStmt",
		X: &ir.Node{K: "GetField", Recv: &ir.Node{K: "This", Depth: 1}, Sym: "F:a.Queue.count:I"}}}}}
	if why := l.bodyRefusal(itrs, m); !strings.HasPrefix(why, "CL43") {
		t.Fatalf("CL43: %q", why)
	}
}
