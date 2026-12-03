// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package ir

import (
	"reflect"
	"testing"
)

// TestElementSignatureIsThePortersRule: the members pass takes R27's element signatures as the porter does
// (basesig.go elementSignature): the base's type parameter where Java declares Object.
func TestElementSignatureIsThePortersRule(t *testing.T) {
	described := map[string]map[string][]DSig{"flint.java.util.vector.AbstractList!(Object)": {
		"contains": {{Returns: "bool", Params: []string{"Object o"}}},
		"toArray":  {{Returns: "Object[]"}},
	}}
	methods := described["flint.java.util.vector.AbstractList!(Object)"]
	element := elementBaseMethods([]string{"E"}, []string{"AbstractList!E"},
		[]string{"flint.java.util.vector.AbstractList!(Object)"}, methods, described)
	if r, p, ok := elementSignature(element["contains"], "E", "bool", []string{"Any o"}); !ok || r != "bool" ||
		!reflect.DeepEqual(p, []string{"E o"}) {
		t.Error(r, p, ok)
	}
	if r, _, ok := elementSignature(element["toArray"], "E", "Any[]", nil); !ok || r != "E[]" {
		t.Error(r, ok)
	}
	if _, _, ok := elementSignature(element["contains"], "E", "bool", []string{"E o"}); ok {
		t.Error("contains(E) already overrides")
	}
	if elementBaseMethods([]string{"E"}, []string{"AbstractList!String"},
		[]string{"flint.java.util.vector.AbstractList!(Object)"}, methods, described) != nil {
		t.Error("a base instantiated with another type")
	}
}
