// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package buildinit

import "testing"

// A member type's holder slot is a D identifier: FdLibm.RemPio2's two_over_pi is FdLibm_RemPio2_two_over_pi, not the
// dotted name the whole-library compile once had to rewrite.
func TestSlotNameIsAnIdentifier(t *testing.T) {
	if got := SlotName("FdLibm.RemPio2", "two_over_pi"); got != "FdLibm_RemPio2_two_over_pi" {
		t.Fatalf("SlotName: %q", got)
	}
	if got := SlotName("OptionalInt", "EMPTY"); got != "OptionalInt_EMPTY" {
		t.Fatalf("SlotName: %q", got)
	}
}
