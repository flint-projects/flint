// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors

package porter

import (
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"testing"

	"flint/tools/porter/internal/tables"
)

// CL85: every library.json String intrinsic on the stringmembers module names a function the module declares, with
// as many parameters as the row (the receiver first).
func TestStringMemberRowsHaveTheirFunctions(t *testing.T) {
	text := stringMembersText("t.internal.", "t.sioobe", "SIOOBE")
	declared := map[string]map[int]bool{}
	for _, m := range regexp.MustCompile(`(?m)^\w[\w\[\]]* (java\w+)\(([^)]*)\) pure`).FindAllStringSubmatch(text, -1) {
		if declared[m[1]] == nil {
			declared[m[1]] = map[int]bool{}
		}
		declared[m[1]][len(strings.Split(m[2], ","))] = true
	}
	rows := 0
	for el, in := range tables.T().Library.Intrinsics {
		if in.Module != stringMembersModule {
			continue
		}
		rows++
		if !strings.HasPrefix(el, "java.lang.String#") || !in.Receiver {
			t.Errorf("%s: a stringmembers row is a String receiver intrinsic", el)
		}
		if !declared[in.Function][len(in.Params)+1] {
			t.Errorf("%s: %s with %d parameters isn't declared", el, in.Function, len(in.Params)+1)
		}
	}
	if rows < 20 {
		t.Fatalf("only %d stringmembers rows", rows)
	}
}

// CL85: the runtime's String members give OpenJDK 21's results on a string with Latin-1, BMP and supplementary
// characters (each expectation is Temurin 21.0.13's output for the same call), and its
// StringIndexOutOfBoundsException messages, on DMD and LDC.
func TestStringMembersRunInD(t *testing.T) {
	var compilers []string
	for _, c := range []string{"dmd", "ldc2"} {
		if _, err := exec.LookPath(c); err == nil {
			compilers = append(compilers, c)
		}
	}
	if len(compilers) == 0 {
		t.Skip("neither dmd nor ldc2 is on PATH")
	}
	dir := t.TempDir()
	files := map[string]string{
		"t/internal/stringmembers.d": stringMembersText("t.internal.", "t.sioobe", "SIOOBE"),
		"t/internal/strings.d":       stringsText("t.internal."),
		"t/sioobe.d": "module t.sioobe;\n@safe:\nclass SIOOBE : Exception\n{\n    this(string m) pure nothrow @nogc\n" +
			"    {\n        super(m);\n    }\n}\n",
		"t/use.d": stringMembersUse,
	}
	for path, text := range files {
		if err := os.MkdirAll(filepath.Join(dir, filepath.Dir(path)), 0o755); err != nil {
			t.Fatal(err)
		}
		if err := os.WriteFile(filepath.Join(dir, path), []byte(text), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	for _, c := range compilers {
		cmd := exec.Command(c, "-I.", "-i=t", "-preview=dip1000", "-unittest", "-main", "-run", "t/use.d")
		cmd.Dir = dir
		if out, err := cmd.CombinedOutput(); err != nil {
			t.Errorf("%s: %v\n%s", c, err, out)
		}
	}
}

// stringMembersUse is the D side of TestStringMembersRunInD: s is "héllo, wörld 😀 end" (19 UTF-16 units, the emoji
// at 13 and 14).
const stringMembersUse = `module t.use;

import t.internal.stringmembers;
import t.sioobe : SIOOBE;

@safe:

string thrown(void delegate() @safe pure call)
{
    try
        call();
    catch (SIOOBE e)
        return e.msg;
    return null;
}

unittest
{
    const s = "héllo, wörld \U0001F600 end";
    assert(javaIndexOf(s, 'o') == 4 && javaIndexOf(s, 'o', 5) == -1 && javaIndexOf(s, 0x1F600) == 13);
    assert(javaIndexOf(s, 0xD83D) == 13 && javaIndexOf(s, 0xDE00) == 14 && javaIndexOf(s, "wö") == 7);
    assert(javaIndexOf(s, "", 100) == 19 && javaIndexOf(s, "o", -3) == 4 && javaIndexOf("abcabc", "c", 3) == 5);
    assert(javaLastIndexOf(s, 'o') == 4 && javaLastIndexOf(s, 'o', 5) == 4 && javaLastIndexOf(s, 0x1F600) == 13);
    assert(javaLastIndexOf(s, "o") == 4 && javaLastIndexOf(s, "", 3) == 3 && javaLastIndexOf(s, "end", 100) == 16);
    assert(javaLastIndexOf("abcabc", "abc") == 3 && javaLastIndexOf("abc", "abcd") == -1);
    assert(javaSubstring(s, 3) == "lo, wörld \U0001F600 end" && javaSubstring(s, 1, 4) == "éll");
    assert(javaSubstring(s, 14, 15) == "�"); // a lone surrogate (R14)
    assert(javaSubstring(s, 0) is s);
    assert(thrown(() { javaSubstring(s, 30); }) == "Range [30, 19) out of bounds for length 19");
    assert(thrown(() { javaSubstring(s, 3, 2); }) == "Range [3, 2) out of bounds for length 19");
    assert(thrown(() { javaSubstring("abc", -1); }) == "Range [-1, 3) out of bounds for length 3");
    assert(thrown(() { javaSubstring("abc", 0, 4); }) == "Range [0, 4) out of bounds for length 3");
    assert(javaStartsWith(s, "hé") && javaStartsWith(s, "llo", 2) && !javaStartsWith(s, "x", -1));
    assert(javaEndsWith(s, "end") && !javaEndsWith("abc", "xabc"));
    assert(javaTrim("  \t abc \n ") == "abc" && javaTrim("   ") == "");
    auto units = javaToCharArray(s);
    assert(units.length == 19 && units[14] == 0xDE00 && units[15] == ' ');
    auto d = new wchar[5];
    d[] = '_';
    javaGetChars("abcdef", 1, 4, d, 1);
    assert(d == "_bcd_"w);
    assert(thrown(() { javaGetChars("abcdef", 1, 4, new wchar[2], 0); }) == "Range [0, 0 + 3) out of bounds for length 2");
    assert(thrown(() { javaGetChars("abcdef", 4, 1, new wchar[9], 0); }) == "Range [4, 1) out of bounds for length 6");
    assert(javaCodePointAt(s, 13) == 128512 && javaCodePointAt(s, 14) == 56832 && javaCodePointAt(s, 15) == 32);
    assert(javaCodePointBefore(s, 15) == 128512 && javaCodePointBefore(s, 16) == 32);
    assert(thrown(() { javaCodePointAt(s, 99); }) == "Index 99 out of bounds for length 19");
    assert(thrown(() { javaCodePointBefore(s, 0); }) == "Index -1 out of bounds for length 19");
    assert(javaCompareTo("abc", "abd") == -1 && javaCompareTo("abc", "ab") == 1 && javaCompareTo(s, s) == 0);
    assert(javaCompareTo("￿", "\U0001F600") == 10178); // UTF-16 order, not code point order
    assert(javaHashCode(s) == -1530146443 && javaHashCode("abc") == 96354 && javaHashCode("") == 0);
    assert(javaConcat("ab", "cd") == "abcd" && javaReplace(s, 'o', '0') == "héll0, wörld \U0001F600 end");
    assert(javaContains(s, "wö") && !javaContains(s, "zz"));
    assert(javaRegionMatches(s, 1, "éll", 0, 3) && !javaRegionMatches(s, -1, "a", 0, 1));
    assert(javaRegionMatches(s, 0, "x", 0, 0));
}
`
