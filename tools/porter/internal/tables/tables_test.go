// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package tables

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestTheCheckedInTablesLoad(t *testing.T) {
	tb := T()
	if len(tb.Rules.Rules) < 28+33+13 {
		t.Errorf("rules.json has %d rules", len(tb.Rules.Rules))
	}
	for _, id := range []string{"R19", "B20", "O5"} {
		if RuleOf(id) == nil {
			t.Errorf("rules.json has no %s", id)
		}
	}
}

func TestIdentifiers(t *testing.T) {
	for in, want := range map[string]string{"module": "module_", "a$b": "a_b", "version": "version_", "name": "name",
		"in": "in_", "Function": "Function"} {
		if got := DName(in); got != want {
			t.Errorf("DName(%q) = %q, want %q", in, got, want)
		}
	}
	for in, want := range map[string]string{"1234": "1234", "12345": "12_345", "1000000": "1_000_000",
		"9223372036854775807": "9_223_372_036_854_775_807"} {
		if got := GroupDigits(in); got != want {
			t.Errorf("GroupDigits(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestTypeMap(t *testing.T) {
	if PrimD("char") != "wchar" || PrimD("int") != "int" || PrimD("String") != "" {
		t.Error("primitive spellings")
	}
	char := Primitive("char")
	if char.InScope("org.example") || !char.InScope("javax.crypto") || char.Outside != "no rule maps Java char" {
		t.Error("char is R14's in java.* and javax.* only")
	}
	if m := Type("java.util.Map"); m.Instantiate([]string{"string", "int"}) != "Map!(string, int)" ||
		m.RawError("Map") != "raw Map" {
		t.Error(m)
	}
	if l := Type("java.util.List"); l.RawError("java.util.List") != "raw java.util.List" {
		t.Error(l.RawError("java.util.List"))
	}
	if Druntime("java.lang.Exception") != "Exception" || Druntime("java.lang.RuntimeException") != "" ||
		!ThrowableRoot("java.lang.RuntimeException") {
		t.Error("R8's throwables")
	}
	if strings.Join(DroppedBases(), " ") != "java.io.Serializable java.lang.Cloneable" {
		t.Error(DroppedBases())
	}
	if d, rules := NullableValue("Locale"); d != "Nullable!(Locale)" || strings.Join(rules, "") != "R5" ||
		!ValueKind("enum") || ValueKind("class") {
		t.Error(d, rules)
	}
	if AnyName() != "flint.engine.aot.Any" {
		t.Error(AnyName())
	}
	if module, name := AnyImport(); module != "flint.engine.aot.any" || name != "Any" {
		t.Error(module, name)
	}
}

func TestAnnotations(t *testing.T) {
	if !Ignored("Override") || !Ignored("Contended") || Ignored("ForceInline") || Ignored("PreviewFeature") {
		t.Error("Ignored")
	}
	if Inline("ForceInline") != "pragma(inline, true)" || Inline("Override") != "" {
		t.Error("Inline")
	}
	if !LocalNoEffect("SuppressWarnings") || !LocalNoEffect("java.lang.SuppressWarnings") || LocalNoEffect("Override") {
		t.Error("LocalNoEffect")
	}
}

func TestAreasHelpersAndOracle(t *testing.T) {
	for in, want := range map[string][2]string{
		"javax.crypto.spec":  {"javax.crypto", "java-crypto"},
		"javax.net.ssl":      {"javax.net", "java-net-ssl"},
		"java.util.zip":      {"java.util", "java-util"},
		"javax.sql":          {"javax.sql", "java-sql"},
		"java":               {"java", "java-java"},
		"javax.security.cer": {"javax.security", "java-security"},
	} {
		if p, d := AreaOf(in); p != want[0] || d != want[1] {
			t.Errorf("AreaOf(%q) = %s, %s", in, p, d)
		}
	}
	if id := DivisionHelper("long", "%"); id != "lrem" || HelperOf(id).Module != "flint.java.internal.division" {
		t.Error(id)
	}
	if DivisionHelper("double", "/") != "" {
		t.Error("no floating division helper")
	}
	if MaxCases() != 48 || CallTimeoutMillis() != 5000 || !VMLimit("java.lang.StackOverflowError") {
		t.Error("oracle limits")
	}
	matched := func(name, receiver string, args int) bool {
		for _, b := range BlockingRows() {
			if b.Matches(name, receiver, args) {
				return true
			}
		}
		return false
	}
	if !matched("park", "U", 2) || !matched("parkNanos", "", 1) || matched("park", "other", 0) ||
		!matched("wait", "this", 2) || matched("wait", "this", 3) || matched("wait", "lock", 0) {
		t.Error("blocking calls")
	}
}

// TestALoadRefusesWhatThePorterWouldMisread: an unknown field, a wrong schema, an annotation effect no code applies.
func TestALoadRefusesWhatThePorterWouldMisread(t *testing.T) {
	for name, edit := range map[string][2]string{
		"identifiers.json": {`"suffix": "_"`, `"suffix": "_", "prefix": "x"`},
		"oracle.json":      {`"flint.compiler.oracle/1"`, `"flint.compiler.oracle/2"`},
		"annotations.json": {`"effect": "ignore", "reason": "javac's heap`, `"effect": "erase", "reason": "javac's heap`},
		// the analysis takes the first row that holds: a list must end with the condition always
		"extension-policy.json": {`"when": "always", "policy": "open", "reason": "a public or protected non-final`,
			`"when": "default", "policy": "open", "reason": "a public or protected non-final`},
	} {
		dir := t.TempDir()
		if err := os.MkdirAll(filepath.Join(dir, "api", "compiler"), 0o755); err != nil {
			t.Fatal(err)
		}
		for file := range Files {
			raw, err := os.ReadFile(filepath.Join(Root(), "api", "compiler", file))
			if err != nil {
				t.Fatal(err)
			}
			text := string(raw)
			if file == name {
				if !strings.Contains(text, edit[0]) {
					t.Fatalf("%s lacks %s", name, edit[0])
				}
				text = strings.Replace(text, edit[0], edit[1], 1)
			}
			if err := os.WriteFile(filepath.Join(dir, "api", "compiler", file), []byte(text), 0o644); err != nil {
				t.Fatal(err)
			}
		}
		if _, err := Load(dir); err == nil || !strings.Contains(err.Error(), name) {
			t.Errorf("%s: %v", name, err)
		}
	}
}

// TestOracleSamplingRowsAreChecked: oracle.json's array shapes, accessor rows and interface menu load, and a row the
// oracle couldn't apply is refused when the tables load.
func TestOracleSamplingRowsAreChecked(t *testing.T) {
	if a := ArraySampling(); !a.Null || len(a.Shapes) == 0 || len(a.ReferenceShapes) == 0 {
		t.Error("oracle.json samples arrays", a)
	}
	if r := ResultRow("java.util.OptionalInt"); r == nil || r.Observers[1].Method != "getAsInt" {
		t.Error("OptionalInt is compared through getAsInt")
	}
	list := InterfaceRow("java.util.List")
	if list == nil || list.Arity != 1 || !list.Samples[1].Fits([]string{"java.lang.String"}) ||
		list.Samples[1].Fits([]string{"java.lang.Integer"}) || !list.Samples[0].Fits([]string{"java.lang.Integer"}) {
		t.Error("List's menu fits its type argument")
	}
	if r := ReceiverRules(); !r.AbstractSubclass || r.Unimplemented != "java.lang.AbstractMethodError" {
		t.Error(r)
	}
	for name, bad := range map[string]func(o *Oracle){
		"negative shape": func(o *Oracle) { o.Arrays.Shapes = [][]int{{-1}} },
		"object accessor": func(o *Oracle) {
			o.Results = []*OracleResult{{Java: "p.V", Observers: []*OracleObserver{{Method: "get", Returns: "p.W"}}}}
		},
		"past the arity": func(o *Oracle) {
			o.Interfaces = []*OracleInterface{{Java: "p.I", Arity: 1, Samples: []*OracleInterfaceSample{
				{Java: "x", D: "{type}.of({2})"}}}}
		},
		"when of another arity": func(o *Oracle) {
			o.Interfaces = []*OracleInterface{{Java: "p.I", Arity: 2, Samples: []*OracleInterfaceSample{
				{When: []string{"*"}, Java: "x", D: "y"}}}}
		},
	} {
		tb := *T()
		tb.Oracle = T().Oracle
		bad(&tb.Oracle)
		if err := tb.checkOracle(); err == nil {
			t.Errorf("%s: loads", name)
		}
	}
}
