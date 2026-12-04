// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/// BreakIterator and StringCharacterIterator against Temurin 21.0.13+9 (tests/golden, tools/GenBreakData.java).
module flint.java.text.breakiterator_test;

import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.text.breakiterator : BreakIterator;
import flint.java.text.characteriterator : CharacterIterator;
import flint.java.text.internal.utf16units : toUtf8;
import flint.java.text.stringcharacteriterator : StringCharacterIterator;
import flint.java.util.locale : Locale;

@safe:

@("Every break instance gives Temurin's boundaries over the text corpus") unittest
{
    const texts = textCorpus();
    size_t checked;
    foreach (line; lines(import("boundaries.tsv")))
    {
        const f = split(line, '\t');
        const text = texts[number(f[1])];
        const name = f[0] ~ " " ~ f[1];
        auto it = instance(f[0], Locale.ROOT);
        it.setText(toUtf8(text));
        int[] forward;
        for (int p = it.first(); p != BreakIterator.DONE; p = it.next())
            forward ~= p;
        assert(forward == numbers(f[2]), name ~ " forward");
        int[] backward;
        for (int p = it.last(); p != BreakIterator.DONE; p = it.previous())
            backward ~= p;
        assert(backward == numbers(f[3]), name ~ " backward");
        int[] following;
        int[] preceding;
        char[] boundary;
        foreach (k; 0 .. cast(int) text.length + 1)
        {
            following ~= it.following(k);
            preceding ~= it.preceding(k);
            boundary ~= it.isBoundary(k) ? '1' : '0';
        }
        assert(following == numbers(f[4]), name ~ " following");
        assert(preceding == numbers(f[5]), name ~ " preceding");
        assert(boundary == f[6], name ~ " isBoundary");
        it.first();
        const n2 = it.next(2);
        const n1 = it.next(-1);
        assert(numbers(f[7], ',') == [n2, n1, it.current()], name ~ " next(n)");
        ++checked;
    }
    assert(checked == 4 * texts.length);
}

@("Each locale gets Java's instance kinds, with and without the complete locale set") unittest
{
    import flint.java.locale.all : registerAllLocales;
    import flint.java.util.internal.locale.provider : registerLocaleTables;

    registerAllLocales();
    scope (exit)
        registerLocaleTables(null);
    assert(checkLocales!"locales.tsv"() > 1100);
    registerLocaleTables(null);
    assert(checkLocales!"base/locales.tsv"() > 1100);
}

private size_t checkLocales(string golden)()
{
    auto rootWord = BreakIterator.getWordInstance(Locale.ROOT);
    auto rootLine = BreakIterator.getLineInstance(Locale.ROOT);
    size_t checked;
    foreach (line; lines(import(golden)))
    {
        const f = split(line, '\t');
        const locale = corpusLocale(f[0]);
        assert(f[1] == "grapheme" && BreakIterator.getCharacterInstance(locale) !is null);
        assert(f[4] == "rules" && BreakIterator.getSentenceInstance(locale) !is null);
        foreach (pair; [tuple("word", f[2], rootWord), tuple("line", f[3], rootLine)])
        {
            const kind = pair.kind;
            const expected = pair.expected;
            auto root = pair.root;
            BreakIterator it;
            bool refused;
            try
                it = kind == "word" ? BreakIterator.getWordInstance(locale) : BreakIterator.getLineInstance(locale);
            catch (UnsupportedOperationException)
                refused = true;
            assert(refused == (expected == "dictionary"), f[0] ~ " " ~ kind);
            assert(refused || it.toHash() == root.toHash(), f[0]);
        }
        ++checked;
    }
    return checked;
}

@("Character boundaries keep combining marks, emoji sequences, flags and Hangul syllables together") unittest
{
    auto it = BreakIterator.getCharacterInstance();
    it.setText("e\u0301\U0001F468\u200D\U0001F469!\U0001F1FA\U0001F1F8\u1100\u1161\u11A8\r\n");
    int[] found;
    for (int p = it.first(); p != BreakIterator.DONE; p = it.next())
        found ~= p;
    assert(found == [0, 2, 7, 8, 12, 15, 17]);
    assert(it.isBoundary(2) && !it.isBoundary(1));
    assert(it.following(0) == 2 && it.preceding(7) == 2);
    bool threw;
    try
        it.following(18);
    catch (IllegalArgumentException e)
        threw = e.msg == "offset is out of bounds: 18";
    assert(threw);
}

@("Word, line and sentence instances over a subrange iterator") unittest
{
    auto word = BreakIterator.getWordInstance(Locale.US);
    word.setText(new StringCharacterIterator("xx Hello world yy", 3, 14, 3));
    int[] found;
    for (int p = word.first(); p != BreakIterator.DONE; p = word.next())
        found ~= p;
    assert(found == [3, 8, 9, 14]);
    auto sentence = BreakIterator.getSentenceInstance();
    sentence.setText("One. Two? Three!");
    assert(sentence.next() == 5 && sentence.next() == 10 && sentence.next() == 16
            && sentence.next() == BreakIterator.DONE);
    auto copy = sentence.clone();
    assert(copy.current() == 16 && copy.getText() !is sentence.getText());
    auto lineBreaks = BreakIterator.getLineInstance();
    assert(lineBreaks.getText().getEndIndex() == 0 && lineBreaks.first() == 0 && lineBreaks.next() == BreakIterator
            .DONE);
}

@("Rule-based iterators reject offsets outside the text as Java's") unittest
{
    foreach (it; [
        BreakIterator.getWordInstance(), BreakIterator.getLineInstance(),
        BreakIterator.getSentenceInstance()
    ])
    {
        it.setText("ab cd");
        foreach (offset; [-1, 6])
        {
            bool following;
            bool preceding;
            bool boundary;
            try
                it.following(offset);
            catch (IllegalArgumentException e)
                following = e.msg == "offset out of bounds";
            try
                it.preceding(offset);
            catch (IllegalArgumentException e)
                preceding = e.msg == "offset out of bounds";
            try
                it.isBoundary(offset);
            catch (IllegalArgumentException e)
                boundary = e.msg == "offset out of bounds";
            assert(following && preceding && boundary);
        }
    }
}

@("StringCharacterIterator walks UTF-16 code units as Java's") unittest
{
    auto it = new StringCharacterIterator("a\U0001F600b", 1);
    assert(it.getBeginIndex() == 0 && it.getEndIndex() == 4 && it.getIndex() == 1);
    assert(it.current() == 0xD83D && it.next() == 0xDE00 && it.next() == 'b');
    assert(it.next() == CharacterIterator.DONE && it.getIndex() == 4 && it.current() == CharacterIterator.DONE);
    assert(it.previous() == 'b' && it.first() == 'a' && it.previous() == CharacterIterator.DONE);
    assert(it.last() == 'b' && it.setIndex(4) == CharacterIterator.DONE);
    auto copy = it.clone();
    assert(copy == it && copy.hashCode() == it.hashCode());
    copy.setIndex(0);
    assert(copy != it && it.getIndex() == 4);
    foreach (bad; [-1, 5])
    {
        bool threw;
        try
            it.setIndex(bad);
        catch (IllegalArgumentException e)
            threw = e.msg == "Invalid index";
        assert(threw);
    }
    bool threw;
    try
        new StringCharacterIterator("abc", 2, 1, 2);
    catch (IllegalArgumentException e)
        threw = e.msg == "Invalid substring range";
    assert(threw);
    auto empty = new StringCharacterIterator("");
    assert(empty.first() == CharacterIterator.DONE && empty.last() == CharacterIterator.DONE);
    it.setText("xy");
    assert(it.getEndIndex() == 2 && it.getIndex() == 0 && it.current() == 'x');
}

// ---------------------------------------------------------------------------------------------------------------
// Golden helpers

private struct Pair
{
    string kind;
    string expected;
    BreakIterator root;
}

private Pair tuple(string kind, string expected, BreakIterator root)
{
    return Pair(kind, expected, root);
}

private BreakIterator instance(string kind, const Locale locale)
{
    switch (kind)
    {
    case "character":
        return BreakIterator.getCharacterInstance(locale);
    case "word":
        return BreakIterator.getWordInstance(locale);
    case "line":
        return BreakIterator.getLineInstance(locale);
    default:
        return BreakIterator.getSentenceInstance(locale);
    }
}

private wchar[][] textCorpus()
{
    wchar[][] result;
    foreach (line; lines(import("texts.txt")))
    {
        wchar[] text;
        if (line != "-")
            foreach (unit; split(line, '.'))
                text ~= cast(wchar) hex(unit);
        result ~= text;
    }
    return result;
}

package Locale corpusLocale(string tag)
{
    if (tag.length && tag[0] == '@')
    {
        string[3] parts;
        size_t part;
        foreach (c; tag[1 .. $])
            if (c == '_' && part < 2)
                ++part;
            else
                parts[part] ~= c;
        return Locale.of(parts[0], parts[1], parts[2]);
    }
    return Locale.forLanguageTag(tag.length ? tag : "und");
}

package string[] lines(string text) pure
{
    string[] result;
    foreach (line; split(text, '\n'))
        if (line.length && line[0] != '#')
            result ~= line;
    return result;
}

package string[] split(string text, char separator) pure
{
    string[] result;
    size_t from;
    foreach (i, c; text)
        if (c == separator)
        {
            result ~= text[from .. i];
            from = i + 1;
        }
    result ~= text[from .. $];
    return result;
}

package int number(string text) pure
{
    int sign = 1;
    if (text.length && text[0] == '-')
    {
        sign = -1;
        text = text[1 .. $];
    }
    int value;
    foreach (c; text)
        value = value * 10 + (c - '0');
    return sign * value;
}

package int[] numbers(string text, char separator = ' ') pure
{
    int[] result;
    if (text.length)
        foreach (part; split(text, separator))
            result ~= number(part);
    return result;
}

package uint hex(string text) pure
{
    uint value;
    foreach (c; text)
        value = value * 16 + (c <= '9' ? c - '0' : (c | 0x20) - 'a' + 10);
    return value;
}
