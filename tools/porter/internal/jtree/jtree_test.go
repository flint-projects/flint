// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package jtree

import (
	"bytes"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"reflect"
	"runtime"
	"strings"
	"testing"
)

// The golden unit is the javac plugin's output for tools/porter/javac-plugin/testdata/golden/sample/Sample.java,
// kept as data so a port of this reader (ADR-037: Flint later) checks against the same file.
func goldenDir(t *testing.T) string {
	_, file, _, _ := runtime.Caller(0)
	return filepath.Join(filepath.Dir(file), "..", "..", "javac-plugin", "testdata", "golden", "sample")
}

func golden(t *testing.T) (*Unit, []byte) {
	dir := goldenDir(t)
	u, err := Read(filepath.Join(dir, "Sample.java.jtree.json"))
	if err != nil {
		t.Fatal(err)
	}
	src, err := os.ReadFile(filepath.Join(dir, "Sample.java"))
	if err != nil {
		t.Fatal(err)
	}
	return u, src
}

// calls lists every call and new node under n by name.
func calls(n *Node) map[string][]*Node {
	out := map[string][]*Node{}
	n.Walk(func(c *Node) bool {
		if c.K == "call" || c.K == "new" {
			name := c.Name
			if c.K == "new" {
				name = "new " + c.Class
			}
			out[name] = append(out[name], c)
		}
		return true
	})
	return out
}

func member(t *testing.T, u *Unit, name string) *Node {
	t.Helper()
	for _, m := range u.Type("sample.Sample").Members {
		if m.Name == name {
			return m
		}
	}
	t.Fatalf("no member %s", name)
	return nil
}

func TestGoldenUnit(t *testing.T) {
	u, _ := golden(t)
	if !u.Clean() || u.Package != "sample" || u.Source != "sample/Sample.java" {
		t.Fatalf("unit header: %+v", u)
	}
	if got := u.Type("sample.Sample").TypeParams; len(got) != 1 || got[0].Name != "E" ||
		got[0].Bounds[0] != "java.lang.Comparable<E>" {
		t.Fatalf("type parameters: %+v", got)
	}
	for name, want := range map[string]string{"SHIFT": "16", "NAME": "s16c", "BIG": "2147483648", "NARROW": "44"} {
		if c := member(t, u, name).Const; c == nil || string(*c) != want {
			t.Errorf("%s constant = %v, want %s", name, c, want)
		}
	}
}

func TestGoldenCalls(t *testing.T) {
	u, _ := golden(t)
	cs := calls(member(t, u, "calls"))
	// overloads: max(short, int) is max(int,int) with the short widened; max(long, Integer) unboxes and widens
	if m := cs["max"]; len(m) != 2 || m[0].Callee.Desc != "(II)I" || m[1].Callee.Desc != "(JJ)J" {
		t.Fatalf("max overloads: %+v %+v", m[0].Callee, m[1].Callee)
	}
	if conv := cs["max"][0].Args[0].Conv; !reflect.DeepEqual(conv, []string{"widen:int"}) {
		t.Errorf("short argument conversion %v", conv)
	}
	if conv := cs["max"][1].Args[1].Conv; !reflect.DeepEqual(conv, []string{"unbox:int", "widen:long"}) {
		t.Errorf("Integer argument conversion %v", conv)
	}
	if s := cs["sum"]; len(s) != 3 || !s[0].Varargs || !s[1].Varargs || s[2].Varargs {
		t.Errorf("varargs calls: %v %v %v", s[0].Varargs, s[1].Varargs, s[2].Varargs)
	}
	if one := cs["one"][0]; one.Inferred["T"] != "java.lang.String" || one.Dispatch != "static" || one.Via != "static" {
		t.Errorf("inferred %v, dispatch %s, via %s", one.Inferred, one.Dispatch, one.Via)
	}
	hooks := cs["hook"]
	if len(hooks) != 2 || hooks[0].Dispatch != "super" || hooks[1].Dispatch != "virtual" ||
		hooks[1].Callee.Owner != "sample.Base" || hooks[1].Via != "this" {
		t.Errorf("hook calls: %+v %+v", hooks[0], hooks[1])
	}
	if size := cs["size"][0]; size.Dispatch != "interface" || !size.Callee.Interface {
		t.Errorf("List.size dispatch %s", size.Dispatch)
	}
	// the field of the base class
	var inherited *Node
	member(t, u, "calls").Walk(func(n *Node) bool {
		if n.K == "ident" && n.Name == "inherited" {
			inherited = n
		}
		return true
	})
	if inherited == nil || inherited.Sym.Owner != "sample.Base" || inherited.Via != "this" {
		t.Fatalf("inherited field: %+v", inherited)
	}
}

func TestGoldenLambdas(t *testing.T) {
	u, _ := golden(t)
	var lambdas, refs, anon []*Node
	member(t, u, "lambdas").Walk(func(n *Node) bool {
		switch {
		case n.K == "lambda":
			lambdas = append(lambdas, n)
		case n.K == "mref":
			refs = append(refs, n)
		case n.IsClass() && n.Nesting == "anonymous":
			anon = append(anon, n)
		}
		return true
	})
	if len(lambdas) != 1 || lambdas[0].Fn.Method.Name != "apply" ||
		lambdas[0].Fn.MType != "(java.lang.String)java.lang.Integer" ||
		len(lambdas[0].Captures) != 1 || lambdas[0].Captures[0].Name != "base" {
		t.Fatalf("lambda: %+v", lambdas)
	}
	kinds := []string{}
	for _, r := range refs {
		kinds = append(kinds, r.Kind)
	}
	if !reflect.DeepEqual(kinds, []string{"ctor", "unbound", "bound"}) {
		t.Errorf("method reference kinds %v", kinds)
	}
	if len(anon) != 1 || !anon[0].CapturesThis || len(anon[0].Captures) != 1 {
		t.Errorf("anonymous class: %+v", anon)
	}
}

func TestErasure(t *testing.T) {
	bounds := map[string]string{"E": "java.lang.Comparable<E>", "T": "java.lang.Object"}
	for in, want := range map[string]string{
		"java.util.List<java.lang.String>": "java.util.List",
		"java.util.Map<K,V>.Entry<K,V>":    "java.util.Map.Entry",
		"E":                                "java.lang.Comparable",
		"E[]":                              "java.lang.Comparable[]",
		"T":                                "java.lang.Object",
		"capture extends java.lang.Number": "java.lang.Number",
		"capture super java.lang.Integer":  "java.lang.Object",
		"int[][]":                          "int[][]",
		"java.lang.Comparable<E>&java.io.Serializable":    "java.lang.Comparable",
		"sample.Sample<capture extends java.lang.Object>": "sample.Sample",
	} {
		if got := Erasure(in, bounds); got != want {
			t.Errorf("Erasure(%q) = %q, want %q", in, got, want)
		}
	}
}

func TestLexAndAlign(t *testing.T) {
	src := []byte("int f(String s) { /* s x */ String t = \"s\" + 'x'; return s.length() + t.x + 0x1F + 1e-5; }" +
		" // s\n")
	tokens := Lex(src, 0, len(src))
	var texts []string
	for _, tok := range tokens {
		texts = append(texts, tok.Text)
	}
	if got := strings.Join(texts, " "); got != "f String s String t s length t x" {
		t.Fatalf("tokens %q", got)
	}
	// the helper's leaves of the body, in pre-order
	leaves := []Leaf[int]{{1, "String"}, {2, "t"}, {3, "s"}, {4, "length"}, {5, "t"}, {6, "x"}}
	offsets, missed := Align(leaves, tokens[3:])
	if missed != 0 || offsets[3] != bytes.Index(src, []byte("s.length")) ||
		offsets[6] != bytes.Index(src, []byte("x + 0x")) {
		t.Fatalf("offsets %v, missed %d", offsets, missed)
	}
	// a spelling whose counts differ is never guessed: s is twice among these tokens, once among the leaves
	offsets, missed = Align(leaves, tokens[2:])
	if _, ok := offsets[3]; ok || missed != 1 || offsets[4] != bytes.Index(src, []byte("length")) {
		t.Fatalf("offsets %v, missed %d", offsets, missed)
	}
}

func TestLexUTF16(t *testing.T) {
	// javac counts UTF-16 units: a supplementary character in a comment counts two
	src := []byte("/* \U0001F600 é */ abc")
	tokens := Lex(src, 0, 1<<30)
	if len(tokens) != 1 || tokens[0].Offset != 3+2+1+1+1+2+1 {
		t.Fatalf("%+v", tokens)
	}
}

// TestPluginReproducesGolden reruns the javac plugin on Sample.java when the pinned JDK and the built plugin are
// present (tools/porter/javac-plugin/build.sh), and requires the golden bytes.
func TestPluginReproducesGolden(t *testing.T) {
	home, _ := os.UserHomeDir()
	java := filepath.Join(home, ".flint", "cache", "api", "temurin-jdk-21.0.13+9", "bin", "java")
	dir := goldenDir(t)
	jar := filepath.Join(dir, "..", "..", "..", "..", "..", "..", ".flint", "jtree-plugin", "jtree.jar")
	if _, err := os.Stat(java); err != nil {
		t.Skip("no pinned JDK")
	}
	if _, err := os.Stat(jar); err != nil {
		t.Skip("plugin not built (tools/porter/javac-plugin/build.sh)")
	}
	work := t.TempDir()
	root := filepath.Dir(dir)
	jobs := filepath.Join(work, "jobs.txt")
	if err := os.WriteFile(jobs, []byte("job sample\nfile "+filepath.Join(dir, "Sample.java")+"\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	out := filepath.Join(work, "out")
	cmd := exec.Command(java, "-cp", jar, "flint.jtree.Main", "--out", out, "--root", root, jobs)
	if text, err := cmd.CombinedOutput(); err != nil {
		t.Fatalf("%v: %s", err, text)
	}
	got, err := os.ReadFile(filepath.Join(out, "sample", "Sample.java.jtree.json"))
	if err != nil {
		t.Fatal(err)
	}
	want, _ := os.ReadFile(filepath.Join(dir, "Sample.java.jtree.json"))
	if !bytes.Equal(got, want) {
		t.Fatal("the plugin's output differs from the golden Sample.java.jtree.json; rerun it and review the diff")
	}
}

func TestDeclaredNames(t *testing.T) {
	u, _ := golden(t)
	names := DeclaredNames(u)
	for in, want := range map[string]string{"List": "java.util.List", "Base": "sample.Base",
		"Comparable": "java.lang.Comparable", "Sample": "sample.Sample", "Integer": "java.lang.Integer"} {
		if got := names[in]; got != want {
			t.Errorf("DeclaredNames[%q] = %q, want %q", in, got, want)
		}
	}
	// a spelling two declared types share is ambiguous
	amb := DeclaredNames(&Unit{Types: []*Node{{K: "class", Name: "p.A", Members: []*Node{
		{K: "field", Name: "x", T: "java.security.Certificate"},
		{K: "field", Name: "y", T: "java.security.cert.Certificate"}}}}})
	if q, ok := amb["Certificate"]; !ok || q != "" {
		t.Errorf("ambiguous Certificate = %q, %v", q, ok)
	}
}

func TestStrKeepsLoneSurrogates(t *testing.T) {
	for in, want := range map[string][]uint16{
		`"aé"`:                   {'a', 0xe9},
		`"😀"`:                    {0xd83d, 0xde00},
		`"\ud800"`:               {0xd800},
		`"x\udc00y"`:             {'x', 0xdc00, 'y'},
		`"\ud800A"`:              {0xd800, 'A'},
		`"\udfff\ud800\ud800\""`: {0xdfff, 0xd800, 0xd800, '"'},
		`"\\\/\n"`:               {'\\', '/', '\n'},
	} {
		var s Str
		if err := json.Unmarshal([]byte(in), &s); err != nil {
			t.Fatalf("%s: %v", in, err)
		}
		if got := s.UTF16(); !reflect.DeepEqual(got, want) {
			t.Errorf("%s: units %x, want %x", in, got, want)
		}
	}
	var s Str
	for _, bad := range []string{`"\u12"`, `"\q"`, `12`} {
		if err := json.Unmarshal([]byte(bad), &s); err == nil {
			t.Errorf("%s: no error", bad)
		}
	}
}
