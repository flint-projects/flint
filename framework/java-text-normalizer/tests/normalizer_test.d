// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
/// java.text.Normalizer against Temurin 21.0.13: each line is Normalizer.normalize(input, form) for NFD, NFC, NFKD and
/// NFKC, then Normalizer.isNormalized(input, form), as Temurin printed them. Java's lone surrogates are U+FFFD in
/// Flint's strings (R14), which every form keeps, as Java keeps the surrogate.
module normalizer_test;

import flint.java.text.normalizer : Normalizer, values;

@safe:

private void check(string input, string nfd, string nfc, string nfkd, string nfkc, bool[4] normalized)
{
    const expected = [nfd, nfc, nfkd, nfkc];
    foreach (i, form; values())
    {
        assert(Normalizer.normalize(input, form) == expected[i], input);
        assert(Normalizer.isNormalized(input, form) == normalized[i], input);
    }
}

version (FlintNativeUtf8proc)
{
    @("Normalizer: the four forms of Temurin's cases, characters Java 21 doesn't define included")
    unittest
    {
        check("", "", "", "", "", [true, true, true, true]);
        check("abc", "abc", "abc", "abc", "abc", [true, true, true, true]);
        check("e\u0301", "e\u0301", "\u00E9", "e\u0301", "\u00E9", [true, false, true, false]);
        check("\u00E9", "e\u0301", "\u00E9", "e\u0301", "\u00E9", [false, true, false, true]);
        check("\uFB01", "\uFB01", "\uFB01", "fi", "fi", [true, true, false, false]);
        check("\u1E9B\u0323", "\u017F\u0323\u0307", "\u1E9B\u0323", "s\u0323\u0307", "\u1E69",
                [false, true, false, false]);
        check("\uAC00", "\u1100\u1161", "\uAC00", "\u1100\u1161", "\uAC00", [
            false, true, false, true
        ]);
        check("\u1100\u1161\u11A8", "\u1100\u1161\u11A8", "\uAC01", "\u1100\u1161\u11A8", "\uAC01",
                [true, false, true, false]);
        check("a\u0897\u0316", "a\u0897\u0316", "a\u0897\u0316", "a\u0897\u0316", "a\u0897\u0316",
                [true, true, true, true]);
        check("\u0897", "\u0897", "\u0897", "\u0897", "\u0897", [true, true, true, true]);
        check("A\u030A", "A\u030A", "\u00C5", "A\u030A", "\u00C5", [true, false, true, false]);
        check("\u212B", "A\u030A", "\u00C5", "A\u030A", "\u00C5", [false, false, false, false]);
        check("\u2126", "\u03A9", "\u03A9", "\u03A9", "\u03A9", [false, false, false, false]);
        check("x\u0323\u0302y", "x\u0323\u0302y", "x\u0323\u0302y", "x\u0323\u0302y",
                "x\u0323\u0302y", [true, true, true, true]);
        check("\u00C5\u0323", "A\u0323\u030A", "\u1EA0\u030A", "A\u0323\u030A", "\u1EA0\u030A",
                [false, false, false, false]);
        check("\U0001D400", "\U0001D400", "\U0001D400", "A", "A", [true, true, false, false]);
        check("\u2460\u00BD", "\u2460\u00BD", "\u2460\u00BD", "11\u20442", "11\u20442", [
            true, true, false, false
        ]);
        check("\uFF21\uFF41", "\uFF21\uFF41", "\uFF21\uFF41", "Aa", "Aa", [true, true, false, false]);
        check("\u0958", "\u0915\u093C", "\u0915\u093C", "\u0915\u093C", "\u0915\u093C", [
            false, false, false, false
        ]);
        check("\u0F73", "\u0F71\u0F72", "\u0F71\u0F72", "\u0F71\u0F72", "\u0F71\u0F72", [
            false, false, false, false
        ]);
        check("\u1D15E", "\u1D15E", "\u1D15E", "\u1D15E", "\u1D15E", [true, true, true, true]);
        check("q\u0307\u0323", "q\u0323\u0307", "q\u0323\u0307", "q\u0323\u0307", "q\u0323\u0307",
                [false, false, false, false]);
        check("\u03D3", "\u03D2\u0301", "\u03D3", "\u03A5\u0301", "\u038E", [
            false, true, false, false
        ]);
        check("\u0344", "\u0308\u0301", "\u0308\u0301", "\u0308\u0301", "\u0308\u0301", [
            false, false, false, false
        ]);
        check("\uFFFD", "\uFFFD", "\uFFFD", "\uFFFD", "\uFFFD", [true, true, true, true]);
        check("\uFFFDx", "\uFFFDx", "\uFFFDx", "\uFFFDx", "\uFFFDx", [true, true, true, true]);
        check("a\uFFFD\u0301", "a\uFFFD\u0301", "a\uFFFD\u0301", "a\uFFFD\u0301", "a\uFFFD\u0301",
                [true, true, true, true]);
        check("\uFDFA", "\uFDFA", "\uFDFA",
                "\u0635\u0644\u0649 \u0627\u0644\u0644\u0647 \u0639\u0644\u064A\u0647 \u0648\u0633\u0644\u0645",
                "\u0635\u0644\u0649 \u0627\u0644\u0644\u0647 \u0639\u0644\u064A\u0647 \u0648\u0633\u0644\u0645",
                [true, true, false, false]);
        check("\u3300", "\u3300", "\u3300", "\u30A2\u30CF\u309A\u30FC\u30C8",
                "\u30A2\u30D1\u30FC\u30C8", [true, true, false, false]);
    }
}
