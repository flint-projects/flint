// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"testing"
)

const facadeJava = `package org.springframework.example;

public final class Facade {

    private final Spi spi;

    public Facade(Spi spi) { this.spi = spi; }

    public void reset() { spi.engineReset(); }

    public int size(int scale) { return spi.engineSize(scale); }
}
`

func TestProtectedMembersOfTheSamePackageGoThroughR28Forwarders(t *testing.T) {
	f := newSkeletonFixture(t)
	f.u.Root = repoRoot(t)
	f.u.Bodies = NewBodyTranslator(helperPath(t))
	ex := "org.springframework.example"
	f.u.Types[ex+".Spi"] = &TypeEntry{"example", "1", manifestType(ex+".Spi", "class", ex, nil,
		Member{Kind: "method", Name: "engineReset", Signature: sp("engineReset()"), Visibility: sp("protected"),
			Type: sp("void")},
		Member{Kind: "method", Name: "engineSize", Signature: sp("engineSize(int)"), Visibility: sp("protected"),
			Type: sp("int"), Parameters: []string{"int scale"}})}
	f.u.BySimple["Spi"] = []string{ex + ".Spi"}
	for r, d := range map[string]string{"Spi": "Spi", "Spi#engineReset()": "Spi.engineReset",
		"Spi#engineSize(int)": "Spi.engineSize", "Facade": "Facade"} {
		f.u.Rows[ex+"."+r] = row("flint.example." + d)
		f.u.RowOrder = append(f.u.RowOrder, ex+"."+r)
	}
	f.u.Pins = map[pinKey]*Pin{{"example", "1"}: {Project: "example", Version: "1", Repo: sp("framework")}}
	f.u.Classifiers["framework"] = NewClassifier(f.u.RowOrder, f.u.Rows)
	item := f.addJava(t, ex+".Facade", "class", "final class", facadeJava, nil)
	d, err := Derive(item, f.u, Facts{}, nil, true)
	if err != nil {
		t.Fatal(err)
	}
	contains(t, d.Text, "SpiAccess.engineReset(spi);")
	contains(t, d.Text, "return SpiAccess.engineSize(spi, scale);")
	contains(t, d.Text, "private abstract class SpiAccess : Spi\n{\n    @disable this();\n\n"+
		"    static void engineReset(Spi target)\n    {\n        target.engineReset();\n    }\n\n"+
		"    static int engineSize(Spi target, int a0)\n    {\n        return target.engineSize(a0);\n    }\n}")
}
