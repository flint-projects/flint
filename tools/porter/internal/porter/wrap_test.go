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
