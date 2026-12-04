// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"

	"flint/tools/porter/internal/body"
	"flint/tools/porter/internal/ir"
)

// The translation-validation case (B9), language-neutral data under tools/porter/testdata/ir/tv/<case>/:
//
//	fir/      a stage-L flint.fir/1 corpus whose bodies are translated
//	oracle/   the bodies' Temurin goldens (flint.port-oracle/2, keyed by FIRDigest), recorded from their FIR types
//
// jdk-ints holds eight OpenJDK 21.0.13 bodies (Integer.compare, signum and reverseBytes, Long.hashCode and signum,
// Math.max, Boolean.compare, Character.isHighSurrogate) as the lowering writes them, in one fixture type, so that
// Temurin records the real JDK methods. FLINT_IR_UPDATE=1 records the goldens again.

const tvCaseRoot = "../../testdata/ir/tv"

func tvCompilers(t *testing.T) {
	for _, c := range Compilers {
		if _, err := exec.LookPath(c); err != nil {
			t.Skip("no " + c + " on PATH")
		}
	}
}

func apiCache() string {
	if cache := os.Getenv("FLINT_API_CACHE"); cache != "" {
		return cache
	}
	home, _ := os.UserHomeDir()
	return filepath.Join(home, ".flint", "cache", "api")
}

// tvCase loads a TV case and its goldens (recording them on Temurin with FLINT_IR_UPDATE=1).
func tvCase(t *testing.T, name string) (*ir.Corpus, map[string]*body.Golden) {
	dir := filepath.Join(tvCaseRoot, name)
	c, err := ir.ReadDir(filepath.Join(dir, "fir"))
	if err != nil {
		t.Fatal(err)
	}
	if p := ir.Verify(c); len(p) > 0 {
		t.Fatal(p)
	}
	bodies := IRBodies(c)
	if os.Getenv("FLINT_IR_UPDATE") != "" {
		cache := apiCache()
		if _, err := os.Stat(filepath.Join(cache, OracleJava, "bin", "java")); err != nil {
			t.Fatal("no pinned Temurin under " + cache)
		}
		_, why, err := RecordFIRGoldens(cache, filepath.Join(dir, "oracle"), t.TempDir(), bodies, func(m string) { t.Log(m) })
		if err != nil || len(why) > 0 {
			t.Fatal(err, why)
		}
	}
	return c, ReadFIRGoldens(filepath.Join(dir, "oracle"), bodies)
}

// The oracle samples a FIR body from its types: the element, the parameter and result types from their JVM
// signatures, and the body's own constants.
func TestIRBodiesSampleFromFIRTypes(t *testing.T) {
	c, goldens := tvCase(t, "jdk-ints")
	bodies := IRBodies(c)
	if len(bodies) != 8 {
		t.Fatalf("%d bodies", len(bodies))
	}
	byElement := map[string]*IRBody{}
	for _, b := range bodies {
		byElement[b.Element] = b
		if goldens[b.Element] == nil {
			t.Errorf("%s: no golden matches its FIR digest", b.Element)
		}
		if !b.Static || b.Ctor || b.Receiver {
			t.Errorf("%s: static %v ctor %v receiver %v", b.Element, b.Static, b.Ctor, b.Receiver)
		}
	}
	h := byElement["java.lang.Long#hashCode(long)"]
	if h == nil || h.TypeID != "java.lang.Long" || h.Name != "hashCode" || len(h.Params) != 1 ||
		!h.Params[0].Is(body.TLong) || !h.Returns.Is(body.TInt) {
		t.Fatalf("%+v", h)
	}
	if got := strings.Join(h.Literals["int"], " "); got != "31 32 33" {
		t.Errorf("Long.hashCode's literals: %q", got)
	}
	s := byElement["java.lang.Character#isHighSurrogate(char)"]
	if got := strings.Join(s.Literals["char"], " "); got != "55296" {
		t.Errorf("isHighSurrogate's char literals: %q", got)
	}
	// the inputs Temurin recorded are the ones sampled from the FIR types
	for _, b := range bodies {
		g := goldens[b.Element]
		if g == nil {
			continue
		}
		in := IRInputs(b, nil, nil)
		if len(in) != len(g.Cases) {
			t.Errorf("%s: %d inputs, %d cases", b.Element, len(in), len(g.Cases))
			continue
		}
		for i, c := range g.Cases {
			if strings.Join(c.Args, ",") != strings.Join(in[i], ",") {
				t.Errorf("%s: case %d recorded %v, sampled %v", b.Element, i, c.Args, in[i])
				break
			}
		}
	}
	for sig, want := range map[string]string{"I": "int", "[[J": "long[][]", "Ljava/lang/String;": "java.lang.String",
		"Ljava/util/Map$Entry;": "java.util.Map.Entry", "Ljava/util/List<Ljava/lang/String;>;": "java.util.List",
		"Lp/Outer<TT;>.Inner;": "p.Outer.Inner", "TT;": body.Unknown, "V": "void"} {
		if got := body.TypeOfSignature(sig).String(); got != want {
			t.Errorf("TypeOfSignature(%s) = %s, want %s", sig, got, want)
		}
	}
}

// The seeded optimizer passes: two that keep every body's meaning and one that breaks `<`.
func seededPasses() *ir.Registry {
	pass := func(name string, rewrite func(n *ir.Node)) *ir.Pass {
		return &ir.Pass{Name: name, Version: 1, Stage: ir.StageO, Needs: []string{"fir"}, Gives: []string{"fir"},
			Run: func(s *ir.State) error {
				for _, u := range s.Corpus.Units {
					for _, d := range u.Decls {
						ir.Walk(d, "", func(_ string, n *ir.Node) bool { rewrite(n); return true })
					}
				}
				return nil
			}}
	}
	commutative := map[string]bool{"|": true, "&": true, "^": true, "==": true}
	r, err := ir.NewRegistry(
		pass("seed-noop", func(*ir.Node) {}),
		// operands of a commutative integer operator swapped: side-effect free here, so meaning-preserving
		pass("seed-commute", func(n *ir.Node) {
			if n.K == "Binary" && commutative[n.Op] && (n.OpType == "I" || n.OpType == "J") {
				n.L, n.R = n.R, n.L
			}
		}),
		// the seeded bug: `<` becomes `<=`
		pass("seed-broken-lt", func(n *ir.Node) {
			if n.K == "Binary" && n.Op == "<" {
				n.Op = "<="
			}
		}),
		pass("seed-noop-2", func(*ir.Node) {}),
	)
	if err != nil {
		panic(err)
	}
	return r
}

// TV over the FIR case: green with --opt=none against itself and with the meaning-preserving passes; the seeded
// broken pass is caught on the two bodies that compare with `<`, and bisection names it.
func TestTVSeededBrokenPassIsCaughtAndBisected(t *testing.T) {
	tvCompilers(t)
	c, goldens := tvCase(t, "jdk-ints")
	root, _ := filepath.Abs("../../../..")
	f := &FIRTV{Corpus: c, Passes: seededPasses(), Printer: &Printer{Root: root}, Goldens: goldens}
	bodies, err := f.Prepare()
	if err != nil {
		t.Fatal(err)
	}
	if len(bodies) != 8 || len(f.Excluded) > 0 {
		t.Fatalf("%d bodies, excluded %v", len(bodies), f.Excluded)
	}
	run := func(passes ...string) *TVReport {
		r, err := RunTV(bodies, f.Build, TVOptions{Passes: passes, Scratch: t.TempDir(), Log: func(m string) { t.Log(m) }})
		if err != nil {
			t.Fatal(err)
		}
		t.Log(r.String())
		return r
	}
	if r := run(); !r.Green() || r.Replays != 8 || r.Records == 0 {
		t.Fatalf("--opt=none against itself: %s", r)
	}
	if r := run("seed-noop", "seed-commute", "seed-noop-2"); !r.Green() {
		t.Fatalf("meaning-preserving passes: %s", r)
	}
	passes := []string{"seed-noop", "seed-commute", "seed-broken-lt", "seed-noop-2"}
	r := run(passes...)
	if r.Green() {
		t.Fatal("the seeded broken pass is not caught")
	}
	want := map[string]bool{"java.lang.Integer#compare(int,int)": true, "java.lang.Character#isHighSurrogate(char)": true}
	for _, m := range r.Mismatches {
		if !want[m.Element] {
			t.Errorf("unexpected mismatch %+v", m)
		}
	}
	for el := range want {
		if r.FirstBad[el] != "seed-broken-lt" {
			t.Errorf("%s: bisected to %q", el, r.FirstBad[el])
		}
	}
	if len(r.FirstBad) != len(want) || r.Rebuilds > 2 {
		t.Errorf("first bad %v, %d rebuilds (at most log2(4) = 2)", r.FirstBad, r.Rebuilds)
	}
	// record mode alone catches it too: the opt tree observes another value where the base tree observed Java's
	found := false
	for _, m := range r.Mismatches {
		found = found || strings.HasPrefix(m.Why, "record of case")
	}
	if !found {
		t.Error("no record mismatch", r)
	}
}

func TestParseOpt(t *testing.T) {
	reg := []string{"O1", "O4"}
	for in, want := range map[string]string{"": "", "none": "", "all": "O1,O4", "O4": "O4"} {
		got, err := ParseOpt(in, reg)
		if err != nil || strings.Join(got, ",") != want {
			t.Errorf("ParseOpt(%q) = %v, %v", in, got, err)
		}
	}
	if _, err := ParseOpt("O9", reg); err == nil {
		t.Error("an unknown pass is refused")
	}
}

// O4 under translation validation (compiler-ir.md 4.4): three OpenJDK static bodies
// (Integer.rotateLeft, Integer.lowestOneBit, Math.abs) in a generic fixture type that opts
// in to the engine split. With --opt=O4 they move to the engine ErasedO4Erase, with the T-free field, and the
// replays and records, called through O4Erase!(Object), agree with the base tree on DMD and LDC.
func TestTVO4EngineSplitKeepsTheOracleResults(t *testing.T) {
	tvCompilers(t)
	c, goldens := tvCase(t, "o4-erase")
	root, _ := filepath.Abs("../../../..")
	passes, err := ir.NewRegistry(OptimizerPasses...)
	if err != nil {
		t.Fatal(err)
	}
	f := &FIRTV{Corpus: c, Passes: passes, Printer: &Printer{Root: root}, Goldens: goldens}
	bodies, err := f.Prepare()
	if err != nil {
		t.Fatal(err)
	}
	if len(bodies) != 3 || len(f.Excluded) > 0 || len(goldens) != 3 {
		t.Fatalf("%d bodies, %d goldens, excluded %v", len(bodies), len(goldens), f.Excluded)
	}
	opt, err := f.Build([]string{ir.O4Name})
	if err != nil {
		t.Fatal(err)
	}
	text := opt["flint_tv/o4erase.d"]
	if !strings.Contains(text, "class O4Erase(E) : ErasedO4Erase") ||
		!strings.Contains(text, "abstract class ErasedO4Erase") {
		t.Fatalf("the opt tree has no engine split:\n%s", text)
	}
	r, err := RunTV(bodies, f.Build, TVOptions{Passes: []string{ir.O4Name}, Scratch: t.TempDir(),
		Log: func(m string) { t.Log(m) }})
	if err != nil {
		t.Fatal(err)
	}
	t.Log(r.String())
	if !r.Green() || r.Replays != 3 || r.Records == 0 {
		t.Fatalf("--opt=O4: %s", r)
	}
}
