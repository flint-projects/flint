module stream_reduce_three_test;

import flint.java.lang : NullPointerException;
import flint.java.util.stream : Stream;

@safe:

// Temurin 21.0.13+9: reduce(U, BiFunction, BinaryOperator) folds with the accumulator from the identity and,
// on a sequential stream, never calls the combiner. Both functions are rejected eagerly, before the source is
// taken, and the identity may be null for reference results.

@("Three-argument reduce folds with the accumulator and lets the result type differ from the element type")
unittest
{
    immutable long total = Stream!int.of(1, 2, 3).reduce(0L, (long acc, int value) => acc + value,
            (long a, long b) => a * b);
    assert(total == 6, "the sequential result must not use the combiner");
}

@("Three-argument reduce returns the identity for an empty stream, including a null identity")
unittest
{
    assert(Stream!int.empty().reduce!int(42, (int acc, int value) => acc + value, (int a, int b) => a + b) == 42);

    immutable string joined = Stream!string.empty().reduce!string(null, (string acc,
            string value) => acc is null ? value : acc ~ value, (string a, string b) => a ~ b);
    assert(joined is null, "a null identity is the result of the empty stream");
}

@("Three-argument reduce never calls the combiner on a sequential stream")
unittest
{
    int combinerCalls;
    immutable int result = Stream!int.of(1, 2, 3, 4).reduce!int(1, (int acc, int value) => acc + value, (int a, int b) {
        ++combinerCalls;
        return a + b;
    });
    assert(result == 11);
    assert(combinerCalls == 0, "a sequential stream must not call the combiner");
}

@("Three-argument reduce rejects a null accumulator or combiner before the source is taken")
unittest
{
    int pulled;
    auto source = Stream!int.of(1, 2).peek((int) { ++pulled; });

    try
    {
        source.reduce!int(0, cast(int delegate(int, int) @safe) null, (int a, int b) => a + b);
        assert(0, "missing NullPointerException for a null accumulator");
    }
    catch (NullPointerException)
    {
    }
    assert(pulled == 0, "a null accumulator consumed the source");

    try
    {
        source.reduce!int(0, (int acc, int value) => acc + value, cast(int delegate(int, int) @safe) null);
        assert(0, "missing NullPointerException for a null combiner");
    }
    catch (NullPointerException)
    {
    }
    assert(pulled == 0, "a null combiner consumed the source");
}
