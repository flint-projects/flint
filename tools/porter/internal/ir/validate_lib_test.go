// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import "testing"

// G9 (V11) in the whole-library compile's argument check: R23's Any is a struct, so no array converts to it, nor an
// array of class references to Any[] (X509CertSelector passing a byte[] where Java's parameter is Object).
func TestLibraryModeAnyArrayTargets(t *testing.T) {
	for _, c := range []struct {
		arg, param string
		want       bool
	}{
		{"[B", "Ljava/lang/Object;", true},
		{"[Ljava/lang/String;", "[Ljava/lang/Object;", true},
		{"[[Ljava/lang/String;", "[[Ljava/lang/Object;", true},
		{"[Ljava/lang/Object;", "[Ljava/lang/Object;", false},
		{"[I", "[I", false},
		{"[Ljava/lang/String;", "[Ljava/lang/String;", false},
		{"[I", "[Ljava/lang/Object;", false},
	} {
		if got := anyArrayTarget(c.arg, c.param); got != c.want {
			t.Errorf("anyArrayTarget(%s, %s) = %v", c.arg, c.param, got)
		}
	}
}
