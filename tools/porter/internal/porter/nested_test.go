// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"strings"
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

// The manifest spells a supertype as the source does (`Reader`, `Collection<E>`); the walk resolves it from the
// declaring type, so a protected field of a hand-written base is found (CharArrayReader's `lock`), and a field a
// batch supertype declares maps through its batch row.
func TestSupertypesResolveSourceNames(t *testing.T) {
	types := map[string]*TypeEntry{
		"java.io.Reader": {"jdk", "1", manifestType("java.io.Reader", "class", "java.io", nil,
			Member{Kind: "field", Name: "lock", Signature: sp("lock"), Visibility: sp("protected"), Type: sp("Object")})},
		"java.io.CharArrayReader": {"jdk", "1", manifestType("java.io.CharArrayReader", "class", "java.io",
			[]string{"Reader"})},
		"java.io.Base": {"jdk", "1", manifestType("java.io.Base", "class", "java.io", nil,
			Member{Kind: "field", Name: "count", Signature: sp("count"), Visibility: sp("protected"), Type: sp("int")})},
		"java.io.Derived": {"jdk", "1", manifestType("java.io.Derived", "class", "java.io", []string{"Base<T>"})},
	}
	rows := map[string]*Row{
		"java.io.Reader":      row("flint.java.io.reader.Reader"),
		"java.io.Reader#lock": row("flint.java.io.reader.Reader.lock"),
	}
	u := classifiedUniverse(types, rows)
	u.Bodies = &BodyTranslator{batch: map[string]*Row{"java.io.Base#count": row("flint.java.io.base.Base.count")}}
	env := func(typeID string) *typeEnv {
		scope := &Scope{U: u, Package: "java.io", Used: newUsed(), TypeVariables: map[string]bool{}}
		return &typeEnv{u: u, ctx: &context{typeID: typeID, decl: &TypeDecl{}, scope: scope, u: u}}
	}
	if got := env("java.io.CharArrayReader").supertypes("java.io.CharArrayReader", false); len(got) != 2 ||
		got[1] != "java.io.Reader" {
		t.Fatal(got)
	}
	v, err := env("java.io.CharArrayReader").inheritedField("lock")
	if err != nil || v.D != "lock" || v.Owner != "java.io.Reader" || !v.Inherited {
		t.Fatal(v, err)
	}
	v, err = env("java.io.Derived").inheritedField("count")
	if err != nil || v.D != "count" || v.Owner != "java.io.Base" {
		t.Fatal(v, err)
	}
	if _, err := env("java.io.Derived").inheritedField("missing"); err == nil {
		t.Error("an undeclared field resolved")
	}
}

// R20: an enum's method is a same-module free function called by UFCS, so its row maps the callee by its own name
// and imports it; other adapting rules still refuse (R11 here).
func TestR20EnumMethodsAreCallees(t *testing.T) {
	types := map[string]*TypeEntry{
		"java.util.concurrent.TimeUnit": {"jdk", "1", manifestType("java.util.concurrent.TimeUnit", "enum",
			"java.util.concurrent", nil)},
	}
	adapted := func(d, rule string) *Row {
		r := row(d)
		r.Status, r.Rules = "adapted", []string{rule}
		return r
	}
	rows := map[string]*Row{
		"java.util.concurrent.TimeUnit":                row("flint.java.util.concurrent.TimeUnit"),
		"java.util.concurrent.TimeUnit#toNanos(long)":  adapted("flint.java.util.concurrent.toNanos", "R20"),
		"java.util.concurrent.TimeUnit#equals(Object)": adapted("flint.java.util.concurrent.equals", "R11"),
	}
	u := classifiedUniverse(types, rows)
	scope := &Scope{U: u, Package: "java.util.concurrent", Used: newUsed(), TypeVariables: map[string]bool{}}
	env := &typeEnv{u: u, ctx: &context{typeID: "java.util.concurrent.Semaphore", decl: &TypeDecl{}, scope: scope, u: u}}
	entry := u.Types["java.util.concurrent.TimeUnit"]
	if d, err := env.mapped(entry, "java.util.concurrent.TimeUnit#toNanos(long)"); err != nil || d != "toNanos" ||
		scope.Used.M["toNanos"] != "flint.java.util.concurrent.toNanos" {
		t.Error(d, err, scope.Used.M)
	}
	if _, err := env.mapped(entry, "java.util.concurrent.TimeUnit#equals(Object)"); err == nil ||
		!strings.Contains(err.Error(), "callee adapted by R11") {
		t.Error(err)
	}
}
