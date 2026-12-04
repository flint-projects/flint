// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"os"
	"os/exec"
	"path/filepath"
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

// TestPrivateForwardersReachAHiddenOverload: D's lookup from outside a class skips an overload set whose first
// member is private (Socket.isBound(int)); the forwarder the module copy inserts before the body's declaration
// resolves the set inside the class, so the replay calls the private body (oracle.json "library" privateForwarders).
func TestPrivateForwardersReachAHiddenOverload(t *testing.T) {
	text := `module sock;

@safe:

class Socket
{
    @(1)
    private static bool isBound(int s) pure nothrow
        @nogc
    {
        // port:translated java.net.Socket#isBound(int): B1
        return (s & 1) != 0;
    }

    bool isBound()
    {
        // port:translated java.net.Socket#isBound(): B1
        return true;
    }

    private static int bits(int s)
    {
        import std.math : abs;
        // port:translated java.net.Socket#bits(int): B1
        return abs(s);
    }

    private static int bits()
    {
        // compiler:stub java.net.Socket#bits()
        return 0;
    }
}
`
	ob := &oracleBody{info: &oracleInfo{element: "java.net.Socket#isBound(int)"}, forward: forwarderPrefix + "isBound",
		target: body.ReplayTarget{Call: "Socket.oracleForward_isBound"}}
	second := &oracleBody{info: &oracleInfo{element: "java.net.Socket#isBound()"}, forward: forwarderPrefix + "isBound",
		target: body.ReplayTarget{Call: "Socket.oracleForward_isBound"}}
	bits := &oracleBody{info: &oracleInfo{element: "java.net.Socket#bits(int)"}, forward: forwarderPrefix + "bits",
		target: body.ReplayTarget{Call: "Socket.oracleForward_bits"}}
	got, unplaced := forwarded(text, []*oracleBody{ob, second, bits})
	if len(unplaced) > 0 || strings.Count(got, "oracleForward_isBound(A...)") != 1 ||
		!strings.Contains(got, "    static auto oracleForward_bits(A...)(auto ref A args) { return bits(args); } "+
			"// port:oracle forwarder\n    private static int bits(int s)") {
		t.Fatalf("one forwarder per name, placed past a body's scoped imports:\n%s", got)
	}
	want := "    static auto oracleForward_isBound(A...)(auto ref A args) { return isBound(args); } " +
		"// port:oracle forwarder\n    @(1)\n    private static bool isBound(int s) pure nothrow"
	if !strings.Contains(got, want) {
		t.Fatalf("forwarder not before the declaration and its UDA:\n%s", got)
	}
	dmd, err := exec.LookPath("dmd")
	if err != nil {
		t.Skip("dmd is not on PATH")
	}
	dir := t.TempDir()
	source := got + "\nunittest\n{\n    assert(Socket.oracleForward_isBound(1) && !Socket.oracleForward_isBound(2));\n" +
		"    assert(Socket.oracleForward_bits(-3) == 3 && Socket.oracleForward_bits() == 0);\n}\n"
	os.WriteFile(filepath.Join(dir, "sock.d"), []byte(source), 0o644)
	os.WriteFile(filepath.Join(dir, "main.d"), []byte("void main() {}\n"), 0o644)
	out, err := exec.Command(dmd, "-unittest", "-preview=dip1000", "-of="+filepath.Join(dir, "t"),
		filepath.Join(dir, "sock.d"), filepath.Join(dir, "main.d")).CombinedOutput()
	if err != nil {
		t.Fatalf("%s\n%s", out, source)
	}
	if out, err := exec.Command(filepath.Join(dir, "t")).CombinedOutput(); err != nil {
		t.Fatalf("%s", out)
	}
}

// TestStaticWritesFollowTheClassesOwnCalls: oracle.json "library" staticEffects reads back the static fields a
// static body writes, directly or through a method of its class it calls, and leaves a final or unwritten one out.
func TestStaticWritesFollowTheClassesOwnCalls(t *testing.T) {
	count := &ir.Node{K: "Field", Name: "count", Sym: "F:p.S.count:I", Type: "I", DType: "int", Mods: []string{"static"}}
	total := &ir.Node{K: "Field", Name: "total", Sym: "F:p.S.total:J", Type: "J", DType: "long", Mods: []string{"static"}}
	fixed := &ir.Node{K: "Field", Name: "FIXED", Sym: "F:p.S.FIXED:I", Type: "I", DType: "int",
		Mods: []string{"static", "final"}}
	other := &ir.Node{K: "Field", Name: "other", Sym: "F:p.S.other:I", Type: "I", DType: "int", Mods: []string{"static"}}
	helper := &ir.Node{K: "Method", Name: "add", Sym: "M:p.S.add()V", Mods: []string{"static"},
		Body: &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "Expr", X: &ir.Node{K: "CompoundAssign", Op: "+=",
			Lhs: &ir.Node{K: "GetStatic", Sym: total.Sym}, Rhs: &ir.Node{K: "Lit", C: "1"}}}}}}
	bump := &ir.Node{K: "Method", Name: "bump", Sym: "M:p.S.bump()V", Mods: []string{"static"},
		Body: &ir.Node{K: "Block", Stmts: []*ir.Node{
			{K: "Expr", X: &ir.Node{K: "Unary", Op: "x++", X: &ir.Node{K: "GetStatic", Sym: count.Sym}}},
			{K: "Expr", X: &ir.Node{K: "Call", Sym: helper.Sym}},
			{K: "Expr", X: &ir.Node{K: "Call", Sym: "M:p.S.read()I"}}}}}
	s := &ir.Node{K: "Type", Sym: "T:p.S", DKind: "class", Members: []*ir.Node{count, total, fixed, other, helper, bump}}
	l := oracleTestLibrary(s)
	probes := l.staticWrites(s, l.types["p.S"], bump)
	var got []string
	for _, p := range probes {
		got = append(got, p.Name+":"+p.Kind+":"+p.DClass)
	}
	if strings.Join(got, " ") != "count:value:S total:value:S" {
		t.Fatalf("the statics bump writes, its own and add's: %v", got)
	}
}

// TestValidInputsPassTheBodysGuards: oracle.json "library" validInputs builds argument lists that pass a body's own
// guards (an if that throws, a range check), with distinct small counts and indexes inside a non-empty array.
func TestValidInputsPassTheBodysGuards(t *testing.T) {
	local := func(l string) *ir.Node { return &ir.Node{K: "Local", Local: l} }
	lit := func(c string) *ir.Node { return &ir.Node{K: "Lit", C: c} }
	bin := func(op string, l, r *ir.Node) *ir.Node { return &ir.Node{K: "Binary", Op: op, L: l, R: r} }
	b := &ir.Node{K: "Param", Local: "L0", Name: "b"}
	off := &ir.Node{K: "Param", Local: "L1", Name: "off"}
	n := &ir.Node{K: "Param", Local: "L2", Name: "len"}
	// if (off < 0 || len < 0 || len > b.length - off) throw new IndexOutOfBoundsException();
	guard := bin("||", bin("||", bin("<", local("L1"), lit("0")), bin("<", local("L2"), lit("0"))),
		bin(">", local("L2"), bin("-", &ir.Node{K: "ArrayLen", X: local("L0")}, local("L1"))))
	m := &ir.Node{K: "Method", Params: []*ir.Node{b, off, n}, Body: &ir.Node{K: "Block", Stmts: []*ir.Node{
		{K: "If", Cond: guard, Then: &ir.Node{K: "Throw", X: &ir.Node{K: "New"}}},
		{K: "ExprStmt", X: &ir.Node{K: "Call", Sym: "M:java.util.Objects.checkIndex(II)I",
			Args: []*ir.Node{local("L1"), lit("7")}}}}}}
	ints := body.JType{Kind: body.Array, Elem: &body.TInt}
	got := validInputs(m, m.Params, []body.JType{ints, body.TInt, body.TInt}, 2, nil)
	if len(got) != 2 {
		t.Fatalf("two valid argument lists: %v", got)
	}
	for _, in := range got {
		elems, _ := body.ParseArray(in[0])
		o, _ := strconv.Atoi(in[1])
		l, _ := strconv.Atoi(in[2])
		if len(elems) != validArrayLength || o < 0 || l < 0 || o+l > len(elems) || o >= 7 || o == l || o == 0 {
			t.Fatalf("an offset and length inside the array, distinct and non-zero: %v", in)
		}
	}
	// no guards: the names keep an offset/length pair inside the array
	plain := &ir.Node{K: "Method", Params: []*ir.Node{b, off, n}, Body: &ir.Node{K: "Block"}}
	for _, in := range validInputs(plain, plain.Params, []body.JType{ints, body.TInt, body.TInt}, 3, nil) {
		elems, _ := body.ParseArray(in[0])
		o, _ := strconv.Atoi(in[1])
		l, _ := strconv.Atoi(in[2])
		if o+l > len(elems) {
			t.Fatalf("off+len inside the array by the parameters' names: %v", in)
		}
	}
}

// TestSoleThrowIsTheWholeBehaviour: oracle.json "library" soleThrows counts a body as full evidence only when its sole
// action is throwing an exception it makes from literals (a constructor's argument-less super() may come first).
func TestSoleThrowIsTheWholeBehaviour(t *testing.T) {
	throw := func(args ...*ir.Node) *ir.Node {
		return &ir.Node{K: "Throw", X: &ir.Node{K: "New", Sym: "M:java.lang.UnsupportedOperationException.<init>()V",
			Args: args}}
	}
	method := func(stmts ...*ir.Node) *ir.Node {
		return &ir.Node{K: "Method", Body: &ir.Node{K: "Block", Stmts: stmts}}
	}
	super := &ir.Node{K: "CtorCall", Kind: "super", Sym: "M:java.lang.Object.<init>()V"}
	for _, tc := range []struct {
		m    *ir.Node
		want bool
	}{
		{method(throw()), true},
		{method(throw(&ir.Node{K: "Lit", C: "s:6e 6f"})), true},
		{method(super, throw(&ir.Node{K: "Lit", C: "s:6e 6f"})), true},
		{method(throw(&ir.Node{K: "Local", Local: "L0"})), false}, // the message depends on an argument
		{method(&ir.Node{K: "ExprStmt", X: &ir.Node{K: "Call"}}, throw()), false},
	} {
		if got := soleThrow(tc.m); got != tc.want {
			t.Errorf("%+v: got %v", tc.m.Body.Stmts, got)
		}
	}
}
