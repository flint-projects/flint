// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"strings"
	"testing"
)

const limitsJava = `package org.springframework.example;

public final class Limits {

    public static final int SHIFT = 4;

    public static final int SIZE = 1 << SHIFT;

    public static final long BIG = SIZE * 1024L;

    public static final String NAME = "lim" + "its";

    static final int LATER = NEXT + 1;

    static final int NEXT = 2;

    public static final double HALF = 1.0 / 2;

    public static final int CALL = Math.max(1, 2);

    public static final int USES_CALL = CALL + 1;

    public static int mutable = 3;

    public static final int USES_MUTABLE = mutable + 1;

    private Limits() { }
}
`

func TestConstantExpressionsTranslateAsEnums(t *testing.T) {
	f := newSkeletonFixture(t)
	f.u.Root = repoRoot(t)
	f.u.Bodies = NewBodyTranslator(helperPath(t))
	item := f.addJava(t, "org.springframework.example.Limits", "class", "final class", limitsJava, nil)
	d, err := Derive(item, f.u, Facts{}, nil, true)
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{"enum int SIZE = 1 << (SHIFT & 31);", "enum long BIG = SIZE * 1024L;",
		`enum string NAME = "lim" ~ "its";`, "package enum int LATER = NEXT + 1;"} {
		contains(t, d.Text, want)
	}
	for _, name := range []string{"HALF", "CALL", "USES_CALL", "USES_MUTABLE"} {
		if !strings.Contains(d.Pending["org.springframework.example.Limits#"+name], "not a literal") {
			t.Error(name, d.Pending)
		}
	}
	if got := d.Rows["org.springframework.example.Limits#SIZE"]; got.Status != "ported" {
		t.Error(got)
	}
}
