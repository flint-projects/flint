// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import "testing"

// ADR-038 decision 2 (R5 and R23 for compiled code): boxing and unboxing are Java's own calls, which the calls pass
// resolves to the compiled classes and whose receiver check throws NullPointerException for null.
func TestLibraryBoxingIsJavasCalls(t *testing.T) {
	x := &Node{K: "Local", T: "I", Local: "L1"}
	box := boxCall(&Node{K: "Conv", Kind: "box", T: "Ljava/lang/Integer;"}, x, "Ljava/lang/Integer;")
	if box.K != "Call" || box.Sym != "M:java.lang.Integer.valueOf(I)Ljava/lang/Integer;" || len(box.Args) != 1 {
		t.Fatalf("box: %+v", box)
	}
	y := &Node{K: "Local", T: "Ljava/lang/Character;", Local: "L2"}
	unbox := unboxCall(&Node{K: "Conv", Kind: "unbox", T: "C"}, y, "C")
	if unbox.K != "Call" || unbox.Sym != "M:java.lang.Character.charValue()C" || unbox.Recv != y {
		t.Fatalf("unbox: %+v", unbox)
	}
	if r := boxCall(&Node{K: "Conv"}, &Node{K: "Local", T: "J"}, "Ljava/lang/Integer;"); r.K != "Refused" {
		t.Fatalf("boxing a long to Integer: %+v", r)
	}
}
