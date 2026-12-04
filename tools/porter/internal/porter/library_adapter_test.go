// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"strings"
	"testing"

	"flint/tools/porter/internal/ir"
)

// Round 2's analysis rules on the combined tree: Object_ instances under static if, and R3's interface adapters.

func objectCast(sig string) *ir.Node {
	return &ir.Node{K: "DynCast", T: "Ljava/lang/Object;", DType: "Object_",
		X: &ir.Node{K: "Conv", Implicit: true, X: &ir.Node{K: "Local", T: sig}}}
}

func TestObjectConditionCoversLambdaClassBodies(t *testing.T) {
	// a type variable's value converted to the root class compiles for a class or interface argument only (R23): a
	// String, an array or a Throwable instance takes the stub; a lambda's class declared in the body counts too
	lambda := &ir.Node{K: "Type", Members: []*ir.Node{{K: "Method", Body: &ir.Node{K: "Block",
		Stmts: []*ir.Node{{K: "Return", X: objectCast("TK;")}}}}}}
	body := &ir.Node{K: "Block", Stmts: []*ir.Node{{K: "ExprStmt", X: objectCast("TE;")},
		{K: "LocalClass", Decl: lambda}, {K: "ExprStmt", X: objectCast("TE;")}}}
	got := objectCondition(body)
	want := "(is(E : Object_) || is(E == interface)) && (is(K : Object_) || is(K == interface))"
	if got != want {
		t.Fatalf("condition %q, want %q", got, want)
	}
	if c := objectCondition(&ir.Node{K: "Block", Stmts: []*ir.Node{{K: "ExprStmt",
		X: objectCast("Ljava/util/List;")}}}); c != "" {
		t.Fatalf("an interface's cast needs no condition: %q", c)
	}
}

func TestObjectConditionPrintsTheStubInOtherInstances(t *testing.T) {
	m := &ir.Node{K: "Method", Element: "java.util.AbstractCollection#contains(Object)",
		Facts: map[string]string{objectIfFact: "is(E : Object_) || is(E == interface)"},
		Body:  &ir.Node{K: "Block"}}
	text := (&Printer{}).functionBody(m, nil)
	for _, want := range []string{"    static if (is(E : Object_) || is(E == interface))\n    {\n    }\n    else\n",
		`throw compilerStub("CL55: a type argument with no D conversion to Object_`} {
		if !strings.Contains(text, want) {
			t.Fatalf("missing %q in\n%s", want, text)
		}
	}
}

func TestInterfaceAdapterRules(t *testing.T) {
	// an adapter for default methods (R3) or a redeclared Object method D doesn't take from the base class
	equals := &ir.Node{K: "Method", Name: "equals", Params: []*ir.Node{{K: "Param", Type: "Ljava/lang/Object;"}}}
	compare := &ir.Node{K: "Method", Name: "compare", Params: []*ir.Node{{K: "Param"}, {K: "Param"}}}
	reversed := &ir.Node{K: "Method", Name: "reversed", Mods: []string{"default"}}
	staticEquals := &ir.Node{K: "Method", Name: "equals", Mods: []string{"static"},
		Params: []*ir.Node{{K: "Param", Type: "Ljava/lang/Object;"}}}
	if !needsAdapter(&ir.Node{Members: []*ir.Node{compare, reversed}}) {
		t.Fatal("a default method needs the adapter")
	}
	if !needsAdapter(&ir.Node{Members: []*ir.Node{compare, equals}}) || !objectMethod(equals) {
		t.Fatal("a redeclared equals(Object) needs the adapter's forwarder")
	}
	if needsAdapter(&ir.Node{Members: []*ir.Node{compare, staticEquals}}) {
		t.Fatal("a static equals is no Object method")
	}
	// printed Defaults: a stub default body is still in the mixin, a refused one isn't declared
	if !printsDefaults(&ir.Node{Members: []*ir.Node{{K: "Method", Mods: []string{"default"},
		Body: &ir.Node{K: "Block", Kind: "stub"}}}}) {
		t.Fatal("a stub default body is printed in Defaults")
	}
	if printsDefaults(&ir.Node{Members: []*ir.Node{{K: "Refused", Mods: []string{"default"}}}}) {
		t.Fatal("a refused default isn't printed")
	}
}
