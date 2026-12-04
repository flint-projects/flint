// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"path/filepath"
	"strings"
	"testing"

	"flint/tools/porter/internal/ir"
)

// TestAtomicSlotsLowering runs the volatile golden case with ir.AtomicSlots on (decision 4's ProcessSlot, waiting for
// the cap decision): a volatile reference's reads and writes lower to ProcessSlot's sequentially consistent
// getVolatile and setVolatile, as the volatile primitives' do to ProcessWord's get and set.
func TestAtomicSlotsLowering(t *testing.T) {
	saved := ir.AtomicSlots
	ir.AtomicSlots = true
	defer func() { ir.AtomicSlots = saved }()
	dir := "../../testdata/ir/cases/volatile"
	trees, err := ir.ReadJTreeDir(filepath.Join(dir, "jtree"))
	if err != nil {
		t.Fatal(err)
	}
	in, err := ir.ReadInputs(filepath.Join(dir, "inputs.json"))
	if err != nil {
		t.Fatal(err)
	}
	st := &ir.State{JTree: trees, API: filepath.Join(dir, "api"), Inputs: in}
	passes := []string{ir.LoadName, ir.WorldName, ir.SelectName, ir.PlaceName, ir.TypesName, ir.MembersName,
		ir.ConstantsName, ir.DesugarName, ir.ConvertName, ir.OperatorsName, ir.CallsName, ir.NullsName, ir.ArraysName,
		ir.ControlName, ir.OrderName, ir.PendingName, ir.AttrsName}
	if _, err := ir.Default().Run(st, ir.Options{Passes: passes, Initial: []string{"jtree"}, Verify: true}); err != nil {
		t.Fatal(err)
	}
	got := LoweredBodies(st.Corpus, &Printer{Root: "../../../.."})
	for _, want := range []string{
		"b46.Holder#<init>(Spi) nothrow @nogc\n    // port:translated b46.Holder#<init>(Spi): B3 B9 B46\n    spi_.setVolatile(s);\n",
		"    spi_.setVolatile(s);\n",
		"    return spi_.getVolatile() !is null;\n",
		"    return spi_.getVolatile();\n",
		"    readOnly.set(true);\n",
	} {
		if !strings.Contains(got, want) {
			t.Errorf("want %q in:\n%s", want, got)
		}
	}
}

// TestAdoptionNeedsTheOracle: under --ir-adopt, a body only the IR lowers that the oracle can't check is refused
// (oracle.json's adoption lists no noOracle reason yet), so the translator's refusal stands; a translated body without
// an oracle still lands with its reason, as before.
func TestAdoptionNeedsTheOracle(t *testing.T) {
	b := NewBodyTranslator("")
	b.IR = &IRComparison{results: map[string]*IRBodyResult{
		"p.T#ir()":    {Element: "p.T#ir()", Adopted: true},
		"p.T#trans()": {Element: "p.T#trans()"},
	}}
	if !b.fail("p.T#ir()", "no oracle: a parameter of type java.lang.String[]") {
		t.Error("an adopted body without an oracle must be refused (derive again)")
	}
	if why, refused := b.refused["p.T#ir()"]; !refused || !strings.HasPrefix(why, "IR-only body without an oracle: ") {
		t.Errorf("refusal %q", why)
	}
	if _, kept := b.NoOracle["p.T#ir()"]; kept {
		t.Error("an adopted body without an oracle must not land as noOracle")
	}
	if b.fail("p.T#trans()", "no oracle: a parameter of type java.lang.String[]") {
		t.Error("a translated body without an oracle lands as before")
	}
	if b.NoOracle["p.T#trans()"] == "" {
		t.Error("the translated body's noOracle reason is reported")
	}
	if !b.fail("p.T#ir()", "oracle: dmd: differs") || b.refused["p.T#ir()"] != "oracle: dmd: differs" {
		t.Error("a failing replay refuses any body")
	}
}

// TestGateAdoptsOnlyReplayedBodies: the gate's regeneration adopts a committed IR-only body only with its committed
// port:oracle replay, and never one its committed region doesn't carry as translated.
func TestGateAdoptsOnlyReplayedBodies(t *testing.T) {
	g := &Gate{IR: NewLazyIR("../../../..", "unused")}
	p := &Porter{U: &Universe{}}
	p.U.Bodies = NewBodyTranslator("")
	cmp := g.adoption(p, map[string]bool{"p.T#a()": true, "p.T#b()": true}, []string{"p.T#a()", "p.T#c()"})
	if !cmp.Adopt || !cmp.Land || cmp.Declare == nil {
		t.Fatal("the gate's comparison adopts with the IR's declaration facts")
	}
	for el, want := range map[string]bool{"p.T#a()": true, "p.T#b()": false, "p.T#c()": false} {
		if cmp.Allow(el) != want {
			t.Errorf("Allow(%s) = %v", el, !want)
		}
	}
	if cmp.corpus != nil {
		t.Error("the corpus loads only at the first body to adopt")
	}
}
