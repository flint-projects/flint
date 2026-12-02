// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestAreaOf(t *testing.T) {
	cases := map[string][2]string{
		"javax.crypto":                 {"javax.crypto", "java-crypto"},
		"javax.crypto.spec":            {"javax.crypto", "java-crypto"},
		"javax.net":                    {"javax.net", "java-net-ssl"},
		"javax.net.ssl":                {"javax.net", "java-net-ssl"},
		"javax.security.auth.x500":     {"javax.security.auth", "java-security-auth"},
		"javax.security.cert":          {"javax.security.cert", "java-security-cert"},
		"javax.annotation.processing":  {"javax.annotation", "java-annotation"},
		"javax.crypto2":                {"javax.crypto2", "java-crypto2"},
		"javax.security.authorization": {"javax.security", "java-security"},
	}
	for pkg, want := range cases {
		prefix, name := AreaOf(pkg)
		if prefix != want[0] || name != want[1] {
			t.Errorf("AreaOf(%s) = %s, %s; want %s, %s", pkg, prefix, name, want[0], want[1])
		}
	}
	if m := AreaModule("javax.net"); m != "flint.javax.net" {
		t.Errorf("AreaModule = %s", m)
	}
}

func testArea() *Area {
	return &Area{Name: "java-crypto", Prefix: "javax.crypto", Module: "flint.javax.crypto", Upstream: "openjdk@21.0.13"}
}

func TestRecipeDependencies(t *testing.T) {
	text := RecipeText(testArea(), []string{"java-security", "java", "java"})
	if !strings.HasPrefix(text, NewPackageMarker+"\n") || !strings.Contains(text, `license "`+GPLCE+`"`) {
		t.Fatalf("recipe:\n%s", text)
	}
	if got := RecipeDependencies(text); strings.Join(got, ",") != "java,java-security" {
		t.Fatalf("dependencies %v", got)
	}
	// The structural gate counts every `dependency` word: the recipe has exactly its flint:* lines.
	if strings.Count(text, "dependency") != 2 {
		t.Fatalf("recipe names `dependency` outside its dependency lines:\n%s", text)
	}
	again := WithDependencies(text, []string{"engine-aot"})
	if got := RecipeDependencies(again); strings.Join(got, ",") != "engine-aot" {
		t.Fatalf("rewritten dependencies %v", got)
	}
	if WithDependencies(again, []string{"java-security", "java"}) != text {
		t.Fatalf("rewriting back does not restore the recipe")
	}
}

const policyText = `{
 "schema": "flint.framework/1",
 "modules": {
  "aop": {
   "directory": "framework/aop",
   "dependencies": [
    "beans"
   ]
  },
  "java-zip": {
   "directory": "framework/java-zip",
   "dependencies": []
  },
  "web": {
   "directory": "framework/web",
   "dependencies": [
    "java"
   ]
  }
 }
}
`

func TestPolicyEntry(t *testing.T) {
	a := testArea()
	text, err := WithPolicyEntry(policyText, a.Name, PolicyEntryText(a, []string{"java"}))
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(text, "  },\n  \"java-crypto\": {\n") || strings.Index(text, "java-crypto") > strings.Index(text, `"web"`) {
		t.Fatalf("the entry does not follow the last java module:\n%s", text)
	}
	if _, err := WithPolicyEntry(text, a.Name, PolicyEntryText(a, nil)); err == nil {
		t.Fatalf("a second entry was accepted")
	}
	text, err = WithPolicyDependencies(text, a.Name, []string{"java-security", "java"})
	if err != nil {
		t.Fatal(err)
	}
	start, end, _ := policyEntrySpan(text, a.Name)
	if !strings.Contains(text[start:end], "\"dependencies\": [\n    \"java\",\n    \"java-security\"\n   ],") {
		t.Fatalf("dependencies not rewritten:\n%s", text[start:end])
	}
	if !strings.Contains(text, "\"web\": {\n   \"directory\": \"framework/web\",\n   \"dependencies\": [\n    \"java\"\n   ]") {
		t.Fatalf("another module's dependencies changed:\n%s", text)
	}
	text, err = WithPolicyBudget(text, a.Name, map[string]int{"incremental_linked_bytes": 31000, "template_instances": 700})
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(text, "\"incremental_linked_bytes\": 31000,") || !strings.Contains(text, "\"template_instances\": 700\n") {
		t.Fatalf("budget not set:\n%s", text)
	}
}

func TestWithSubPackage(t *testing.T) {
	text := "name \"flint\"\nsubPackage \"packages/core\"\nsubPackage \"framework/java\"\nsubPackage \"framework/java-net\"\n" +
		"subPackage \"framework/java-net-spi\"\nsubPackage \"framework/java-net-url\"\nsubPackage \"framework/java-util\"\n" +
		"subPackage \"framework/java-jar-entry\"\nsubPackage \"framework/jdbc\"\n"
	out, err := WithSubPackage(text, "framework/java-net-ssl")
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(out, "\"framework/java-net-spi\"\nsubPackage \"framework/java-net-ssl\"\nsubPackage \"framework/java-net-url\"") {
		t.Fatalf("misplaced:\n%s", out)
	}
	if again, _ := WithSubPackage(out, "framework/java-net-ssl"); again != out {
		t.Fatalf("added twice")
	}
}

func TestImportedModules(t *testing.T) {
	src := "module a.b;\n\nimport flint.java.lang : Object;\npublic import flint.javax.crypto.x : X, Y;\n" +
		"import std.typecons, core.atomic;\nimport io = flint.java.io;\nvoid f()\n{\n    import flint.java.util.list : List;\n}\n"
	got := strings.Join(ImportedModules(src), ",")
	want := "flint.java.lang,flint.javax.crypto.x,std.typecons,core.atomic,flint.java.io,flint.java.util.list"
	if got != want {
		t.Fatalf("got %s\nwant %s", got, want)
	}
}

func TestBenchSource(t *testing.T) {
	if s := BenchSource(nil); !strings.Contains(s, benchMarker) || strings.Contains(s, "typeid") {
		t.Fatalf("empty bench:\n%s", s)
	}
	s := BenchSource(map[string]string{"flint.javax.crypto.b": "B", "flint.javax.crypto.a": "A"})
	if strings.Index(s, "crypto.a : A") > strings.Index(s, "crypto.b : B") || !strings.Contains(s, "typeid(B)") {
		t.Fatalf("bench:\n%s", s)
	}
}

func TestJavaPackageOf(t *testing.T) {
	for key, want := range map[string]string{
		"javax/crypto/Cipher/Turkish.java":               "javax.crypto",
		"javax/net/ssl/templates/SSLSocketTemplate.java": "javax.net.ssl.templates",
		"java/util/concurrent/tck/JSR166TestCase.java":   "java.util.concurrent.tck",
		"javax/net/ssl/SSLEngine/TestAllSuites.java#id0": "javax.net.ssl",
	} {
		if got := JavaPackageOf(key); got != want {
			t.Errorf("JavaPackageOf(%s) = %s, want %s", key, got, want)
		}
	}
}

func TestMoveUpstreamTests(t *testing.T) {
	root := t.TempDir()
	write := func(rel, text string) {
		if err := writeFile(filepath.Join(root, rel), text); err != nil {
			t.Fatal(err)
		}
	}
	write("policy/framework.json", `{"modules": {"java": {"directory": "framework/java", "upstream": "openjdk@21.0.13"},
"java-crypto": {"directory": "framework/java-crypto", "upstream": "openjdk@21.0.13"}}}`)
	write("framework/java/upstream-tests.json", `{"schema": "flint.upstream-tests/1", "classes": {
"java/lang/A.java": {"status": "deferred", "phase": "2"},
"javax/crypto/Cipher/B.java": {"status": "deferred", "phase": "2"},
"javax/cryptox/C.java": {"status": "excluded", "reason": "x"}}}`)
	a := testArea()
	write("framework/java-crypto/upstream-tests.json", UpstreamTestsText(a))
	write(upstreamTestsBaseline, `{"schema": "s", "note": "n", "modules": {"java": ["java/lang/A.java",
"javax/crypto/Cipher/B.java"], "zz": ["q"]}}`)
	n, err := MoveUpstreamTests(root, a)
	if err != nil || n != 1 {
		t.Fatalf("moved %d, %v", n, err)
	}
	read := func(rel string) string {
		data, err := os.ReadFile(filepath.Join(root, rel))
		if err != nil {
			t.Fatal(err)
		}
		return string(data)
	}
	if java := read("framework/java/upstream-tests.json"); strings.Contains(java, "javax/crypto/") ||
		!strings.Contains(java, "javax/cryptox/C.java") {
		t.Fatalf("java record:\n%s", java)
	}
	if mine := read("framework/java-crypto/upstream-tests.json"); !strings.Contains(mine,
		"\"javax/crypto/Cipher/B.java\": {\n      \"phase\": \"2\",\n      \"status\": \"deferred\"\n    }") {
		t.Fatalf("new record:\n%s", mine)
	}
	want := "{\n  \"schema\": \"s\",\n  \"note\": \"n\",\n  \"modules\": {\n    \"java\": [\n      \"java/lang/A.java\"\n" +
		"    ],\n    \"java-crypto\": [\n      \"javax/crypto/Cipher/B.java\"\n    ],\n    \"zz\": [\n      \"q\"\n    ]\n  }\n}\n"
	if got := read(upstreamTestsBaseline); got != want {
		t.Fatalf("baseline:\n%s", got)
	}
	if n, err := MoveUpstreamTests(root, a); err != nil || n != 0 {
		t.Fatalf("a second move moved %d, %v", n, err)
	}
}

func TestMeasuredBudget(t *testing.T) {
	path := filepath.Join(t.TempDir(), "r.json")
	report := `{"steps": [{"step": "tests"}, {"step": "budgets", "details": {"incremental_linked_bytes": {"measured": 1000,
"budget": 8000}, "template_instances": {"measured": 641, "budget": 120}, "provisional, not gated": ["x"]}}]}`
	if err := os.WriteFile(path, []byte(report), 0o644); err != nil {
		t.Fatal(err)
	}
	got, err := MeasuredBudget(path)
	if err != nil || got["incremental_linked_bytes"] != 1100 || got["template_instances"] != 706 {
		t.Fatalf("%v %v", got, err)
	}
}
