// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import "testing"

const tallyJava = `package org.springframework.example;

public final class Tally {

    private int count;

    private static int created;

    public int twice() { return count * 2; }

    public int made() { return created; }
}
`

func TestBodiesReadTheFieldsTheSkeletonDeclares(t *testing.T) {
	f := newSkeletonFixture(t)
	f.u.Root = repoRoot(t)
	f.u.Bodies = NewBodyTranslator(helperPath(t))
	item := f.addJava(t, "org.springframework.example.Tally", "class", "final class", tallyJava, nil)
	d, err := Derive(item, f.u, Facts{}, nil, true)
	if err != nil {
		t.Fatal(err)
	}
	contains(t, d.Text, "return count * 2;")
	// a pending field (mutable static state) stays out of reach
	if r := f.u.Bodies.Outcome["org.springframework.example.Tally#made()"]; r == "" {
		t.Error("a body over a pending field translated")
	}
}
