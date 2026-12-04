// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package body

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// The whole-library oracle's receivers and comparisons (oracle.json "library"): an object made without a constructor
// is zeroed as Temurin's allocateInstance leaves it, a NullPointerException on such an object is R26's, and a
// differing body's record is compared with Temurin's outcome as its replay compares them.

func TestRecordAgreesComparesAsTheReplayDoes(t *testing.T) {
	v := func(s Value) *Value { return &s }
	for _, tc := range []struct {
		c        Case
		observed string
		want     bool
	}{
		{Case{Result: v("5")}, "5", true},
		{Case{Result: v("5")}, "6", false},
		{Case{Throws: "java.lang.NullPointerException"},
			"!flint.jdk.java.lang.nullpointerexception.NullPointerException:", true},
		{Case{Throws: "java.lang.NullPointerException"},
			"!flint.jdk.java.lang.arrayindexoutofboundsexception.ArrayIndexOutOfBoundsException:Index 0", false},
		{Case{Throws: "java.lang.NullPointerException"}, "0", false},
		{Case{Result: v("1")}, "!core.exception.RangeError:x", false},
		{Case{Result: v("null")}, "[]", true}, // R26: a null array result is empty
		{Case{Result: v(SelfResult)}, "ref:fixture.Builder", true},
		{Case{Result: v("val:true|3")}, "ref:x.OptionalInt", true},
		{Case{Result: v("s:6e 75 6c 6c")}, "s:", false},
	} {
		if got := RecordAgrees(tc.c, tc.observed); got != tc.want {
			t.Errorf("RecordAgrees(%s, %q) = %v", Outcome(tc.c), tc.observed, got)
		}
	}
}

func TestR26FieldCaseIsANullFieldReadAsEmpty(t *testing.T) {
	// Temurin's NullPointerException with no null argument came from a null field; D's other outcome without a stub
	// is R26's empty array or String (oracle.json "library" r26Fields)
	ints := []JType{{Kind: Prim, Name: "int"}}
	npe := Case{Args: []Value{"0"}, Throws: "java.lang.NullPointerException"}
	aioobe := "!flint.jdk.java.lang.arrayindexoutofboundsexception.ArrayIndexOutOfBoundsException:Index 0 out of bounds for length 0"
	for _, tc := range []struct {
		c        Case
		params   []JType
		observed string
		want     bool
	}{
		{npe, ints, "0", true},
		{npe, ints, aioobe, true},
		{npe, ints, "!flint.jdk.java.lang.nullpointerexception.NullPointerException:", false},
		{npe, ints, "!x.UnsupportedOperationException:compiler: volatile field [B4]", false},
		{npe, ints, "(no record: the runner stopped)", false},
		{Case{Args: []Value{"null"}, Throws: "java.lang.NullPointerException"}, []JType{{Kind: Ref, Name: "p.X"}}, "0",
			false}, // the null argument may have thrown
		{Case{Args: []Value{"0"}, Throws: "java.lang.IllegalStateException"}, ints, "0", false},
	} {
		if got := R26FieldCase(tc.c, tc.params, nil, tc.observed); got != tc.want {
			t.Errorf("R26FieldCase(%v, %q) = %v", tc.c.Args, tc.observed, got)
		}
	}
}

// unconstructedFixture has fields whose D defaults or initializers differ from Java's zero (a char's 0xFFFF, a
// float's NaN, an initializer), in a class and its base, behind an interface whose pointer the init image carries.
const unconstructedFixture = `module fixture;

interface Shape
{
    int sides();
}

class Base
{
    int n = 5;
    wchar c;
}

class Square : Base, Shape
{
    float f;
    double d = 2.5;
    string s = "x";
    int[] a = [1, 2];
    Object o;

    int sides()
    {
        return 4;
    }
}

@system unittest
{
` + `%SETUP%` + `
    assert(self.n == 0 && self.c == 0 && self.f == 0 && self.d == 0);
    assert(self.s is null && self.a is null && self.o is null);
    Shape shape = self;
    assert(shape.sides() == 4 && self.sides() == 4); // the vtable and the interface pointer are the init image's
}
`

func TestUnconstructedReceiverZeroesEveryFieldInD(t *testing.T) {
	compilers := dCompilers(t)
	dir := t.TempDir()
	text := strings.Replace(unconstructedFixture, "%SETUP%", UnconstructedReceiver("Square", true), 1)
	path := filepath.Join(dir, "fixture.d")
	if err := os.WriteFile(path, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
	for _, c := range compilers {
		exe := filepath.Join(dir, c)
		if out, err := exec.Command(c, "-unittest", "-main", "-preview=dip1000", "-of="+exe, path).CombinedOutput(); err != nil {
			t.Fatalf("%s: %s\n%s", c, out, text)
		}
		if out, err := exec.Command(exe).CombinedOutput(); err != nil {
			t.Fatalf("%s run: %v %s", c, err, out)
		}
	}
	if strings.Contains(UnconstructedReceiver("Square", false), "tupleof") {
		t.Fatal("without zeroedFields the init image is kept as it is")
	}
}

func TestNullTextAcceptsR26sEmptyFields(t *testing.T) {
	// "null=null" from Java's string conversion of two null fields is "=" in D (R26), on an object made without a
	// constructor only
	r := Value("s:6e 75 6c 6c 3d 6e 75 6c 6c")
	c := Case{Result: &r}
	alt, ok := ReplayTarget{NullFields: true}.NullText(c, TString)
	if !ok || alt != "s:3d" {
		t.Fatalf("NullText: %q %v", alt, ok)
	}
	if _, ok := (ReplayTarget{}).NullText(c, TString); ok {
		t.Fatal("a constructed receiver compares exactly")
	}
	text, err := DReplay("p.C#toString()", ReplayTarget{Call: "self.toString", NullFields: true,
		Setup: UnconstructedReceiver("C", true)}, nil, TString, []Case{c}, nil)
	if err != nil || !strings.Contains(text, `assert(got == "null=null" || got == "="); // R26`) {
		t.Fatalf("%v\n%s", err, text)
	}
}
