// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"strconv"
	"strings"
	"testing"

	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/ir"
	"flint/tools/porter/internal/tables"
)

func TestErasedSignaturesFollowJLS46(t *testing.T) {
	// oracle.json "library" erasedInstances: a type variable is its first bound's erasure, Object without one; a
	// parameterized type is its class; an array erases its element
	scope := typeVarScope{
		{Name: "K", Bounds: []string{"Ljava/lang/Comparable<-TK;>;"}},
		{Name: "V"},
		{Name: "W", Bounds: []string{"TK;"}},
	}
	for sig, want := range map[string]string{
		"TK;":                   "Ljava/lang/Comparable;",
		"TV;":                   "Ljava/lang/Object;",
		"TW;":                   "Ljava/lang/Comparable;",
		"[TV;":                  "[Ljava/lang/Object;",
		"Ljava/util/List<TV;>;": "Ljava/util/List;",
		"Ljava/util/Map<TK;Ljava/util/List<TV;>;>;": "Ljava/util/Map;",
		"I":                  "I",
		"Ljava/lang/String;": "Ljava/lang/String;",
		"TX;":                "Ljava/lang/Object;", // a variable outside the scope (a capture): Object
	} {
		if got := erasedSig(sig, scope); got != want {
			t.Errorf("erasedSig(%s) = %s, want %s", sig, got, want)
		}
	}
}

func TestReplayIsolationBlamesTheReplayAnErrorNames(t *testing.T) {
	// oracle.json "library" isolateReplays: an error whose line, or whose instantiation trace, falls in a replay drops
	// that replay; an error that names no replay leaves the runner unbuilt
	a := &oracleBody{info: &oracleInfo{element: "p.C#a()"}, replay: "@(\"port:oracle p.C#a()\")\nunittest\n{\n}"}
	b := &oracleBody{info: &oracleInfo{element: "p.C#b()"}, replay: "@(\"port:oracle p.C#b()\")\nunittest\n{\n}"}
	text, spans := moduleCopy("module p.c;\n\nclass C {}", []string{"import x : Y;"}, []*oracleBody{a, b})
	lines := strings.Split(text, "\n")
	if len(spans) != 2 || !strings.Contains(lines[spans[0].start-1], "p.C#a()") ||
		!strings.Contains(lines[spans[1].start-1], "p.C#b()") || lines[spans[1].end-1] != "}" {
		t.Fatalf("spans: %+v\n%s", spans, text)
	}
	stderr := "/s/module.d(" + strconv.Itoa(spans[1].start+2) + "): Error: `insert` matches multiple overloads\n" +
		"/s/module.d(3,5): Error: template instance `f!int` error instantiating\n" +
		"/s/module.d(" + strconv.Itoa(spans[0].start+1) + "):        instantiated from here: `f!int`\n" +
		"/s/module.d(" + strconv.Itoa(spans[0].start+1) + "): Deprecation: something\n"
	errs := runnerErrors(stderr, "/s/module.d")
	if len(errs) != 2 {
		t.Fatalf("errors: %+v", errs)
	}
	bad, ok := culprits(errs, spans)
	if !ok || len(bad) != 2 || !strings.Contains(bad[b], "multiple overloads") || !strings.Contains(bad[a], "f!int") {
		t.Fatalf("culprits: %v %+v", ok, bad)
	}
	errs = runnerErrors("/s/module.d(2): Error: in the module itself\n", "/s/module.d")
	if _, ok := culprits(errs, spans); ok {
		t.Fatal("an error in the module's own text names no replay: the runner is unbuilt")
	}
	if _, ok := culprits(runnerErrors("/usr/bin/ld: undefined\n", "/s/module.d"), spans); ok {
		t.Fatal("a link error names no replay")
	}
}

// oracleTestLibrary is a library of hand-made type nodes, as the oracle's index reads them.
func oracleTestLibrary(nodes ...*ir.Node) *library {
	l := &library{types: map[string]*libType{}, opts: LibraryOptions{Prefix: "flint.jdk"}}
	l.calls = &libCalls{l: l, nodes: map[string]*ir.Node{}}
	for _, n := range nodes {
		id := strings.TrimPrefix(n.Sym, "T:")
		name := id[strings.LastIndex(id, ".")+1:]
		l.types[id] = &libType{id: id, binary: id, node: n, d: "flint.jdk.p." + strings.ToLower(name) + "." + name,
			module: "flint.jdk.p." + strings.ToLower(name), dname: name}
		l.calls.nodes[id] = n
	}
	return l
}

func TestConcreteReceiverReachesTheInheritedBody(t *testing.T) {
	// oracle.json "library" concreteReceivers: the closest compiled class G2 marks instantiated, made by a sampled
	// constructor, that no class between it and the declaring type overrides by name; an interface's default method
	// is reached by an implementation no other supertype of which declares the name
	ctor := &ir.Node{K: "Method", Role: "ctor", Element: "ctor", Mods: []string{"public"}, Body: &ir.Node{K: "Block"}}
	method := func(name string) *ir.Node {
		return &ir.Node{K: "Method", Role: "method", Name: name, Sym: "M:x." + name + "()V", Body: &ir.Node{K: "Block"}}
	}
	abs := &ir.Node{K: "Type", Sym: "T:p.A", DKind: "class", DMods: []string{"abstract"}, Members: []*ir.Node{method("m"), method("n")}}
	over := &ir.Node{K: "Type", Sym: "T:p.B", DKind: "class", Mods: []string{"public"}, Super: "Lp/A;", Members: []*ir.Node{ctor, method("m")}}
	plain := &ir.Node{K: "Type", Sym: "T:p.C", DKind: "class", Mods: []string{"public"}, Super: "Lp/A;", Members: []*ir.Node{ctor}}
	unmade := &ir.Node{K: "Type", Sym: "T:p.D", DKind: "class", Mods: []string{"public"}, Super: "Lp/A;"} // no compiled constructor
	iface := &ir.Node{K: "Type", Sym: "T:p.I", DKind: "interface", Members: []*ir.Node{method("d")}}
	impl := &ir.Node{K: "Type", Sym: "T:p.E", DKind: "class", Mods: []string{"public"}, Interfaces: []string{"Lp/I;"}, Members: []*ir.Node{ctor}}
	l := oracleTestLibrary(abs, over, plain, unmade, iface, impl)
	clean := map[string]bool{}
	for _, lt := range l.types {
		clean[lt.module] = true
	}
	ix := &oracleIndex{l: l, rules: tables.OracleLibrary{ConcreteReceivers: true}, clean: clean,
		subtypes:     map[string][]string{"p.A": {"p.B", "p.C", "p.D"}, "p.I": {"p.E"}},
		instantiated: map[string]bool{"p.B": true, "p.C": true, "p.D": true, "p.E": true},
		concrete:     map[string][]*concreteReceiver{}}
	c, cast, why := ix.concreteFor(l.types["p.A"], abs.Members[0])
	if c == nil || c.lt.id != "p.C" || cast != "A" || c.spelled != "C" {
		t.Fatalf("A#m runs on C, which inherits it (B overrides it): %+v %q %q", c, cast, why)
	}
	c, _, _ = ix.concreteFor(l.types["p.A"], abs.Members[1])
	if c == nil || c.lt.id != "p.B" {
		t.Fatalf("A#n runs on the first instantiated class (B before C), neither overrides it: %+v", c)
	}
	c, cast, _ = ix.concreteFor(l.types["p.I"], iface.Members[0])
	if c == nil || c.lt.id != "p.E" || cast != "I" {
		t.Fatalf("I#d runs on E: %+v %q", c, cast)
	}
	ix.instantiated = map[string]bool{"p.B": true}
	ix.concrete = map[string][]*concreteReceiver{}
	if c, _, why := ix.concreteFor(l.types["p.A"], abs.Members[0]); c != nil || !strings.Contains(why, "overrides") {
		t.Fatalf("only B, which overrides m, is instantiated: no receiver: %+v %q", c, why)
	}
	ix.instantiated = nil
	if c, _, why := ix.concreteFor(l.types["p.A"], abs.Members[1]); c != nil || !strings.Contains(why, "G2") {
		t.Fatalf("without G2's facts there is no concrete receiver: %+v %q", c, why)
	}
}

func TestNoRunFollowsTheCompiledCalls(t *testing.T) {
	// oracle.json "library" noRun: a member of a listed type never runs, nor a body that calls one, directly or
	// through the compiled bodies it calls; a listed read (System.lineSeparator) runs
	call := func(sym string) *ir.Node { return &ir.Node{K: "Call", Sym: sym} }
	block := func(calls ...*ir.Node) *ir.Node {
		var stmts []*ir.Node
		for _, c := range calls {
			stmts = append(stmts, &ir.Node{K: "Expr", X: c})
		}
		return &ir.Node{K: "Block", Stmts: stmts}
	}
	helper := &ir.Node{K: "Method", Sym: "M:p.H.spawn()V", Element: "p.H#spawn()",
		Body: block(call("M:java.lang.Thread.start()V"))}
	reader := &ir.Node{K: "Method", Sym: "M:p.H.nl()Ljava/lang/String;", Element: "p.H#nl()",
		Body: block(call("M:java.lang.System.lineSeparator()Ljava/lang/String;"))}
	caller := &ir.Node{K: "Method", Sym: "M:p.C.go()V", Element: "p.C#go()", Body: block(call(helper.Sym))}
	safe := &ir.Node{K: "Method", Sym: "M:p.C.ok()V", Element: "p.C#ok()", Body: block(call(reader.Sym))}
	rules := tables.OracleLibrary{NoRun: tables.OracleNoRun{Transitive: true, Types: []*tables.OracleNoRunType{
		{Java: "java.lang.Thread"}, {Java: "java.lang.System", Allow: []string{"lineSeparator"}}}}}
	ix := &oracleIndex{rules: rules, noRun: map[string]string{}, methods: map[string]*ir.Node{
		helper.Sym: helper, reader.Sym: reader, caller.Sym: caller, safe.Sym: safe}}
	if why := ix.noRunWhy("p.C", caller); !strings.Contains(why, "calls java.lang.Thread.start through p.H#spawn()") {
		t.Fatalf("through a helper: %q", why)
	}
	if why := ix.noRunWhy("p.C", safe); why != "" {
		t.Fatalf("a listed read runs: %q", why)
	}
	if why := ix.noRunWhy("java.lang.Thread", &ir.Node{K: "Method", Name: "getName"}); !strings.Contains(why,
		"(java.lang.Thread)") {
		t.Fatalf("a member of a listed type: %q", why)
	}
	if why := ix.noRunWhy("java.lang.System", &ir.Node{K: "Method", Name: "lineSeparator"}); why != "" {
		t.Fatalf("a listed read of a listed type: %q", why)
	}
	ix.rules.NoRun.Transitive = false
	ix.noRun = map[string]string{}
	if why := ix.noRunWhy("p.C", caller); why != "" {
		t.Fatalf("not transitive: only direct calls: %q", why)
	}
}

func TestBoxResultsCompareByTheirValue(t *testing.T) {
	// oracle.json "library" boxes: Temurin records a box by its value; D compares the compiled box's accessor, and a
	// null box by identity
	u := unboxing(body.JType{Kind: body.Ref, Name: "java.lang.Integer"})
	if u == nil || u.Accessor != "intValue" || u.Type.Name != "int" {
		t.Fatalf("Integer: %+v", u)
	}
	if unboxing(body.JType{Kind: body.Ref, Name: "java.lang.Number"}) != nil {
		t.Fatal("Number is no box")
	}
	v := func(s body.Value) *body.Value { return &s }
	text, err := body.DReplay("p.C#valueOf(int)", body.ReplayTarget{Call: "C.valueOf", Unbox: u},
		[]body.JType{{Kind: body.Prim, Name: "int"}}, body.JType{Kind: body.Ref, Name: "java.lang.Integer"},
		[]body.Case{{Args: []body.Value{"5"}, Result: v("5")}, {Args: []body.Value{"0"}, Result: v("null")}},
		func(string) (string, error) { return "E", nil })
	if err != nil || !strings.Contains(text, "assert((C.valueOf(5)).intValue() == 5);") ||
		!strings.Contains(text, "assert(C.valueOf(0) is null);") {
		t.Fatalf("replay: %v\n%s", err, text)
	}
}

func TestConcreteReceiverReplayCastsToTheDeclaringType(t *testing.T) {
	// the receiver is the concrete class's object typed as the declaring type, and Temurin's driver constructs the
	// concrete class and looks the body up on the declaring type
	v := func(s body.Value) *body.Value { return &s }
	text, err := body.DReplay("p.A#m()", body.ReplayTarget{New: "A", Via: "C", Call: "m", CtorParams: []body.JType{}},
		nil, body.JType{Kind: body.Prim, Name: "int"}, []body.Case{{Ctor: []body.Value{}, Result: v("3")}},
		func(string) (string, error) { return "E", nil })
	if err != nil || !strings.Contains(text, "assert((cast(A) new C()).m() == 3);") {
		t.Fatalf("replay: %v\n%s", err, text)
	}
	driver := body.JavaDriver([]body.OracleBody{{Element: "p.A#m()", Type: "p.A", Name: "m",
		Returns: body.JType{Kind: body.Prim, Name: "int"}, Ctor: []body.JType{}, Concrete: "p.C",
		Inputs: [][]body.Value{{}}}, {Element: "p.C#d()@p.C", Type: "p.C", Name: "d", Static: false,
		Returns: body.TVoid, Inherited: true, Inputs: [][]body.Value{{}}}})
	if !strings.Contains(driver, `Constructor<?> k = load("p.C").getDeclaredConstructor();`) ||
		!strings.Contains(driver, `Method m = find(c, false, "m");`) ||
		!strings.Contains(driver, `Method m = find(c, true, "d");`) {
		t.Fatalf("driver:\n%s", driver)
	}
}

func TestVolatileFieldsCompareThroughTheirWord(t *testing.T) {
	// oracle.json "library" effects: a volatile boolean or integral field (B46's shared ProcessWord) is compared
	// through its word's value; a mutation that leaves it false where Temurin's is true fails the replay
	v := func(s body.Value) *body.Value { return &s }
	probe := body.FieldProbe{Owner: "p.P", Name: "readOnly", DName: "readOnly", Type: body.TBoolean, Kind: "word"}
	text, err := body.DReplay("p.P#setReadOnly()", body.ReplayTarget{New: "P", Call: "setReadOnly",
		CtorParams: []body.JType{}, Fields: []body.FieldProbe{probe}}, nil, body.TVoid,
		[]body.Case{{Ctor: []body.Value{}, Result: v("void"), Fields: []body.Value{"true"}}},
		func(string) (string, error) { return "E", nil })
	if err != nil || !strings.Contains(text, `assert(oracleField!(0, "readOnly")(receiver).get() == 1L,`) {
		t.Fatalf("replay: %v\n%s", err, text)
	}
}
