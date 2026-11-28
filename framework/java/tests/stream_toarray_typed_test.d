module stream_toarray_typed_test;

import flint.java.lang : NullPointerException;
import flint.java.util.function_ : IntFunction;
import flint.java.util.stream : Stream;

@safe:

// Temurin 21.0.13+9: toArray(IntFunction<A[]>) asks the generator once for an array of the element count, then
// copies the elements in encounter order. A null generator is rejected before the source is taken. D requires
// the generator's element type to accept the stream's element type.

@("Typed toArray asks the generator for the exact element count and keeps the encounter order")
unittest
{
    int seen = -1;
    auto generator = IntFunction!(string[]).of((int size) {
        seen = size;
        return new string[](cast(size_t) size);
    });
    assert(Stream!string.of("a", "bb", "ccc").toArray!string(generator) == ["a", "bb", "ccc"]);
    assert(seen == 3);

    seen = -1;
    auto numbers = Stream!int.of(4, 5, 6).toArray!int((int size) {
        seen = size;
        return new int[](cast(size_t) size);
    });
    assert(numbers == [4, 5, 6]);
    assert(seen == 3);
}

@("Typed toArray asks for an empty array of an empty stream")
unittest
{
    int seen = -1;
    auto empty = Stream!int.empty().toArray!int((int size) {
        seen = size;
        return new int[](cast(size_t) size);
    });
    assert(seen == 0);
    assert(empty.length == 0);
}

@("Typed toArray keeps the extra slots of a longer generator array at their default")
unittest
{
    auto values = Stream!int.of(1, 2).toArray!int((int size) => new int[](cast(size_t)(size + 2)));
    assert(values == [1, 2, 0, 0]);
}

@("Typed toArray rejects a null generator before the source is taken")
unittest
{
    int pulled;
    auto source = Stream!int.of(1, 2).peek((int) { ++pulled; });

    try
    {
        source.toArray!int(cast(IntFunction!(int[])) null);
        assert(0, "missing NullPointerException for a null generator");
    }
    catch (NullPointerException)
    {
    }
    assert(pulled == 0, "a null generator consumed the source");

    try
    {
        source.toArray!int(cast(int[]delegate(int) @safe) null);
        assert(0, "missing NullPointerException for a null delegate");
    }
    catch (NullPointerException)
    {
    }
    assert(pulled == 0, "a null delegate consumed the source");
}
