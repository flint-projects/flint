// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import "testing"

// CL76: a capture's Java name and type are its declaration in the function, never a parameter of a lambda's class
// already lowered into the body (B50 numbers its constructor's parameters L0, L1, ...): TemporalAdjusters'
// dayOfWeekInMonth had its second lambda capture `ordinal` (L0) as the first lambda's `dowValue`.
func TestCaptureNamesSkipLoweredClasses(t *testing.T) {
	lowered := &Node{K: "Type", Members: []*Node{{K: "Method", Role: "ctor",
		Params: []*Node{{K: "Param", Local: "L0", Name: "dowValue", Type: "I"}}}}}
	m := &Node{K: "Method", Params: []*Node{{K: "Param", Local: "L0", Name: "ordinal", Type: "I"}},
		Body: &Node{K: "Block", Stmts: []*Node{{K: "LocalClass", Decl: lowered},
			{K: "Var", Local: "L2", Name: "dowValue", Type: "I"}}}}
	if got := declaredName(m, "L0"); got != "ordinal" {
		t.Fatalf("declaredName(L0) = %q", got)
	}
	if got := declaredType(m, "L0"); got != "I" {
		t.Fatalf("declaredType(L0) = %q", got)
	}
	if got := declaredName(m, "L2"); got != "dowValue" {
		t.Fatalf("declaredName(L2) = %q", got)
	}
}
