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
