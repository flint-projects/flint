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
	text := ProbeSource("flint.java.security.spec.keyspec", "KeySpec")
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
	if c := controlSource("module m;\n\nclass E : Exception\n{\n}\n"); !strings.Contains(c, "typeid(Exception)") {
		t.Errorf("druntime bases need no import:\n%s", c)
	}
}
