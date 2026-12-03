// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/py"
)

// The cross-check runs on the javac plugin's golden unit (tools/porter/javac-plugin/testdata/golden/sample) and the
// C helper's recorded --bodies output for the same file.
func goldenSample(t *testing.T) (string, *body.File) {
	t.Helper()
	dir := filepath.Join(repoRoot(t), "tools", "porter", "javac-plugin", "testdata", "golden")
	raw, err := os.ReadFile(filepath.Join(dir, "sample", "Sample.java.bodies.json"))
	if err != nil {
		t.Fatal(err)
	}
	f, err := body.Parse(raw)
	if err != nil {
		t.Fatal(err)
	}
	return dir, f
}

// node is the first node under root of kind k whose text is text.
func node(root *body.Node, k, text string) *body.Node {
	var found *body.Node
	root.Walk(func(n *body.Node) bool {
		if found == nil && n.K == k && n.Text() == text {
			found = n
		}
		return found == nil
	})
	return found
}

func TestJtreeCrossCheck(t *testing.T) {
	dir, file := goldenSample(t)
	store := NewJtreeStore(dir, dir)
	source := filepath.Join(dir, "sample", "Sample.java")
	ast := file.Find(56, "calls")
	check := store.Checker(source, "sample.Sample#calls(Integer,short)", "sample.Sample", 56, "calls", ast)
	if check == nil {
		t.Fatal("no checker for calls")
	}
	maxInts := node(ast, "method_invocation", "max(sh,2)")
	maxLongs := node(ast, "method_invocation", "max(a,boxed)")
	if maxInts == nil || maxLongs == nil {
		t.Fatal("no max calls in the helper's tree")
	}
	ints := &body.Callee{Element: "sample.Sample#max(int,int)", Params: []body.JType{body.TInt, body.TInt},
		Static: true, Returns: body.TInt}
	longs := &body.Callee{Element: "sample.Sample#max(long,long)", Params: []body.JType{body.TLong, body.TLong},
		Static: true, Returns: body.TLong}
	check.Call(maxInts, ints)   // javac's choice
	check.Call(maxLongs, longs) // javac's choice
	check.Call(maxLongs, ints)  // a heuristic that missed unboxing then widening
	check.Expr(maxLongs, body.TLong)
	check.Expr(node(ast, "identifier", "boxed"), body.TInt) // javac: Integer
	check.Name(node(ast, "identifier", "inherited"), &body.Var{Owner: "sample.Sample"})
	check.Name(node(ast, "identifier", "sh"), nil)
	r := store.Log.Report()
	text := py.Dumps(r, 1, false, false)
	counts, _ := r.Get("disagreements")
	if got := counts.(*py.Dict).Keys(); strings.Join(got, ",") != "field owner,overload,type of a ident" {
		t.Fatalf("disagreement categories %v\n%s", got, text)
	}
	for _, want := range []string{"porter sample.Sample#max(int,int), javac sample.Sample#max(long,long)",
		"porter int, javac java.lang.Integer", "porter sample.Sample, javac sample.Base"} {
		if !strings.Contains(text, want) {
			t.Errorf("report lacks %q:\n%s", want, text)
		}
	}
	// the anonymous class's run() has no member the porter derives: no checker
	if store.Checker(source, "x", "sample.Sample", 80, "run", file.Find(80, "run")) != nil {
		t.Error("a checker for an anonymous class's method")
	}
}

// TestJtreeResolvesKeyStoreSpi is the cross-check's KeyStore finding: KeyStoreSpi's Certificate is the imported
// java.security.cert.Certificate, not the deprecated java.security.Certificate of its own package. It runs on the
// OpenJDK corpus the porter gate caches (.flint/cache/jtree), when present.
func TestJtreeResolvesKeyStoreSpi(t *testing.T) {
	root := repoRoot(t)
	dirs, _ := filepath.Glob(filepath.Join(root, ".flint", "cache", "jtree", "*", "openjdk-21.0.13"))
	cache := filepath.Join(root, ".flint", "cache", "api")
	if len(dirs) != 1 {
		t.Skip("no cached OpenJDK typed trees (tools/porter/jtree_corpus.py --cached .flint/cache/jtree)")
	}
	resolved, err := filepath.EvalSymlinks(cache)
	if err != nil {
		t.Skip("no API cache")
	}
	store := NewJtreeStore(filepath.Dir(dirs[0]), resolved)
	u := NewUniverse(root, resolved)
	if q, ok := store.Resolve(u, "java.security.KeyStoreSpi", "Certificate"); !ok || q != "java.security.cert.Certificate" {
		t.Fatalf("Resolve(KeyStoreSpi, Certificate) = %q, %v", q, ok)
	}
}
