// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import "testing"

// TestGenericSignatures: the signatures B43 spells through R27, and the spelling refusals that stay B7s.
func TestGenericSignatures(t *testing.T) {
	for sig, want := range map[string]bool{"TE;": true, "[TE;": true, "Ljava/util/List<TE;>;": true,
		"Ljava/lang/String;": false, "I": false, "[Ljava/lang/Object;": false} {
		if genericSig(sig) != want {
			t.Error(sig)
		}
	}
	for why, want := range map[string]bool{"type variable K": true, "raw generic type java.util.List": true,
		"unbounded wildcard": true, "type java.util.ListIterator is not mapped to a D symbol": false} {
		if genericRefusal(why) != want {
			t.Error(why)
		}
	}
}
