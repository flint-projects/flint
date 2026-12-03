// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"bytes"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/py"
)

// TestTemurinCallsThatBlockTimeOut runs the oracle's driver on the pinned Temurin: a park with no permit times out
// and gets no oracle, while the bodies around it keep their cases.
func TestTemurinCallsThatBlockTimeOut(t *testing.T) {
	cache := os.Getenv("FLINT_API_CACHE")
	if cache == "" {
		home, _ := os.UserHomeDir()
		cache = filepath.Join(home, ".flint", "cache", "api")
	}
	if _, err := os.Stat(filepath.Join(cache, OracleJava, "bin", "java")); err != nil {
		t.Skip("no pinned Temurin under " + cache)
	}
	p := &Porter{U: &Universe{Cache: cache, Types: map[string]*TypeEntry{}}}
	abs := &oracleInfo{element: "java.lang.Math#abs(int)", typeID: "java.lang.Math", name: "abs", static: true,
		params: []body.JType{body.TInt}, returns: body.TInt}
	park := &oracleInfo{element: "java.util.concurrent.locks.LockSupport#park()",
		typeID: "java.util.concurrent.locks.LockSupport", name: "park", static: true, returns: body.TVoid}
	neg := &oracleInfo{element: "java.lang.Math#negateExact(int)", typeID: "java.lang.Math", name: "negateExact",
		static: true, params: []body.JType{body.TInt}, returns: body.TInt}
	var log []string
	out, why := p.runJava([]*oracleInfo{abs, park, neg}, t.TempDir(), func(m string) { log = append(log, m) })
	if len(out[abs.element]) == 0 || len(out[neg.element]) == 0 {
		t.Error("the bodies around a blocking one keep their cases", why, log)
	}
	if _, ok := out[park.element]; ok || !strings.Contains(why[park.element], "does not return") {
		t.Error(why, log)
	}
}

func TestABodyWithoutAnOracleLandsAndIsReported(t *testing.T) {
	b := NewBodyTranslator("helper")
	if b.fail("p.C#f(byte[])", "no oracle: a parameter of type byte[]") {
		t.Error("a body the oracle can't sample does not derive again")
	}
	if _, refused := b.refusal("p.C#f(byte[])"); refused || b.NoOracle["p.C#f(byte[])"] != "a parameter of type byte[]" {
		t.Error(b.NoOracle)
	}
	if !b.fail("p.C#g(int)", "oracle: dmd: core.exception.AssertError") {
		t.Error("a body that disagrees with Temurin is refused")
	}
	if _, refused := b.refusal("p.C#g(int)"); !refused {
		t.Error("refused")
	}
	report := b.Report(Files{})
	if v, _ := report.Get("noOracle"); !strings.Contains(py.Dumps(v, -1, false, true), "a parameter of type byte[]") {
		t.Error(v)
	}
}

// TestNestedParameterTypesLoadByBinaryName runs a body whose parameter is a nested class on the pinned Temurin: the
// driver loads java.util.Locale.Category as java.util.Locale$Category instead of failing with ClassNotFoundException
// (the Provider.Service parameter of Signature.isSpi).
func TestNestedParameterTypesLoadByBinaryName(t *testing.T) {
	cache := os.Getenv("FLINT_API_CACHE")
	if cache == "" {
		home, _ := os.UserHomeDir()
		cache = filepath.Join(home, ".flint", "cache", "api")
	}
	if _, err := os.Stat(filepath.Join(cache, OracleJava, "bin", "java")); err != nil {
		t.Skip("no pinned Temurin under " + cache)
	}
	p := &Porter{U: &Universe{Cache: cache, Types: map[string]*TypeEntry{}}}
	category := body.JType{Kind: body.Ref, Name: "java.util.Locale.Category"}
	getDefault := &oracleInfo{element: "java.util.Locale#getDefault(Locale.Category)", typeID: "java.util.Locale",
		name: "getDefault", static: true, params: []body.JType{category},
		returns: body.JType{Kind: body.Ref, Name: "java.util.Locale"}}
	out, why := p.runJava([]*oracleInfo{getDefault}, t.TempDir(), func(string) {})
	if cases := out[getDefault.element]; len(cases) != 1 || cases[0].Throws != "java.lang.NullPointerException" {
		t.Fatal("Locale.getDefault(null) does not throw NullPointerException on Temurin:", cases, why)
	}
	entry := body.JType{Kind: body.Ref, Name: "java.util.Map.Entry"}
	if !strings.Contains(body.JavaDriver([]body.OracleBody{{Element: "e", Type: "p.C", Name: "f",
		Params: []body.JType{entry}, Returns: body.TVoid}}), `load("java.util.Map.Entry")`) {
		t.Error("a reference parameter's class is not loaded through load()")
	}
}

// TestJVMLimitsAndUnbuiltSamplesLeaveCasesOut: a case Temurin ends in OutOfMemoryError (new int[Integer.MAX_VALUE],
// AtomicIntegerArray's runner) and a case whose sampled object could not be built are left out; the body keeps the
// rest of its cases.
func TestJVMLimitsAndUnbuiltSamplesLeaveCasesOut(t *testing.T) {
	calls := []body.OracleBody{{Element: "p.C#<init>(int)", Name: "<init>", Ctor: []body.JType{body.TInt},
		Observers: []string{"length"}, Inputs: [][]body.Value{{"1"}, {"2147483647"}, {"7"}}}}
	stdout := bytes.NewBufferString("0\t0\tR\tobs:1\n0\t1\tE\tjava.lang.OutOfMemoryError\n0\t2\tS\tunbuilt\n")
	out, why := map[string][]body.Case{}, map[string]string{}
	done := parseJava(calls, stdout, out, why, func(string) {})
	if cases := out["p.C#<init>(int)"]; !done["p.C#<init>(int)"] || len(cases) != 1 || cases[0].Args[0] != "1" {
		t.Fatal(out, why)
	}
}

// TestValueTypeParametersSampleConstantsAndPlanCalls: a parameter whose D type is a struct (the port plan's kind) is
// sampled with the constants its D port maps under their own names and with the plan's literal factory calls, never
// with null; one with neither has no oracle, with the reason.
func TestValueTypeParametersSampleConstantsAndPlanCalls(t *testing.T) {
	static := []string{"static", "final"}
	locale := manifestType("java.util.Locale", "class", "java.util", nil,
		Member{Kind: "field", Name: "US", Visibility: sp("public"), Modifiers: static, Type: sp("Locale")},
		Member{Kind: "field", Name: "UK", Visibility: sp("public"), Modifiers: static, Type: sp("Locale")},
		Member{Kind: "field", Name: "HIDDEN", Visibility: sp("private"), Modifiers: static, Type: sp("Locale")},
		Member{Kind: "field", Name: "COUNT", Visibility: sp("public"), Modifiers: static, Type: sp("int")})
	currency := manifestType("java.util.Currency", "class", "java.util", nil,
		Member{Kind: "method", Name: "getInstance", Signature: sp("getInstance(String)"), Modifiers: []string{"static"}})
	clock := manifestType("java.time.Clock", "class", "java.time", nil)
	rows := map[string]*Row{"java.util.Locale": row("flint.java.util.locale.Locale"),
		"java.util.Locale#US":                    row("flint.java.util.locale.Locale.US"),
		"java.util.Locale#UK":                    row("flint.java.util.locale.Locale.UNITED_KINGDOM"), // renamed: left out
		"java.util.Locale#HIDDEN":                row("flint.java.util.locale.Locale.HIDDEN"),
		"java.util.Currency":                     row("flint.java.util.currency.Currency"),
		"java.util.Currency#getInstance(String)": row("flint.java.util.currency.Currency.getInstance"),
		"java.time.Clock":                        row("flint.java.time.clock.Clock")}
	plans := map[string]*Plan{"java.util.Locale": kindPlan("struct"), "java.time.Clock": kindPlan("struct"),
		"java.util.Currency": {Kind: sp("struct"), OracleSamples: []string{`getInstance("USD")`, `getInstance(code)`,
			`getAvailableCurrencies()`}}}
	u := newFakeUniverse(map[string]*TypeEntry{"java.util.Locale": {T: locale}, "java.util.Currency": {T: currency},
		"java.time.Clock": {T: clock}}, rows, plans)
	p := &Porter{U: u}
	lt := body.JType{Kind: body.Ref, Name: "java.util.Locale"}
	ct := body.JType{Kind: body.Ref, Name: "java.util.Currency"}
	info := &oracleInfo{element: "p.C#f(Locale,Currency)", params: []body.JType{lt, ct},
		names: map[string]string{lt.Name: "Locale", ct.Name: "Currency"}}
	if why := p.objectSamples(info, info.params); why != "" {
		t.Fatal(why)
	}
	if got := strings.Join(info.literals[lt.Name], " "); got != "static:java.util.Locale#US" {
		t.Error("Locale samples:", got)
	}
	if got := strings.Join(info.literals[ct.Name], " "); got != `call:java.util.Currency#getInstance("USD")` {
		t.Error("Currency samples:", got)
	}
	if !info.values[lt.Name] || !info.values[ct.Name] {
		t.Error("value types are not marked", info.values)
	}
	for _, c := range body.InputsOf(info.element, info.params, info.values, info.literals) {
		if c[0] == "null" || c[1] == "null" {
			t.Fatal("a value type is sampled with null", c)
		}
	}
	none := &oracleInfo{element: "p.C#g(Clock)", params: []body.JType{{Kind: body.Ref, Name: "java.time.Clock"}},
		names: map[string]string{"java.time.Clock": "Clock"}}
	if why := p.objectSamples(none, none.params); !strings.Contains(why, "java.time.Clock") {
		t.Error("a value type without samples:", why)
	}
	g := &body.Golden{Cases: []body.Case{{Args: []body.Value{"null", `call:java.util.Currency#getInstance("USD")`}}}}
	if !nullValue(g, info) {
		t.Error("a golden that passes null for a value type is not recorded again")
	}
}

// TestValueSamplesRunOnTemurin records a body over Locale on the pinned Temurin (Locale.setDefault(Locale), which
// throws NullPointerException for null): the constants are read by reflection and every case returns.
func TestValueSamplesRunOnTemurin(t *testing.T) {
	cache := os.Getenv("FLINT_API_CACHE")
	if cache == "" {
		home, _ := os.UserHomeDir()
		cache = filepath.Join(home, ".flint", "cache", "api")
	}
	if _, err := os.Stat(filepath.Join(cache, OracleJava, "bin", "java")); err != nil {
		t.Skip("no pinned Temurin under " + cache)
	}
	p := &Porter{U: &Universe{Cache: cache, Types: map[string]*TypeEntry{}}}
	lt := body.JType{Kind: body.Ref, Name: "java.util.Locale"}
	lang := &oracleInfo{element: "java.util.Locale#setDefault(Locale)", typeID: "java.util.Locale",
		name: "setDefault", static: true, params: []body.JType{lt}, returns: body.TVoid,
		values: map[string]bool{lt.Name: true}, literals: map[string][]body.Value{lt.Name: {
			body.StaticValue(lt.Name, "US"), body.StaticValue(lt.Name, "FRENCH")}}}
	out, why := p.runJava([]*oracleInfo{lang}, t.TempDir(), func(string) {})
	cases := out[lang.element]
	if len(cases) != 2 {
		t.Fatal(cases, why)
	}
	for _, c := range cases {
		if c.Throws != "" || c.Result == nil || *c.Result != "void" {
			t.Error("a constant sample did not run:", c)
		}
	}
}

// TestDriverCompilesStringsWithQuotesAndLineBreaks records Integer.parseInt over samples holding a quote, a
// backslash and line breaks on the pinned Temurin: the driver compiles and each case throws NumberFormatException.
func TestDriverCompilesStringsWithQuotesAndLineBreaks(t *testing.T) {
	cache := os.Getenv("FLINT_API_CACHE")
	if cache == "" {
		home, _ := os.UserHomeDir()
		cache = filepath.Join(home, ".flint", "cache", "api")
	}
	if _, err := os.Stat(filepath.Join(cache, OracleJava, "bin", "java")); err != nil {
		t.Skip("no pinned Temurin under " + cache)
	}
	p := &Porter{U: &Universe{Cache: cache, Types: map[string]*TypeEntry{}}}
	parse := &oracleInfo{element: "java.lang.Integer#parseInt(String)", typeID: "java.lang.Integer",
		name: "parseInt", static: true, params: []body.JType{body.TString}, returns: body.TInt}
	parse.extra = [][]body.Value{{body.StringValue([]uint16{'1', '"'})}, {body.StringValue([]uint16{'\\', '\n', '\r'})}}
	out, why := p.runJava([]*oracleInfo{parse}, t.TempDir(), func(string) {})
	cases := out[parse.element]
	if len(cases) < 2 || cases[len(cases)-1].Throws != "java.lang.NumberFormatException" {
		t.Fatal(cases, why)
	}
}

// TestCurrencyIsAValueTypeByItsPlan: the committed port plan makes java.util.Currency a struct (R11: Java keeps one
// instance per code, so equality by code is its identity; a currency that can be absent is R5's Nullable), so the
// translator never tests it against null and the oracle samples a Currency parameter with the plan's
// getInstance calls, never null. The porter doesn't emit structs: the hand port in flint:java-locale stays.
func TestCurrencyIsAValueTypeByItsPlan(t *testing.T) {
	var plan struct {
		Types map[string]*Plan `json:"types"`
	}
	loadJSON(filepath.Join(repoRoot(t), "api", "port-plan", "openjdk-21.0.13.json"), &plan)
	currency := plan.Types["java.util.Currency"]
	if currency == nil || currency.kind() != "struct" || len(currency.OracleSamples) == 0 {
		t.Fatalf("%+v", currency)
	}
	types := map[string]*TypeEntry{"java.util.Currency": {"jdk", "1", manifestType("java.util.Currency", "class",
		"java.util", nil, Member{Kind: "method", Name: "getInstance", Signature: sp("getInstance(String)"),
			Modifiers: []string{"static"}})}}
	rows := map[string]*Row{"java.util.Currency": row("flint.java.util.currency.Currency"),
		"java.util.Currency#getInstance(String)": {Status: "adapted", D: sp("flint.java.util.currency.Currency.getInstance")}}
	u := newFakeUniverse(types, rows, plan.Types)
	if !(&typeEnv{u: u}).ValueType("java.util.Currency") {
		t.Error("Currency is not a value type")
	}
	samples := (&Porter{U: u}).valueSamples("java.util.Currency")
	if len(samples) != len(currency.OracleSamples) || samples[0] != `call:java.util.Currency#getInstance("USD")` {
		t.Error(samples)
	}
	if _, err := Derive(&Item{Type: "java.util.Currency", Class: &TypeDecl{Kind: "class", Name: "Currency"},
		Scope: &Scope{U: u, Used: newUsed()}}, u, Facts{}, nil, true); err == nil ||
		!strings.Contains(err.Error(), "plan kind struct") {
		t.Error("the porter emits no struct yet:", err)
	}
}

// TestValueSamplesReadMemberRowsFromTheMapping: the universe keeps type rows only, so a constant's row comes from
// its repository's mapping (java.util.Locale#US in api/framework/mapping.json), as in a real run.
func TestValueSamplesReadMemberRowsFromTheMapping(t *testing.T) {
	static := []string{"static", "final"}
	locale := manifestType("java.util.Locale", "class", "java.util", nil,
		Member{Kind: "field", Name: "US", Visibility: sp("public"), Modifiers: static, Type: sp("Locale")})
	u := classifiedUniverse(map[string]*TypeEntry{"java.util.Locale": {"jdk", "1", locale}},
		map[string]*Row{"java.util.Locale": row("flint.java.util.locale.Locale")})
	u.Classifiers["framework"] = NewClassifier([]string{"java.util.Locale", "java.util.Locale#US"},
		map[string]*Row{"java.util.Locale": row("flint.java.util.locale.Locale"),
			"java.util.Locale#US": {Status: "adapted", D: sp("flint.java.util.locale.Locale.US"), Rules: []string{"R11"}}})
	if got := (&Porter{U: u}).valueSamples("java.util.Locale"); len(got) != 1 || got[0] != "static:java.util.Locale#US" {
		t.Error(got)
	}
}

// TestObjectSamplesReadConstructorRowsFromTheMapping: the universe keeps type rows only, so a hand-ported class's
// constructor row comes from its repository's mapping (java.security.SecureRandom#<init>() in
// api/framework/mapping.json), and the class is built as an object sample outside a batch (porter-p4's finding).
func TestObjectSamplesReadConstructorRowsFromTheMapping(t *testing.T) {
	public := sp("public")
	random := manifestType("java.security.SecureRandom", "class", "java.security", nil,
		Member{Kind: "constructor", Name: "SecureRandom", Visibility: public, Signature: sp("<init>()")},
		Member{Kind: "constructor", Name: "SecureRandom", Visibility: public, Signature: sp("<init>(byte[])"),
			Parameters: []string{"byte[] seed"}})
	random.Visibility = public
	u := classifiedUniverse(map[string]*TypeEntry{"java.security.SecureRandom": {"jdk", "1", random}},
		map[string]*Row{"java.security.SecureRandom": row("flint.java.security.securerandom.SecureRandom")})
	u.Classifiers["framework"] = NewClassifier([]string{"java.security.SecureRandom",
		"java.security.SecureRandom#<init>()"}, map[string]*Row{
		"java.security.SecureRandom":          row("flint.java.security.securerandom.SecureRandom"),
		"java.security.SecureRandom#<init>()": row("flint.java.security.securerandom.SecureRandom.this")})
	u.Bodies = NewBodyTranslator("helper")
	u.Bodies.DeclaredKind = func(string) string { return "class SecureRandom : Random\n{\n}\n" }
	n, ok := (&Porter{U: u}).buildable("java.security.SecureRandom")
	if !ok || n.Value() != "new:java.security.SecureRandom()=" {
		t.Fatal(ok, n.Value())
	}
	u.Bodies.DeclaredKind = func(string) string { return "abstract class SecureRandom : Random\n{\n}\n" }
	if _, ok := (&Porter{U: u}).buildable("java.security.SecureRandom"); ok {
		t.Error("a class its D port declares abstract is not built")
	}
}

// strays lists the files under dir whose names a sampled String gives ("abc", "a-b", "a", ...).
func strays(t *testing.T, dir string) []string {
	t.Helper()
	var out []string
	filepath.WalkDir(dir, func(path string, d os.DirEntry, err error) error {
		if err == nil && !d.IsDir() {
			switch d.Name() {
			case "abc", "a", "a-b", "ABC", "123", "0", "-1", "rwx":
				out = append(out, path)
			}
		}
		return nil
	})
	return out
}

// TestSandboxedOracleLeavesNoFiles records FileWriter(String) on the pinned Temurin and replays a file-creating
// body on DMD: both run in private directories (body.Sandboxed, flint.java.internal.oraclesandbox), so neither the
// scratch tree nor the directory the replay runs from keeps a file the cases created.
func TestSandboxedOracleLeavesNoFiles(t *testing.T) {
	cache := os.Getenv("FLINT_API_CACHE")
	if cache == "" {
		home, _ := os.UserHomeDir()
		cache = filepath.Join(home, ".flint", "cache", "api")
	}
	if _, err := os.Stat(filepath.Join(cache, OracleJava, "bin", "java")); err != nil {
		t.Skip("no pinned Temurin under " + cache)
	}
	dmd, err := exec.LookPath("dmd")
	if err != nil {
		t.Skip("no dmd on PATH")
	}
	here, _ := os.Getwd()
	before := strays(t, here)
	// Temurin
	p := &Porter{U: &Universe{Cache: cache, Types: map[string]*TypeEntry{}}}
	fw := &oracleInfo{element: "java.io.FileWriter#<init>(String)", typeID: "java.io.FileWriter", name: "<init>",
		ctor: true, params: []body.JType{body.TString}, returns: body.TVoid, sandbox: "it opens a file"}
	scratch := t.TempDir()
	out, why := p.runJava([]*oracleInfo{fw}, scratch, func(string) {})
	if len(out[fw.element]) == 0 {
		t.Fatalf("FileWriter(String) recorded nothing: %v", why)
	}
	if s := strays(t, scratch); len(s) > 0 {
		t.Fatalf("Temurin's cases left files: %v", s)
	}
	// DMD
	root := repoRoot(t)
	two := "2"
	replay, err := body.DReplay("p.W#open(int)", body.ReplayTarget{Call: "W.open", Sandbox: true},
		[]body.JType{body.TInt}, body.TInt, []body.Case{{Args: []string{"1"}, Result: &two}},
		func(string) (string, error) { return "", nil })
	if err != nil {
		t.Fatal(err)
	}
	work := t.TempDir()
	source := "module w;\n\nstruct W\n{\n    // SAFETY: a literal path and a checked handle\n" +
		"    static int open(int n) @trusted\n    {\n        import core.stdc.stdio : fclose, fopen;\n\n" +
		"        auto f = fopen(\"abc\", \"w\");\n        assert(f !is null);\n        fclose(f);\n" +
		"        return n + 1;\n    }\n}\n\n" + replay
	if err := os.WriteFile(filepath.Join(work, "w.d"), []byte(source), 0o644); err != nil {
		t.Fatal(err)
	}
	cmd := exec.Command(dmd, "-preview=dip1000", "-unittest", "-main", "-i",
		"-I"+filepath.Join(root, "framework", "java", "source"), "-run", "w.d")
	cmd.Dir = work
	if text, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("the replay failed: %v\n%s", err, text)
	}
	if s := strays(t, work); len(s) > 0 {
		t.Fatalf("the replay left files where it ran: %v", s)
	}
	if after := strays(t, here); len(after) != len(before) {
		t.Fatalf("the checkout gained files: %v", after)
	}
}
