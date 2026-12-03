// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestGroupDigitsFollowsTheNumberStyleCheck(t *testing.T) {
	for in, want := range map[string]string{
		"4228386650900895400L": "4_228_386_650_900_895_400L",
		"12345":                "12_345",
		"-100000":              "-100_000",
		"9999":                 "9999",
		"0x7fffffff":           "0x7fffffff",
		"0":                    "0",
	} {
		if got := groupDigits(in); got != want {
			t.Errorf("groupDigits(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestProbeSourceImportsOnlyItsLeaf(t *testing.T) {
	text := ProbeSource("flint.java.security.spec.keyspec", "KeySpec", "KeySpec")
	for _, want := range []string{"module app;", "import flint.java.security.spec.keyspec : KeySpec;", "@safe:",
		"typeid(KeySpec).toString()", "args.length > 0"} {
		if !strings.Contains(text, want) {
			t.Errorf("probe lacks %q:\n%s", want, text)
		}
	}
	if strings.Count(text, "import ") != 1 {
		t.Errorf("a probe imports only its leaf:\n%s", text)
	}
}

func TestSettleProbesAddsLeavesOnlyToThePortersProbes(t *testing.T) {
	root := t.TempDir()
	pkg := filepath.Join(root, "framework", "java-x")
	write := func(path, text string) {
		t.Helper()
		if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	write(filepath.Join(root, "dub.sdl"), "subPackage \"framework/java-x\"\n")
	write(filepath.Join(pkg, "dub.sdl"), "name \"java-x\"\n")
	write(filepath.Join(pkg, probeDirectory, "flint.java.x.a", "type.json"),
		`{"source": "closure/generated/flint.java.x.a.d", "leaves": [], "data": []}`)
	write(filepath.Join(pkg, probeDirectory, "flint.java.x.b", "type.json"),
		`{"source": "closure/b.d", "leaves": [], "data": []}`)
	report := filepath.Join(root, "audit.out")
	write(report, strings.Join([]string{
		`"new violation: link|java-x|flint.java.x.a|type|O3|undeclared leaf flint.java.lang.error",`,
		`"new violation: link|java-x|flint.java.x.a|type|Oz|undeclared module records flint.java.sql",`,
		// The probe declares flint.java.lang.error once settled: its module records need no baseline row.
		`"new violation: link|java-x|flint.java.x.a|type|O3|undeclared module records flint.java.lang.error",`,
		`"new violation: link|java-x|flint.java.x.b|type|O3|undeclared leaf flint.java.lang.error",`,
		`"new violation: link|java-y|flint.java.y.c|type|O3|undeclared leaf flint.java.lang.error",`,
	}, "\n"))
	rows, changed, err := NewRepo(root).SettleProbes("java-x", report)
	if err != nil {
		t.Fatal(err)
	}
	if changed != 1 || len(rows) != 1 || rows[0] != "link|java-x|flint.java.x.a|type|Oz|undeclared module records flint.java.sql" {
		t.Fatalf("changed %d rows %v", changed, rows)
	}
	var a, b ProbeRecord
	for path, record := range map[string]*ProbeRecord{"flint.java.x.a": &a, "flint.java.x.b": &b} {
		text, _ := os.ReadFile(filepath.Join(pkg, probeDirectory, path, "type.json"))
		if err := json.Unmarshal(text, record); err != nil {
			t.Fatal(err)
		}
	}
	if strings.Join(a.Leaves, ",") != "flint.java.lang,flint.java.lang.error" {
		t.Errorf("generated probe leaves: %v", a.Leaves)
	}
	if len(b.Leaves) != 0 {
		t.Errorf("a lane's probe was rewritten: %v", b.Leaves)
	}
}

// TestSettleProbesGivesHandProbesOnlyPorterLeaves: a lane's probe with another name (a JCA facade's mac.json) that
// now links a leaf the porter wrote declares it after settling; a hand-written leaf it links stays the lane's call.
func TestSettleProbesGivesHandProbesOnlyPorterLeaves(t *testing.T) {
	root := t.TempDir()
	pkg := filepath.Join(root, "framework", "java-x")
	write := func(path, text string) {
		t.Helper()
		if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	write(filepath.Join(root, "dub.sdl"), "subPackage \"framework/java-x\"\n")
	write(filepath.Join(pkg, "dub.sdl"), "name \"java-x\"\n")
	write(filepath.Join(pkg, "source", "flint", "java", "x", "gen.d"), "module flint.java.x.gen;\n\n"+
		"// port:generated port-skeleton/1 openjdk@21.0.13 java.x.Gen sha256:00\nclass Gen\n{\n}\n// port:end\n")
	write(filepath.Join(pkg, "source", "flint", "java", "x", "hand.d"), "module flint.java.x.hand;\n\nclass Hand\n{\n}\n")
	write(filepath.Join(pkg, probeDirectory, "flint.java.x.mac", "mac.json"),
		`{"source": "closure/mac.d", "leaves": ["flint.java.x.mac"], "data": ["table"]}`)
	report := filepath.Join(root, "audit.out")
	write(report, strings.Join([]string{
		`"new violation: link|java-x|flint.java.x.mac|mac|O3|undeclared leaf flint.java.x.gen",`,
		`"new violation: link|java-x|flint.java.x.mac|mac|O3|undeclared leaf flint.java.x.hand",`,
	}, "\n"))
	_, changed, err := NewRepo(root).SettleProbes("java-x", report)
	if err != nil {
		t.Fatal(err)
	}
	var mac ProbeRecord
	text, _ := os.ReadFile(filepath.Join(pkg, probeDirectory, "flint.java.x.mac", "mac.json"))
	if err := json.Unmarshal(text, &mac); err != nil {
		t.Fatal(err)
	}
	if changed != 1 || strings.Join(mac.Leaves, ",") != "flint.java.x.gen,flint.java.x.mac" || mac.Source != "closure/mac.d" ||
		strings.Join(mac.Data, ",") != "table" {
		t.Fatalf("changed %d record %+v", changed, mac)
	}
}

func TestBudgetRowsAppendAndReplaceWithoutTouchingOtherRows(t *testing.T) {
	dir := t.TempDir()
	existing := "{\n  \"flint.java.x.a\": {\n    \"incremental_linked_bytes\": 5,\n    \"template_instances\": 1\n  }\n}\n"
	if err := os.WriteFile(filepath.Join(dir, "leaf-budgets.json"), []byte(existing), 0o644); err != nil {
		t.Fatal(err)
	}
	b, err := loadBudgets(dir)
	if err != nil {
		t.Fatal(err)
	}
	b.set("flint.java.x.b", 110, 0, true, "")
	b.set("flint.java.x.b", 121, 3, true, "framework/java-x/closure/generated/controls/flint.java.x.b.d")
	b.set("flint.java.x.a", 999, 999, false, "") // a lane's row: never rewritten
	var rows map[string]map[string]any
	if err := json.Unmarshal([]byte(b.text), &rows); err != nil {
		t.Fatalf("%v\n%s", err, b.text)
	}
	if rows["flint.java.x.a"]["incremental_linked_bytes"] != 5.0 || rows["flint.java.x.b"]["incremental_linked_bytes"] != 121.0 ||
		rows["flint.java.x.b"]["template_instances"] != 3.0 || rows["flint.java.x.b"]["control"] == nil ||
		!strings.HasPrefix(b.text, existing[:len(existing)-3]) {
		t.Fatalf("rows %v\n%s", rows, b.text)
	}
	empty := &leafBudgets{text: "{\n}\n", rows: map[string]map[string]int{}}
	empty.set("flint.java.x.c", 1, 2, true, "")
	if err := json.Unmarshal([]byte(empty.text), &rows); err != nil || rows["flint.java.x.c"]["template_instances"] != 2.0 {
		t.Fatalf("%v %s", err, empty.text)
	}
}

func TestControlNamesTheLeafsBases(t *testing.T) {
	leaf := "module flint.java.x.e;\n\nimport flint.java.lang.runtimeexception : IllegalStateException;\n\n@safe:\n\n" +
		"class E : IllegalStateException\n{\n}\n"
	control := controlSource(leaf)
	for _, want := range []string{"import flint.java.lang.runtimeexception : IllegalStateException;",
		"typeid(IllegalStateException).toString()"} {
		if !strings.Contains(control, want) {
			t.Errorf("control lacks %q:\n%s", want, control)
		}
	}
	if strings.Contains(control, "flint.java.x.e") {
		t.Errorf("a control never imports its leaf:\n%s", control)
	}
	if controlSource("module m;\n\ninterface I\n{\n}\n") != "" {
		t.Error("a type without bases has no control")
	}
	if c := controlSource("module m;\n\nclass E : Exception\n{\n}\n"); strings.Contains(c, "\n\n\n") {
		t.Fatalf("a control with only D bases has two blank lines, which dfmt rejects:\n%s", c)
	}
	if c := controlSource("module m;\n\nclass E : Exception\n{\n}\n"); !strings.Contains(c, "typeid(Exception)") {
		t.Errorf("druntime bases need no import:\n%s", c)
	}
}

func TestProbesInstantiateTemplates(t *testing.T) {
	leaf := "module flint.java.nio.file.attribute.fileattribute;\n\ninterface FileAttribute(T)\n{\n}\n"
	if got := probeType(leaf, "FileAttribute"); got != "FileAttribute!Object" {
		t.Errorf("got %q", got)
	}
	if got := probeType("class Pair(K, V) : Base\n{\n}\n", "Pair"); got != "Pair!(Object, Object)" {
		t.Errorf("got %q", got)
	}
	if got := probeType("class Plain\n{\n}\n", "Plain"); got != "Plain" {
		t.Errorf("got %q", got)
	}
}

func TestLeafResolverImportsTheDeclaringLeaf(t *testing.T) {
	root := t.TempDir()
	write := func(path, text string) {
		t.Helper()
		if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	write(filepath.Join(root, "dub.sdl"), "subPackage \"framework/java\"\nsubPackage \"framework/java-other\"\n")
	write(filepath.Join(root, "framework/java/dub.sdl"), "name \"java\"\n")
	write(filepath.Join(root, "framework/java-other/dub.sdl"), "name \"java-other\"\n")
	src := filepath.Join(root, "framework/java/source/flint/java/util")
	write(filepath.Join(src, "package.d"), "module flint.java.util;\n\npublic import flint.java.util.locale : Locale;\n"+
		"public import flint.java.util.far : Far;\n\nclass List\n{\n}\n")
	write(filepath.Join(src, "locale.d"), "module flint.java.util.locale;\n\nstruct Locale\n{\n}\n")
	write(filepath.Join(root, "framework/java-other/source/flint/java/util/far.d"), "module flint.java.util.far;\n\nstruct Far\n{\n}\n")
	l := &LeafResolver{repo: NewRepo(root)}
	for symbol, want := range map[string]string{
		"flint.java.util.Locale": "flint.java.util.locale.Locale", // re-exported from a leaf in the same root
		"flint.java.util.Far":    "flint.java.util.Far",           // a leaf in another DUB package: keep
		"flint.java.util.List":   "flint.java.util.List",          // declared in the aggregate itself
	} {
		if got := l.Resolve(symbol); got != want {
			t.Errorf("Resolve(%s) = %s, want %s", symbol, got, want)
		}
	}
}

func TestLongControlIsLaidOutByDfmt(t *testing.T) {
	root := repoRoot(t)
	if _, err := os.Stat(filepath.Join(root, ".tools", "bin", "dfmt")); err != nil {
		t.Skip("no pinned dfmt in this checkout")
	}
	leaf := "module m;\n\nimport flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;\n" +
		"import flint.java.security.interfaces.dsaparams : DSAParams;\n\n@safe:\n\n" +
		"class DSAParameterSpec : AlgorithmParameterSpec, DSAParams\n{\n}\n"
	control := controlSource(leaf)
	if longestLine(control) <= hardLineLimit {
		t.Fatalf("the fixture should pass 120 columns:\n%s", control)
	}
	laid, err := layoutControl(root, control)
	if err != nil {
		t.Fatal(err)
	}
	if longestLine(laid) > hardLineLimit || !strings.Contains(laid, "typeid(DSAParams)") {
		t.Errorf("not laid out within 120 columns:\n%s", laid)
	}
	again, err := formatter.run(root, laid)
	if err != nil || again != laid {
		t.Errorf("not dfmt's fixed point (%v):\n%s", err, again)
	}
	short := controlSource("module m;\n\nclass E : Exception\n{\n}\n")
	if got, _ := layoutControl(root, short); got != short {
		t.Errorf("a control that fits is left as written:\n%s", got)
	}
}
