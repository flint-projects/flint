module stream_java9_test;

import flint.java.lang : IllegalStateException, NullPointerException;
import flint.java.util.function_ : Supplier;
import flint.java.util.stream : Stream;

@safe:

@("ofNullable returns one element, or none for a null reference")
unittest
{
    assert(Stream!int.ofNullable(5).toArray() == [5]);
    assert(Stream!string.ofNullable(null).toArray().length == 0);
    assert(Stream!string.ofNullable("x").toArray() == ["x"]);
}

@("generate is lazy, bounded only by the terminal, and rejects a null supplier")
unittest
{
    int calls;
    auto supplier = Supplier!int.of(() { ++calls; return 7; });
    auto generated = Stream!int.generate(supplier);
    assert(calls == 0, "generate pulled before a terminal");
    assert(generated.limit(3).toArray() == [7, 7, 7]);
    assert(calls == 3);

    calls = 0;
    assert(Stream!int.generate(Supplier!int.of(() { ++calls; return 1; })).limit(0).toArray().length == 0);
    assert(calls == 0);

    try
    {
        Stream!int.generate(cast(Supplier!int) null);
        assert(0, "missing NullPointerException for a null supplier");
    }
    catch (NullPointerException)
    {
    }
}

@("three-argument iterate checks the seed and stops on the predicate")
unittest
{
    assert(Stream!int.iterate(0, (int x) => x < 3, (int x) => x + 1).toArray() == [0, 1, 2]);
    assert(Stream!int.iterate(5, (int x) => x < 3, (int x) => x + 1).toArray().length == 0);

    int nexts, checks;
    auto counted = Stream!int.iterate(0, (int x) { ++checks; return x < 100; }, (int x) {
        ++nexts;
        return x + 1;
    });
    assert(nexts == 0 && checks == 0, "three-argument iterate pulled eagerly");
    assert(counted.findFirst().orElse(-1) == 0);
    assert(nexts == 0 && checks == 1);

    try
    {
        Stream!int.iterate(0, (int) => true, cast(int delegate(int) @safe) null);
        assert(0, "missing NullPointerException for a null next function");
    }
    catch (NullPointerException)
    {
    }
    try
    {
        Stream!int.iterate(0, cast(bool delegate(int) @safe) null, (int x) => x + 1);
        assert(0, "missing NullPointerException for a null hasNext predicate");
    }
    catch (NullPointerException)
    {
    }
}

@("takeWhile keeps the longest matching prefix, lazily and short-circuiting")
unittest
{
    assert(Stream!int.of(1, 2, 3, 4, 1).takeWhile((int x) => x < 3).toArray() == [1, 2]);
    assert(Stream!int.of(1, 2, 3).takeWhile((int x) => true).toArray() == [1, 2, 3]);
    assert(Stream!int.of(1, 2, 3).takeWhile((int x) => false).toArray().length == 0);
    assert(Stream!int.empty.takeWhile((int x) => true).toArray().length == 0);

    int visited, checks;
    auto prefix = Stream!int.of(1, 2, 3, 4, 1).peek((int) { ++visited; }).takeWhile((int x) {
        ++checks;
        return x < 3;
    });
    assert(visited == 0 && checks == 0, "takeWhile traversed eagerly");
    assert(prefix.toArray() == [1, 2]);
    assert(visited == 3 && checks == 3, "takeWhile pulled past the first failing element");

    auto spent = Stream!int.of(1, 2);
    spent.findFirst();
    try
    {
        spent.takeWhile((int) => true);
        assert(0, "a spent source must report IllegalStateException");
    }
    catch (IllegalStateException)
    {
    }

    try
    {
        Stream!int.of(1).takeWhile(cast(bool delegate(int) @safe) null);
        assert(0, "missing NullPointerException for a null predicate");
    }
    catch (NullPointerException)
    {
    }
}

@("dropWhile drops the longest matching prefix and keeps the rest")
unittest
{
    assert(Stream!int.of(1, 2, 3, 4, 1).dropWhile((int x) => x < 3).toArray() == [3, 4, 1]);
    assert(Stream!int.of(1, 2, 1).dropWhile((int x) => x < 3).toArray().length == 0);
    assert(Stream!int.of(3, 1).dropWhile((int x) => x < 3).toArray() == [3, 1]);
    assert(Stream!int.empty.dropWhile((int x) => true).toArray().length == 0);

    int visited, checks;
    auto rest = Stream!int.of(1, 2, 3, 4).peek((int) { ++visited; }).dropWhile((int x) {
        ++checks;
        return x < 3;
    });
    assert(visited == 0 && checks == 0, "dropWhile traversed eagerly");
    assert(rest.toArray() == [3, 4]);
    assert(visited == 4 && checks == 3);

    try
    {
        Stream!int.of(1).dropWhile(cast(bool delegate(int) @safe) null);
        assert(0, "missing NullPointerException for a null predicate");
    }
    catch (NullPointerException)
    {
    }
}

@("unordered returns the same sequential stream")
unittest
{
    auto source = Stream!int.of(1, 2, 3);
    assert(source.unordered() is source);
    assert(source.sequential() is source);
}

@("mapToDouble, flatMapToInt, flatMapToLong and flatMapToDouble follow map and flatMap")
unittest
{
    assert(Stream!int.of(1, 2).mapToDouble((int x) => x * 1.5).toArray() == [1.5, 3.0]);
    assert(Stream!string.of("ab", "c").flatMapToInt((string s) => Stream!int.of(cast(int) s.length)).toArray() == [
        2, 1
    ]);
    assert(Stream!int.of(2, 3).flatMapToLong((int x) => Stream!long.of(cast(long) x, cast(long) x * 10)).toArray() == [
        2L, 20L, 3L, 30L
    ]);
    assert(Stream!int.of(1).flatMapToDouble((int) => Stream!double.of(0.5, 1.5)).toArray() == [
        0.5, 1.5
    ]);

    try
    {
        Stream!int.of(1).mapToDouble(cast(double delegate(int) @safe) null);
        assert(0, "missing NullPointerException for a null mapper");
    }
    catch (NullPointerException)
    {
    }
    try
    {
        Stream!int.of(1).flatMapToInt(cast(Stream!int delegate(int) @safe) null);
        assert(0, "missing NullPointerException for a null mapper");
    }
    catch (NullPointerException)
    {
    }
}
