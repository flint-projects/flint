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

func TestSplitLongStringsKeepsEscapesAndShortLiterals(t *testing.T) {
	long := `"` + strings.Repeat("ab ", 30) + `\u00E9\n"`
	code := `f("short", ` + long + `, 'x', '"');`
	got := SplitLongStrings(code, 40)
	if !strings.HasPrefix(got, `f("short", "ab ab `) || !strings.HasSuffix(got, `, 'x', '"');`) {
		t.Fatalf("got %s", got)
	}
	pieces := strings.Split(got[len(`f("short", `):len(got)-len(`, 'x', '"');`)], " ~ ")
	if len(pieces) < 3 {
		t.Fatalf("pieces %q", pieces)
	}
	joined := ""
	for _, p := range pieces {
		if len([]rune(p)) > 40 || !strings.HasPrefix(p, `"`) || !strings.HasSuffix(p, `"`) {
			t.Fatalf("piece %q", p)
		}
		joined += p[1 : len(p)-1]
	}
	if `"`+joined+`"` != long {
		t.Fatalf("the pieces spell %q, not %q", joined, long)
	}
	// a cut never splits an escape sequence
	esc := `"` + strings.Repeat(`\u00E9`, 20) + `"`
	for _, p := range strings.Split(SplitLongStrings(esc, 30), " ~ ") {
		if strings.Count(p, `\u`)*6+2 != len(p) {
			t.Fatalf("an escape was cut: %q", p)
		}
	}
	// a member of a long literal keeps applying to the whole string
	if got := SplitLongStrings(long+".length", 40); !strings.HasPrefix(got, `("`) || !strings.HasSuffix(got, `").length`) {
		t.Fatalf("got %s", got)
	}
	// suffixed literals and comments are left alone
	for _, keep := range []string{long + "w", "// " + long} {
		if got := SplitLongStrings(keep, 40); got != keep {
			t.Fatalf("changed %s", got)
		}
	}
}

// pinnedDfmt is the checkout's pinned dfmt and its config root, or skips.
func pinnedDfmt(t *testing.T) (string, string) {
	root, err := filepath.Abs("../../../..")
	if err != nil {
		t.Fatal(err)
	}
	bin := filepath.Join(root, ".tools", "bin", "dfmt")
	if _, err := os.Stat(bin); err != nil {
		t.Skip("no pinned dfmt under .tools/bin")
	}
	return bin, root
}

func TestLongReplayLinesFitAfterDfmt(t *testing.T) {
	bin, root := pinnedDfmt(t)
	ctorParams := []JType{TString, TInt}
	long := "s:" + strings.Repeat("41 ", 90)
	result := "s:" + strings.Repeat("42 ", 150)
	cases := []Case{
		{Ctor: []Value{"s:61", "1"}, Args: []Value{long}, Throws: "java.lang.IllegalArgumentException"},
		{Ctor: []Value{long, "2"}, Args: []Value{"s:62"}, Result: &result},
		{Ctor: []Value{"s:61", "3"}, Args: []Value{"s:62"}, Result: &result},
	}
	exception := func(java string) (string, error) { return "IllegalArgumentException", nil }
	text, err := DReplay("p.AVeryLongTypeNameForTheOracle#someMethodWithALongName(String)",
		ReplayTarget{Call: "someMethodWithALongName", New: "AVeryLongTypeNameForTheOracle", CtorParams: ctorParams},
		[]JType{TString}, TString, cases, exception)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.Contains(text, "auto thrown = collectException(") || !strings.Contains(text, "auto receiver = ") ||
		!strings.Contains(text, "assert(got == ") {
		t.Fatalf("long cases are not bound to locals:\n%s", text)
	}
	// a receiver whose case throws is made inside collectException: its constructor may be what throws
	if !strings.Contains(text, "auto thrown = collectException(new AVeryLongTypeNameForTheOracle(") {
		t.Fatalf("a throwing case's receiver left collectException:\n%s", text)
	}
	cmd := exec.Command(bin, "--config", root)
	cmd.Stdin = strings.NewReader("module m;\n\n" + text + "\n")
	out, err := cmd.Output()
	if err != nil {
		t.Fatal(err)
	}
	if long := LongLines(string(out)); len(long) > 0 {
		t.Fatalf("dfmt leaves lines %v over %d columns:\n%s", long, LineLimit, out)
	}
	// a short case stays on one line
	short := "s:63"
	text, err = DReplay("p.S#f(String)", ReplayTarget{Call: "S.f"}, []JType{TString}, TString,
		[]Case{{Args: []Value{"s:61"}, Result: &short}}, exception)
	if err != nil || !strings.Contains(text, "    assert(S.f(\"a\") == \"c\");\n") {
		t.Fatalf("%v\n%s", err, text)
	}
}

// TestSpreadReplaysFitWhereCompactOnesDont: KeyGenerator.init(int)'s receiver-and-throw case stays over 120 columns
// after dfmt in its compact form; spread, every argument and the expected string is a local and nothing is long.
func TestSpreadReplaysFitWhereCompactOnesDont(t *testing.T) {
	bin, root := pinnedDfmt(t)
	spi := JType{Kind: Ref, Name: "javax.crypto.KeyGeneratorSpi"}
	provider := JType{Kind: Ref, Name: "java.security.Provider"}
	names := map[string]string{spi.Name: "KeyGeneratorSpi", provider.Name: "Provider"}
	long := "s:" + strings.Repeat("41 42 20 ", 50)
	result := "s:" + strings.Repeat("43 ", 160)
	cases := []Case{
		{Ctor: []Value{"null", "null", long}, Args: []Value{"2147483647"}, Throws: "java.lang.NullPointerException"},
		{Ctor: []Value{"null", "null", "s:61"}, Args: []Value{"1"}, Result: &result},
	}
	exception := func(string) (string, error) { return "NullPointerException", nil }
	text, err := DReplay("javax.crypto.KeyGenerator#init(int)", ReplayTarget{Call: "init", New: "KeyGenerator",
		CtorParams: []JType{spi, provider, TString}, Names: names, Spread: true}, []JType{TInt}, TString, cases,
		exception)
	if err != nil {
		t.Fatal(err)
	}
	for _, want := range []string{"auto c1 = cast(KeyGeneratorSpi) null;", "string c3 = ", "c3 ~= ",
		"auto thrown = collectException(new KeyGenerator(c1, c2, c3).init(a1));", "assert(threw!NullPointerException(thrown));", "auto receiver = new KeyGenerator(c1, c2, c3);",
		"string want = ", "assert(got == want);"} {
		if !strings.Contains(text, want) {
			t.Fatalf("missing %q in\n%s", want, text)
		}
	}
	cmd := exec.Command(bin, "--config", root)
	cmd.Stdin = strings.NewReader("module m;\n\n" + text + "\n")
	out, err := cmd.Output()
	if err != nil {
		t.Fatal(err)
	}
	if long := LongLines(string(out)); len(long) > 0 {
		t.Fatalf("lines %v over the limit:\n%s", long, out)
	}
}
