module stream_mapmulti_builder_test;

import flint.java.lang : IllegalStateException, NullPointerException;
import flint.java.util.function_ : Consumer, DoubleConsumer, IntConsumer, LongConsumer;
import flint.java.util.stream : Stream;

@safe:

@("Stream.builder collects accept and add calls, in order, including empties")
unittest
{
    Stream!int.Builder builder = Stream!int.builder();
    builder.add(1);
    builder.accept(2);
    builder.add(3);
    assert(builder.build().toArray() == [1, 2, 3]);

    assert(Stream!string.builder().build().toArray().length == 0);

    auto chained = Stream!int.builder();
    assert(chained.add(4).add(5).build().toArray() == [4, 5]);
}

@("A Stream.Builder builds once: a second build or append throws IllegalStateException")
unittest
{
    auto builder = Stream!int.builder();
    builder.add(1);
    auto built = builder.build();
    assert(built.toArray() == [1]);

    try
    {
        builder.build();
        assert(0, "missing IllegalStateException for a second build");
    }
    catch (IllegalStateException)
    {
    }

    try
    {
        builder.accept(2);
        assert(0, "missing IllegalStateException for accept after build");
    }
    catch (IllegalStateException)
    {
    }

    try
    {
        builder.add(3);
        assert(0, "missing IllegalStateException for add after build");
    }
    catch (IllegalStateException)
    {
    }
}

@("mapMulti is lazy, ordered, and may emit zero or many elements per element")
unittest
{
    int calls;
    auto mapped = Stream!int.of(1, 2, 3).mapMulti((int x, Consumer!int sink) {
        ++calls;
        sink.accept(x);
        sink.accept(x * 10);
    });
    assert(calls == 0, "mapMulti ran its mapper before a terminal");
    assert(mapped.toArray() == [1, 10, 2, 20, 3, 30]);
    assert(calls == 3);

    assert(Stream!int.of(1, 2, 3).mapMulti((int, Consumer!int _) {}).toArray().length == 0);
}

@("mapMulti reports a null mapper when called and keeps null emissions")
unittest
{
    try
    {
        Stream!int.of(1).mapMulti(cast(void delegate(int, Consumer!int) @safe) null);
        assert(0, "missing NullPointerException for a null mapper");
    }
    catch (NullPointerException)
    {
    }

    assert(Stream!string.of("x").mapMulti((string, Consumer!string sink) { sink.accept(null); }).toArray() == [
        null
    ]);
}

@("mapMulti delivers the elements emitted before a mapper throw, then rethrows it by identity")
unittest
{
    auto boom = new Exception("boom");
    int[] seen;
    try
    {
        Stream!int.of(1).mapMulti((int _, Consumer!int sink) {
            sink.accept(10);
            sink.accept(20);
            throw boom;
        }).forEach((int value) { seen ~= value; });
        assert(0, "missing the mapper's exception");
    }
    catch (Exception error)
    {
        assert(error is boom, "mapMulti changed the mapper's exception identity");
    }
    assert(seen == [10, 20]);
}

@("mapMultiToInt, mapMultiToLong and mapMultiToDouble emit primitive sinks in order")
unittest
{
    auto widths = Stream!string.of("a", "bb", "ccc").mapMultiToInt((string s, IntConsumer sink) {
        sink.accept(cast(int) s.length);
        sink.accept(-cast(int) s.length);
    });
    assert(widths.toArray() == [1, -1, 2, -2, 3, -3]);

    auto longs = Stream!int.of(2, 3).mapMultiToLong((int x, LongConsumer sink) {
        sink.accept(cast(long) x);
        sink.accept(cast(long) x * 100L);
    });
    assert(longs.toArray() == [2L, 200L, 3L, 300L]);

    auto doubles = Stream!int.of(1, 2).mapMultiToDouble((int x, DoubleConsumer sink) {
        sink.accept(x / 2.0);
    });
    assert(doubles.toArray() == [0.5, 1.0]);

    try
    {
        Stream!string.of("a").mapMultiToInt(cast(void delegate(string, IntConsumer) @safe) null);
        assert(0, "missing NullPointerException for a null int mapper");
    }
    catch (NullPointerException)
    {
    }
}

@("Primitive mapMulti keeps the elements emitted before a mapper throw")
unittest
{
    auto boom = new Exception("boom");
    int[] seen;
    try
    {
        Stream!int.of(1).mapMultiToInt((int, IntConsumer sink) { sink.accept(7); throw boom; }).forEach((int value) {
            seen ~= value;
        });
        assert(0, "missing the mapper's exception");
    }
    catch (Exception error)
    {
        assert(error is boom);
    }
    assert(seen == [7]);
}
