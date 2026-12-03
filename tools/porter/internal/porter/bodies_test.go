// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import "testing"

func TestTranslatedSpansCoverDeclarationAndBody(t *testing.T) {
	text := "class C\n{\n    int a;\n\n    /// Doc.\n    static int f(int x) pure\n    {\n" +
		"        // port:translated p.C#f(int): B1 B3\n        return x;\n    }\n\n    void g();\n}\n"
	spans := translatedSpans(text)
	if len(spans) != 1 {
		t.Fatalf("spans %v", spans)
	}
	s := spans[0]
	if s.element != "p.C#f(int)" || s.start != 5 || s.end != 10 {
		t.Fatalf("span %+v", s)
	}
}

func TestFieldsTakeJavaDefaultsWhereDInitDiffers(t *testing.T) {
	for dtype, want := range map[string]string{"float": " = 0.0f", "double": " = 0.0", "wchar": " = 0", "int": "",
		"bool": "", "string": "", "long": ""} {
		if got := javaDefault(dtype); got != want {
			t.Errorf("%s: got %q want %q", dtype, got, want)
		}
	}
}
