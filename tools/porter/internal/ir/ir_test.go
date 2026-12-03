// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"bytes"
	"os"
	"path/filepath"
	"reflect"
	"runtime"
	"strings"
	"testing"
)

// goldenRoot is tools/porter/testdata/ir.
func goldenRoot(t *testing.T) string {
	_, file, _, _ := runtime.Caller(0)
	return filepath.Join(filepath.Dir(file), "..", "..", "testdata", "ir")
}

// loadCase loads a golden case's jtree files.
func loadCase(t *testing.T, name string) *Corpus {
	t.Helper()
	inputs, err := ReadJTreeDir(filepath.Join(goldenRoot(t), "cases", name, "jtree"))
	if err != nil {
		t.Fatal(err)
	}
	c, err := Load(inputs)
	if err != nil {
		t.Fatal(err)
	}
	c.Header.Passes = []PassStamp{{Name: LoadName, Version: LoadPass.Version}}
	return c
}

// TestGolden runs the golden runner over tools/porter/testdata/ir; FLINT_IR_UPDATE=1 rewrites the expected files.
func TestGolden(t *testing.T) {
	update := os.Getenv("FLINT_IR_UPDATE") == "1"
	results, err := RunGolden(goldenRoot(t), Default(), update)
	if err != nil {
		t.Fatal(err)
	}
	if len(results) < 3 {
		t.Fatalf("want the node set and at least two seed cases, got %d results", len(results))
	}
	for _, r := range results {
		for _, d := range r.Diffs {
			t.Errorf("%s: %s (FLINT_IR_UPDATE=1 go test ./internal/ir rewrites the goldens for review)", r.Case, d)
		}
	}
}

// TestRoundTrip reads every golden dump and writes it again: the bytes must not change, and the decoded corpus
// must equal what the loader builds.
func TestRoundTrip(t *testing.T) {
	for _, name := range []string{"sample", "forms"} {
		dir := filepath.Join(goldenRoot(t), "cases", name, "ir", "00-load")
		c, err := ReadDir(dir)
		if err != nil {
			t.Fatal(err)
		}
		out := t.TempDir()
		if err := WriteDir(c, out); err != nil {
			t.Fatal(err)
		}
		if diffs, err := compareTrees(dir, out); err != nil || len(diffs) > 0 {
			t.Fatalf("%s: %v %v", name, err, diffs)
		}
		loaded := loadCase(t, name)
		if !reflect.DeepEqual(normalize(loaded), normalize(c)) {
			t.Fatalf("%s: the decoded corpus differs from the loaded one", name)
		}
		if ps := Verify(c); len(ps) > 0 {
			t.Fatalf("%s: %s", name, ps)
		}
	}
}

// normalize re-encodes a corpus so empty and nil lists compare equal.
func normalize(c *Corpus) [][]byte {
	var out [][]byte
	for _, v := range []any{&c.Header, &c.World} {
		b, _ := Marshal(v)
		out = append(out, b)
	}
	for _, u := range c.Units {
		b, _ := Marshal(u)
		out = append(out, b)
	}
	return out
}

func TestCanonicalForm(t *testing.T) {
	n := &Node{K: "Lit", T: "Ljava/lang/String;", C: StringConst("a\"b\\\né\U0001F600"), P: []int{1, 2},
		Facts: map[string]string{"z": "1", "a": "\x01<>&"}}
	got, err := Marshal(n)
	if err != nil {
		t.Fatal(err)
	}
	want := `{"c":"s:61 22 62 5c a e9 d83d de00","facts":{"a":"\u0001<>&","z":"1"},"k":"Lit","p":[1,2],` +
		`"t":"Ljava/lang/String;"}` + "\n"
	if string(got) != want {
		t.Fatalf("got  %s\nwant %s", got, want)
	}
	var back Node
	if err := Unmarshal(got, &back); err != nil || !reflect.DeepEqual(&back, n) {
		t.Fatalf("%v %+v", err, back)
	}
	unit := &Unit{Schema: Schema, Name: "a.B", Source: "a/B.java", Decls: []*Node{{K: "Type", Members: []*Node{
		{K: "Field"}, {K: "Method"}}}}}
	got, _ = Marshal(unit)
	want = "{\"decls\":[\n{\"k\":\"Type\",\"members\":[\n{\"k\":\"Field\"},\n{\"k\":\"Method\"}\n]}\n]," +
		"\"schema\":\"flint.fir/1\",\"source\":\"a/B.java\",\"unit\":\"a.B\"}\n"
	if string(got) != want {
		t.Fatalf("got  %q\nwant %q", got, want)
	}
	if _, err := Marshal(&Node{K: "Lit", T: "\xff"}); err == nil {
		t.Fatal("invalid UTF-8 was written")
	}
}

func TestUnmarshalRejectsNonCanonical(t *testing.T) {
	for _, bad := range []string{
		`{"t":"I","k":"Lit"}` + "\n",          // keys out of order
		`{"k":"Lit", "t":"I"}` + "\n",         // whitespace
		`{"implicit":false,"k":"Lit"}` + "\n", // a default written
		`{"k":"Lit","t":"I","zz":1}` + "\n",   // an unknown field
		"{\"k\":\"Lit\",\"t\":\"\\u0049\"}\n", // an escape canonical form doesn't use
		`{"k":"Lit","t":"I"}`,                 // no final newline
		`{"K":"Lit"}` + "\n",                  // a key in another case
		`{"k":"Lit","p":[1.0,2]}` + "\n",      // a fraction
	} {
		var n Node
		if err := Unmarshal([]byte(bad), &n); err == nil {
			t.Errorf("accepted %q", bad)
		}
	}
}

func TestSignatures(t *testing.T) {
	binary := map[string]string{"sample.Sample.Inner": "sample.Sample$Inner"}
	var seen []string
	tt := typeText{binary: func(c string) string {
		if b, ok := binary[c]; ok {
			return b
		}
		return c
	}, seen: func(b string) { seen = append(seen, b) }}
	for _, c := range [][2]string{
		{"int", "I"}, {"void", "V"}, {"int[][]", "[[I"}, {"E", "TE;"}, {"E[]", "[TE;"},
		{"java.lang.String", "Ljava/lang/String;"},
		{"java.util.List<java.lang.String>", "Ljava/util/List<Ljava/lang/String;>;"},
		{"java.util.Map<K,V>.Entry<K,V>", "Ljava/util/Map<TK;TV;>.Entry<TK;TV;>;"},
		{"java.util.List<? extends java.lang.Number>", "Ljava/util/List<+Ljava/lang/Number;>;"},
		{"java.util.List<? super T>", "Ljava/util/List<-TT;>;"},
		{"java.util.List<?>", "Ljava/util/List<*>;"},
		{"sample.Sample.Inner", "Lsample/Sample$Inner;"},
		{"java.lang.Object&java.lang.Comparable<T>", "&Ljava/lang/Object;&Ljava/lang/Comparable<TT;>;"},
		{"java.lang.IllegalStateException|java.lang.ClassCastException",
			"|Ljava/lang/IllegalStateException;|Ljava/lang/ClassCastException;"},
		{"sample.Sample<capture extends java.lang.Comparable<capture>>",
			"Lsample/Sample<!+Ljava/lang/Comparable<!*>;>;"},
		{"null", "N"}, {"<nulltype>", "N"},
	} {
		got, err := tt.sig(c[0])
		if err != nil || got != c[1] {
			t.Errorf("sig(%q) = %q, %v; want %q", c[0], got, err, c[1])
		}
	}
	for _, bad := range []string{"<error>", "java.util.List<java.lang.String", "int int"} {
		if _, err := tt.sig(bad); err == nil {
			t.Errorf("sig(%q) accepted", bad)
		}
	}
	if got := Classes("Ljava/util/Map<TK;Ljava/util/List<Ljava/lang/String;>;>.Entry<TK;TV;>;"); strings.Join(got, " ") !=
		"java.util.Map java.util.List java.lang.String java.util.Map$Entry" {
		t.Errorf("Classes: %v", got)
	}
	for _, c := range [][2]string{{"Ljava/util/List<TE;>;", "Ljava/util/List;"}, {"[TE;", "[Ljava/lang/Comparable;"},
		{"TT;", "Ljava/lang/Object;"}, {"Lsample/Sample<TE;>.Inner;", "Lsample/Sample$Inner;"}, {"[[I", "[[I"}} {
		if got := Erase(c[0], map[string]string{"E": "Ljava/lang/Comparable<TE;>;"}); got != c[1] {
			t.Errorf("Erase(%q) = %q, want %q", c[0], got, c[1])
		}
	}
}

// find is the first node of a kind under a member of a unit's top-level type, in pre-order.
func find(t *testing.T, c *Corpus, unit, member, kind string, match func(*Node) bool) *Node {
	t.Helper()
	var found *Node
	for _, m := range c.Unit(unit).Decls[0].Members {
		if m.Name != member {
			continue
		}
		Walk(m, "", func(_ string, n *Node) bool {
			if found == nil && n.K == kind && (match == nil || match(n)) {
				found = n
			}
			return found == nil
		})
	}
	if found == nil {
		t.Fatalf("no %s in %s.%s", kind, unit, member)
	}
	return found
}

func TestLoadSample(t *testing.T) {
	c := loadCase(t, "sample")
	if ps := Verify(c); len(ps) > 0 {
		t.Fatal(ps)
	}
	// javac's chosen overloads and conversions
	call := find(t, c, "sample.Sample", "calls", "Call", func(n *Node) bool { return strings.Contains(n.Sym, "max(JJ)") })
	if arg := call.Args[1]; arg.K != "Conv" || arg.Kind != "widen" || arg.X.K != "Conv" || arg.X.Kind != "unbox" {
		t.Errorf("max(a, boxed): want widen(unbox(boxed)), got %+v", arg)
	}
	varargs := find(t, c, "sample.Sample", "calls", "Call", func(n *Node) bool { return n.Varargs })
	if len(varargs.Args) != 3 || varargs.Sym != "M:sample.Sample.sum([I)I" {
		t.Errorf("sum(1, 2, 3): %+v", varargs)
	}
	one := find(t, c, "sample.Sample", "calls", "Call", func(n *Node) bool { return strings.Contains(n.Sym, ".one(") })
	if strings.Join(one.Inferred, " ") != "T=Ljava/lang/String;" {
		t.Errorf("one(\"x\"): inferred %v", one.Inferred)
	}
	concat := find(t, c, "sample.Sample", "calls", "Concat", nil)
	if len(concat.Args) != 3 || concat.Args[1].K != "Conv" || concat.Args[1].Kind != "string" {
		t.Errorf("\"n=\" + c + boxed: %+v", concat)
	}
	compound := find(t, c, "sample.Sample", "calls", "CompoundAssign", nil)
	if strings.Join(compound.Conv, " ") != "widen:I narrow:C" {
		t.Errorf("h += 1: conv %v", compound.Conv)
	}
	if super := find(t, c, "sample.Sample", "calls", "Call", func(n *Node) bool { return n.Dispatch == "super" }); super.Recv == nil ||
		super.Recv.K != "This" || super.Recv.T != "Lsample/Base;" {
		t.Errorf("super.hook(): %+v", super)
	}
	// a constant chain javac folded keeps its operands, with javac's value (B4: operators folds literals alone)
	if name := find(t, c, "sample.Sample", "NAME", "Field", nil); name.C != "s:73 31 36 63" || name.Init.K != "Concat" ||
		name.Init.C != "s:73 31 36 63" || len(name.Init.Args) != 3 {
		t.Errorf("NAME: %+v", name)
	}
	// captures: the lambda's from its method, the anonymous class's through K0, outer fields at depth 1
	lambda := find(t, c, "sample.Sample", "lambdas", "Lambda", nil)
	base := find(t, c, "sample.Sample", "lambdas", "Var", func(n *Node) bool { return n.Name == "base" })
	if len(lambda.Captures) != 1 || lambda.Captures[0] != base.Local {
		t.Errorf("lambda captures %v, base is %s", lambda.Captures, base.Local)
	}
	anon := find(t, c, "sample.Sample", "lambdas", "Type", nil)
	if anon.Nesting != "anonymous" || len(anon.Captures) != 1 || anon.Captures[0] != base.Local {
		t.Errorf("anonymous class: %+v", anon)
	}
	k0 := find(t, c, "sample.Sample", "lambdas", "Local", func(n *Node) bool { return n.Local == "K0" })
	if k0.T != "I" {
		t.Errorf("K0: %+v", k0)
	}
	outer := find(t, c, "sample.Sample", "lambdas", "This", func(n *Node) bool { return n.Depth == 1 })
	if outer.T != "Lsample/Sample<TE;>;" {
		t.Errorf("Sample.this from the anonymous class: %+v", outer)
	}
	// locals: L0 is this in an instance method, then the parameters
	casts := find(t, c, "sample.Sample", "casts", "Method", nil)
	if casts.Params[0].Local != "L1" || casts.Params[1].Local != "L2" {
		t.Errorf("casts params: %s %s", casts.Params[0].Local, casts.Params[1].Local)
	}
	max := find(t, c, "sample.Sample", "max", "Method", nil)
	if max.Params[0].Local != "L0" {
		t.Errorf("static max: first param %s", max.Params[0].Local)
	}
	if inner := c.Unit("sample.Sample").Decls[0].Members; inner[len(inner)-1].Nesting != "inner" ||
		inner[len(inner)-1].Sym != "T:sample.Sample$Inner" {
		t.Errorf("Inner: %+v", inner[len(inner)-1])
	}
}

func TestLoadForms(t *testing.T) {
	c := loadCase(t, "forms")
	if ps := Verify(c); len(ps) > 0 {
		t.Fatal(ps)
	}
	if strings.Join(c.Header.Units, " ") != "forms.Color forms.Forms forms.Point forms.Shape" {
		t.Errorf("units %v", c.Header.Units)
	}
	for name, want := range map[string]string{"HALF": "d:4602678819172646912", "THIRD": "f:1051372203",
		"SIGMA": "931", "GREEK": "s:3b1 3b2"} {
		if f := find(t, c, "forms.Forms", name, "Field", nil); f.C != want {
			t.Errorf("%s: constant %q, want %q", name, f.C, want)
		}
	}
	if s := find(t, c, "forms.Forms", "kind", "Switch", nil); s.Kind != "string" {
		t.Errorf("switch (s): %s", s.Kind)
	}
	if s := find(t, c, "forms.Forms", "kind", "Switch", func(n *Node) bool { return n.Kind != "string" }); s.Kind != "enum" {
		t.Errorf("switch (color): %s", s.Kind)
	}
	catch := find(t, c, "forms.Forms", "guarded", "Catch", nil)
	if len(catch.Types) != 2 || catch.Types[1] != "Ljava/lang/ClassCastException;" {
		t.Errorf("multi-catch: %v", catch.Types)
	}
	loop := find(t, c, "forms.Forms", "find", "For", func(n *Node) bool { return len(n.Inits) == 2 })
	if loop.Inits[0].Local == loop.Inits[1].Local {
		t.Errorf("for (int r = 0, c = 0): one local for both: %s", loop.Inits[0].Local)
	}
	if l := find(t, c, "forms.Forms", "area", "ArrayLen", nil); l.X == nil || l.X.K != "GetField" {
		t.Errorf("cells.length: %+v", l)
	}
	if e := c.Unit("forms.Color").Decls[0].Members[0]; e.K != "EnumConstant" || e.Init.K != "New" {
		t.Errorf("RED: %+v", e)
	}
}

func TestLoadRejectsUncleanUnits(t *testing.T) {
	in, err := NewJTreeInput("a/A.java.jtree.json", []byte(`{"schema":"flint.jtree/1","source":"a/A.java",`+
		`"errors":1,"types":[]}`))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := Load([]JTreeInput{in}); err == nil || !strings.Contains(err.Error(), "javac reported errors") {
		t.Fatalf("%v", err)
	}
}

// TestLoadRefuses: a form the loader has no node for becomes data, not a failure.
func TestLoadRefuses(t *testing.T) {
	unit := `{"schema":"flint.jtree/1","source":"a/A.java","package":"a","types":[{"k":"class","name":"a.A",` +
		`"binary":"a/A","nesting":"top_level","line":1,"p":[0,40],"super":"java.lang.Object","members":[` +
		`{"k":"method","name":"m","line":2,"p":[10,39],"flags":["static"],"desc":"()V","ret":"void",` +
		`"body":{"k":"block","p":[20,39],"stmts":[{"k":"expr","p":[22,30],"x":{"k":"error","p":[22,29],"t":"int"}}]}}]}]}`
	in, err := NewJTreeInput("a/A.java.jtree.json", []byte(unit))
	if err != nil {
		t.Fatal(err)
	}
	c, err := Load([]JTreeInput{in})
	if err != nil {
		t.Fatal(err)
	}
	c.Header.Passes = []PassStamp{{Name: LoadName, Version: 1}}
	if ps := Verify(c); len(ps) > 0 {
		t.Fatal(ps)
	}
	r := find(t, c, "a.A", "m", "Refused", nil)
	if r.Form != "jtree expression error" {
		t.Fatalf("%+v", r)
	}
}

func TestKindsTable(t *testing.T) {
	for _, k := range Kinds {
		if k.Category == Expr && (k.Required[0] != "t" || k.Optional[0] != "c") {
			t.Errorf("%s: an expression requires t and allows c", k.Kind)
		}
		for _, s := range k.Stages {
			if !strings.ContainsRune("JLO", s) {
				t.Errorf("%s: stage %c", k.Kind, s)
			}
		}
	}
	data, err := KindsJSON()
	if err != nil {
		t.Fatal(err)
	}
	var back KindsDoc
	if err := Unmarshal(data, &back); err != nil || len(back.Kinds) != len(Kinds) {
		t.Fatalf("%v", err)
	}
	if !bytes.Contains(data, []byte(`"kind":"Call"`)) {
		t.Fatal("no Call kind")
	}
}
