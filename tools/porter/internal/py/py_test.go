// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package py

import (
	"reflect"
	"strings"
	"testing"
)

// Each expectation is what CPython 3.12 prints for the same call.

func TestWhitespaceAndLines(t *testing.T) {
	if got := Fields("a\x1cb\u00a0c\u200bd\u2028e"); !reflect.DeepEqual(got, []string{"a", "b", "c\u200bd", "e"}) {
		t.Errorf("%q", got) // 'a\x1cb\xa0c\u200bd\u2028e'.split()
	}
	if got := Strip("\x0b\x1f x \u0085"); got != "x" {
		t.Errorf("%q", got)
	}
	if got := SplitLines("a\r\nb\rc\x0cd\u2029e\n", false); !reflect.DeepEqual(got, []string{"a", "b", "c", "d", "e"}) {
		t.Errorf("%q", got)
	}
	if got := SplitLines("a\r\nb", true); !reflect.DeepEqual(got, []string{"a\r\n", "b"}) {
		t.Errorf("%q", got)
	}
	if Len("é—x") != 3 || Head("é—x", 2) != "é—" || Tail("é—x", 2) != "—x" {
		t.Error("code points")
	}
}

func TestPythonRegexClasses(t *testing.T) {
	if got := Re(`\s+`).ReplaceAllString("a\u00a0\x1c b", " "); got != "a b" {
		t.Errorf("%q", got)
	}
	if !Full(`[\w.]+`).MatchString("café.x_1") || Full(`\w+`).MatchString("a-b") {
		t.Error(`\w`)
	}
	if !ContainsWord("x List y", "List") || ContainsWord("xList", "List") || ContainsWord("Listé", "List") {
		t.Error(`\b`)
	}
}

func TestDumpsMatchesPythonJSON(t *testing.T) {
	d := NewDict().Set("b", 1).Set("a", NewDict()).Set("c", []any{"é\n", true, nil}).Set("e", []any{})
	want := "{\n \"b\": 1,\n \"a\": {},\n \"c\": [\n  \"\\u00e9\\n\",\n  true,\n  null\n ],\n \"e\": []\n}"
	if got := Dumps(d, 1, false, false); got != want {
		t.Errorf("%s", got)
	}
	if got := Dumps(d, 1, true, false); !strings.HasPrefix(got, "{\n \"a\":") {
		t.Errorf("%s", got)
	}
	if got := Dumps(NewDict().Set("s", "\U0001F600"), -1, false, true); got != "{\"s\":\"\\ud83d\\ude00\"}" {
		t.Errorf("%s", got)
	}
}

func TestMostCommonKeepsInsertionOrderForTies(t *testing.T) {
	c := NewCounter()
	for _, k := range []string{"x", "y", "z", "y", "z"} {
		c.Add(k, 1)
	}
	if got := c.MostCommon(2).Keys(); !reflect.DeepEqual(got, []string{"y", "z"}) {
		t.Error(got)
	}
}
