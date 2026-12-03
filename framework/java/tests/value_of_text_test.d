/// `String.valueOf` of arrays, records and character arrays, the shapes the old `std.conv` fallback printed, against
/// Temurin 21.0.13's output (`Arrays.toString`, `Arrays.deepToString`, a record's `toString`, `String.valueOf(char[])`).
module value_of_text_test;

import flint.java.lang.string : valueOf;

@safe:

private struct Greeting
{
    long id;
    string content;
}

private struct Pair
{
    string name;
    int count;
    double ratio;
    bool on;
}

private struct Holder
{
    Greeting inner;
    string[] tags;
}

private struct Empty
{
}

@("String.valueOf prints a primitive array as Arrays.toString does")
unittest
{
    assert(valueOf([1, 2]) == "[1, 2]");
    assert(valueOf(cast(byte[])[1, -2, 127, -128]) == "[1, -2, 127, -128]");
    immutable(byte)[] frozen = [1, -2];
    assert(valueOf(frozen) == "[1, -2]");
    assert(valueOf([long.min, 0L]) == "[-9223372036854775808, 0]");
    assert(valueOf([1.0, 0.1, 1e7, -0.0, double.nan]) == "[1.0, 0.1, 1.0E7, -0.0, NaN]");
    assert(valueOf([0.1f, 2.5f]) == "[0.1, 2.5]");
    assert(valueOf([true, false]) == "[true, false]");
    int[2] fixed = [3, 4];
    assert(valueOf(fixed) == "[3, 4]");
    assert(valueOf(cast(int[]) null) == "[]" && valueOf(new int[0]) == "[]");
}

@("String.valueOf prints a nested array as Arrays.deepToString does")
unittest
{
    assert(valueOf([[1, 2], [], [3]]) == "[[1, 2], [], [3]]");
    assert(valueOf([["x", null], ["b c"]]) == "[[x, null], [b c]]");
    assert(valueOf([[cast(byte)-1]]) == "[[-1]]");
}

@("String.valueOf prints a struct without toString as Java prints a record")
unittest
{
    assert(valueOf(Greeting(1, "Hello, World!")) == "Greeting[id=1, content=Hello, World!]");
    assert(valueOf(Greeting(3, null)) == "Greeting[id=3, content=null]");
    assert(valueOf(Pair(null, 3, 0.5, true)) == "Pair[name=null, count=3, ratio=0.5, on=true]");
    assert(valueOf(Holder(Greeting(2, "x"), ["p", "q"])) == "Holder[inner=Greeting[id=2, content=x], tags=[p, q]]");
    assert(valueOf(Empty()) == "Empty[]");
    assert(valueOf([Greeting(1, "a"), Greeting(2, "b")]) == "[Greeting[id=1, content=a], Greeting[id=2, content=b]]");

    int captured = 5;
    struct Local
    {
        int value;

        int read() const
        {
            return value + captured;
        }
    }

    assert(valueOf(Local(4)) == "Local[value=4]"); // the frame pointer is not a component
}

@("String.valueOf(char[]) is the characters' text")
unittest
{
    wchar[] units = ['h', 'i', 0xD83E, 0xDD8B, 'é'];
    assert(valueOf(units) == "hi🦋é");
    assert(valueOf(cast(wchar[])[0xD83E, 'a', 0xDD8B]) == "�a�"); // unpaired halves
    assert(valueOf(cast(dchar[])['a', 0x1F98B, 0xD800]) == "a🦋�");
    assert(valueOf(cast(wchar[]) null) == "");
}

@("Java collections, Optional and Objects.toString print their elements with the same text")
unittest
{
    import flint.java.util.arraylist : ArrayList;
    import flint.java.util.arrays : Arrays;
    import flint.java.util.objects : Objects;
    import flint.java.util.optional : Optional;

    auto list = new ArrayList!Greeting;
    list.add(Greeting(1, "a"));
    list.add(Greeting(2, "b"));
    assert(list.toString() == "[Greeting[id=1, content=a], Greeting[id=2, content=b]]");
    assert(Optional!Greeting.of(Greeting(7, "o")).toString() == "Optional[Greeting[id=7, content=o]]");
    assert(Optional!(byte[]).of(cast(byte[])[1, -2]).toString() == "Optional[[1, -2]]");
    assert(Objects.toString(Greeting(3, null)) == "Greeting[id=3, content=null]");
    assert(Arrays.toString(["a", null, "b c"]) == "[a, null, b c]");
    assert(Arrays.toString(cast(int[]) null) == "null");
    auto rows = new ArrayList!(int[]);
    rows.add([1, 2]);
    rows.add(null);
    assert(rows.toString() == "[[1, 2], []]");
}
