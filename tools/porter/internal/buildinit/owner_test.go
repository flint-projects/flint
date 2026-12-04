// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package buildinit

import "testing"

// A generic class owns its statics (their getters and holder slots) but has no value spelling.
func TestOwnersSpellAGenericClassAsOwnerOnly(t *testing.T) {
	n := &NamesFile{Types: map[string]string{"T:java.util.ArrayList": "", "T:java.util.Locale": "Locale"},
		Owners: map[string]string{"T:java.util.ArrayList": "ArrayList"}}
	if n.Type("T:java.util.ArrayList") != "" || ownerOf(n, "T:java.util.ArrayList") != "ArrayList" {
		t.Fatal("ArrayList: no value spelling, owner ArrayList")
	}
	if ownerOf(n, "T:java.util.Locale") != "Locale" {
		t.Fatal("Locale: its owner spelling is its type")
	}
}
