// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// TestLayOutKeepsBodiesAndWrapsAsDfmt: a long constructor signature wraps exactly as the pinned dfmt lays it out
// (RSAPrivateCrtKeySpec's eight BigIntegers), and a lane's body region is kept verbatim, even a line over the limit
// whose trailing comment has a comma (the comma rule once cut "as JCAUtil.getDefSecureRandom() gives" off).
func TestLayOutKeepsBodiesAndWrapsAsDfmt(t *testing.T) {
	root, err := filepath.Abs("../../../..")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(root, ".tools", "bin", "dfmt")); err != nil {
		t.Skip("no pinned dfmt under .tools/bin")
	}
	hand := "        init(genParamSpec, cast(SecureRandom) null); // the SPI's default randomness, as " +
		"JCAUtil.getDefSecureRandom() gives"
	text := strings.Join([]string{
		"class RSAPrivateCrtKeySpec",
		"{",
		"    this(BigInteger modulus, BigInteger publicExponent, BigInteger privateExponent, BigInteger primeP, " +
			"BigInteger primeQ, BigInteger primeExponentP, BigInteger primeExponentQ, BigInteger crtCoefficient)",
		"    {",
		"        // port:body p.RSAPrivateCrtKeySpec#<init>(BigInteger,BigInteger)",
		hand,
		"        // port:end-body",
		"    }",
		"}",
	}, "\n")
	got := LayOut(root, text)
	want := strings.Join([]string{
		"class RSAPrivateCrtKeySpec",
		"{",
		"    this(BigInteger modulus, BigInteger publicExponent, BigInteger privateExponent, BigInteger primeP,",
		"            BigInteger primeQ, BigInteger primeExponentP, BigInteger primeExponentQ, BigInteger crtCoefficient)",
		"    {",
		"        // port:body p.RSAPrivateCrtKeySpec#<init>(BigInteger,BigInteger)",
		hand,
		"        // port:end-body",
		"    }",
		"}",
	}, "\n")
	if got != want {
		t.Fatalf("got\n%s\nwant\n%s", got, want)
	}
	// a long line only inside a body region leaves the text alone
	short := strings.Replace(text, text[strings.Index(text, "    this("):strings.Index(text, "\n    {")],
		"    this(BigInteger modulus)", 1)
	if got := LayOut(root, short); got != short {
		t.Fatalf("changed\n%s", got)
	}
}

// TestDeclarationsDfmtLeavesLongAreFenced: dfmt lays RSAPrivateCrtKeySpec's nine-parameter constructor out with a
// 121-column line; the porter wraps it by the comma rule inside `// dfmt off`/`// dfmt on`, which dfmt keeps.
func TestDeclarationsDfmtLeavesLongAreFenced(t *testing.T) {
	root, err := filepath.Abs("../../../..")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(root, ".tools", "bin", "dfmt")); err != nil {
		t.Skip("no pinned dfmt under .tools/bin")
	}
	text := strings.Join([]string{
		"class RSAPrivateCrtKeySpec",
		"{",
		"    this(BigInteger modulus, BigInteger publicExponent, BigInteger privateExponent, BigInteger primeP, " +
			"BigInteger primeQ, BigInteger primeExponentP, BigInteger primeExponentQ, BigInteger crtCoefficient, " +
			"AlgorithmParameterSpec keyParams)",
		"    {",
		"    }",
		"}",
	}, "\n")
	got := LayOut(root, text)
	if hasLongCodeLine(got) || !strings.Contains(got, "    // dfmt off\n") || !strings.Contains(got, "    // dfmt on\n") {
		t.Fatalf("got\n%s", got)
	}
	again, err := formatTop(root, got)
	if err != nil || again != got {
		t.Fatalf("dfmt changes the fenced layout (%v):\n%s", err, again)
	}
}

// TestAdjacentFencedDeclarations: two neighbouring members dfmt leaves long are each fenced in place, bodies kept.
func TestAdjacentFencedDeclarations(t *testing.T) {
	root, err := filepath.Abs("../../../..")
	if err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(root, ".tools", "bin", "dfmt")); err != nil {
		t.Skip("no pinned dfmt under .tools/bin")
	}
	ctor := func(vis, last, element string) []string {
		return []string{
			"    /// Create an exception.",
			"    " + vis + "this(string reason, string placeholder, " + last + ", string file = __FILE__, " +
				"size_t line = __LINE__) pure nothrow",
			"    {",
			"        // port:body " + element,
			`        assert(0, "port:body ` + element + `");`,
			"        // port:end-body",
			"    }",
		}
	}
	lines := []string{"class PlaceholderResolutionException : IllegalArgumentException", "{"}
	lines = append(lines, ctor("package ", "string value", "p.P#<init>(String,String,String)")...)
	lines = append(lines, "")
	// the second has no DDoc: a blank line, not a continuation, comes before it
	lines = append(lines, ctor("private ", "List!(string) values", "p.P#<init>(String,String,List)")[1:]...)
	lines = append(lines, "}")
	got := LayOut(root, strings.Join(lines, "\n"))
	if hasLongCodeLine(got) || strings.Count(got, "// dfmt off") != 2 || strings.Count(got, "{") != strings.Count(got, "}") ||
		!strings.Contains(got, `        assert(0, "port:body p.P#<init>(String,String,List)");`) {
		t.Fatalf("got\n%s", got)
	}
	if again, err := formatTop(root, got); err != nil || again != got {
		t.Fatalf("not dfmt's fixed point (%v):\n%s", err, again)
	}
}
