// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"testing"

	"flint/tools/porter/internal/body"
)

// classifiedUniverse is a fake universe whose rows a classifier serves (u.Row), for the body translator's lookups.
func classifiedUniverse(types map[string]*TypeEntry, rows map[string]*Row) *Universe {
	u := newFakeUniverse(types, rows, map[string]*Plan{})
	u.Pins = map[pinKey]*Pin{{"jdk", "1"}: {Project: "jdk", Version: "1", Repo: sp("framework")}}
	u.Classifiers["framework"] = NewClassifier(u.RowOrder, rows)
	return u
}

func TestNestedEnumConstantsResolveThroughTheOuterType(t *testing.T) {
	types := map[string]*TypeEntry{
		"java.util.Locale": {"jdk", "1", manifestType("java.util.Locale", "class", "java.util", nil)},
		"java.util.Locale.Category": {"jdk", "1", manifestType("java.util.Locale.Category", "enum", "java.util", nil,
			Member{Kind: "constant", Name: "DISPLAY", Signature: sp("DISPLAY")},
			Member{Kind: "constant", Name: "FORMAT", Signature: sp("FORMAT")})},
	}
	rows := map[string]*Row{
		"java.util.Locale":                  row("flint.java.util.Locale"),
		"java.util.Locale.Category":         row("flint.java.util.Locale.Category"),
		"java.util.Locale.Category#FORMAT":  row("flint.java.util.Locale.Category.FORMAT"),
		"java.util.Locale.Category#DISPLAY": row("flint.java.util.Locale.Category.DISPLAY"),
	}
	u := classifiedUniverse(types, rows)
	scope := &Scope{U: u, Package: "java.text", Used: newUsed(), TypeVariables: map[string]bool{}}
	env := &typeEnv{u: u, ctx: &context{typeID: "java.text.Format", decl: &TypeDecl{}, scope: scope, u: u}}
	v, err := env.StaticField("java.util.Locale.Category", "FORMAT")
	if err != nil {
		t.Fatal(err)
	}
	if v.D != "Locale.Category.FORMAT" || !v.Final || !v.Static ||
		!v.Type.Is(body.JType{Kind: body.Ref, Name: "java.util.Locale.Category"}) {
		t.Errorf("%+v", v)
	}
	if got := scope.Used.M["Locale"]; got != "flint.java.util.Locale" || scope.Used.M["Category"] != "" {
		t.Error(scope.Used.M)
	}
	if d, err := DType("Locale.Category", false, &Scope{U: u, Package: "java.util", Used: newUsed(),
		TypeVariables: map[string]bool{}, Imports: map[string]string{}}, Rules{}, false, true); err != nil ||
		d != "Locale.Category" {
		t.Error(d, err)
	}
}
