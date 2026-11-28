module stream_collectors_reductions_test;

import flint.java.lang : NullPointerException;
import flint.java.util : Comparator;
import flint.java.util.function_ : BinaryOperator, ToIntFunction, ToLongFunction;
import flint.java.util.stream : Collectors, Stream;

@safe:

private string nullFold(string left, string right)
{
    cast(void) left;
    cast(void) right;
    return null;
}

// Expected values and exception behaviour come from Temurin 21.0.13+9. `minBy`/`maxBy` check their comparator when
// the collector is made and finish with `Optional.ofNullable`, so a lone null element is empty. `reducing(op)` never
// checks `op` at construction: a null op fails only when a second element is folded, and a fold result of null
// finishes as empty. `summing*`/`averaging*` apply the mapper lazily and wrap integer sums as Java's `int`/`long` do.

@("minBy and maxBy fold with the comparator in encounter order")
unittest
{
    int comparisons;
    auto byValue = Comparator!int.of((int left, int right) {
        ++comparisons;
        return (left > right) - (left < right);
    });
    auto least = Stream!int.of(3, 1, 2).collect(Collectors.minBy(byValue));
    assert(least.isPresent() && least.get() == 1);
    assert(comparisons == 2);
    comparisons = 0;
    auto greatest = Stream!int.of(3, 1, 2).collect(Collectors.maxBy(byValue));
    assert(greatest.isPresent() && greatest.get() == 3);
    assert(comparisons == 2);
}

@("minBy and maxBy of an empty stream are empty")
unittest
{
    auto byValue = Comparator!int.of((int left, int right) => (left > right) - (left < right));
    assert(Stream!int.empty().collect(Collectors.minBy(byValue)).isEmpty());
    assert(Stream!int.empty().collect(Collectors.maxBy(byValue)).isEmpty());
}

@("minBy rejects a null comparator when the collector is made")
unittest
{
    try
    {
        Collectors.minBy(cast(Comparator!int) null);
        assert(0, "a null comparator must throw NullPointerException");
    }
    catch (NullPointerException e)
    {
        assert(e.msg is null);
    }
    try
    {
        Collectors.maxBy(cast(Comparator!int) null);
        assert(0, "a null comparator must throw NullPointerException");
    }
    catch (NullPointerException e)
    {
        assert(e.msg is null);
    }
}

@("minBy of a lone null element is empty without comparing")
unittest
{
    bool compared;
    auto comparator = Comparator!string.of((string left, string right) {
        cast(void) left;
        cast(void) right;
        compared = true;
        return 0;
    });
    auto least = Stream!string.ofArray([cast(string) null]).collect(Collectors.minBy(comparator));
    assert(least.isEmpty());
    assert(!compared);
}

@("reducing(op) folds left, and an empty stream is empty")
unittest
{
    auto folded = Stream!string.of("a", "b", "c").collect(Collectors.reducing((string left,
            string right) => "(" ~ left ~ right ~ ")"));
    assert(folded.isPresent() && folded.get() == "((ab)c)");
    auto single = Stream!string.of("a").collect(Collectors.reducing((string left, string right) => left ~ right));
    assert(single.isPresent() && single.get() == "a");
    assert(Stream!string.empty().collect(Collectors.reducing((string left, string right) => left ~ right)).isEmpty());
}

@("reducing(op) applies a null op lazily, and a null fold result is empty")
unittest
{
    auto nullOp = Collectors.reducing(cast(BinaryOperator!string) null);
    assert(Stream!string.empty().collect(nullOp).isEmpty());
    auto single = Stream!string.of("a").collect(nullOp);
    assert(single.isPresent() && single.get() == "a");
    try
    {
        Stream!string.of("a", "b").collect(nullOp);
        assert(0, "folding a second element with a null op must throw NullPointerException");
    }
    catch (NullPointerException)
    {
    }
    auto nulled = Stream!string.of("a", "b").collect(Collectors.reducing(&nullFold));
    assert(nulled.isEmpty());
}

@("reducing(identity, op) seeds from identity, even when empty")
unittest
{
    assert(Stream!string.empty().collect(Collectors.reducing("seed", (string left,
            string right) => left ~ right)) == "seed");
    assert(Stream!string.of("a", "b").collect(Collectors.reducing("seed", (string left,
            string right) => "[" ~ left ~ "|" ~ right ~ "]")) == "[[seed|a]|b]");
    assert(Stream!string.empty().collect(Collectors.reducing(cast(string) null, (string left,
            string right) => left ~ right)) is null);
}

@("reducing(identity, mapper, op) maps before folding")
unittest
{
    immutable total = Stream!string.of("a", "bb").collect(Collectors.reducing(0,
            (string s) => s.length, (int left, int right) => left + right));
    assert(total == 3);
}

@("summingInt and summingLong wrap on overflow as Java does")
unittest
{
    assert(Stream!string.empty().collect(Collectors.summingInt((string s) => s.length)) == 0);
    assert(Stream!string.of("a", "bb").collect(Collectors.summingInt((string s) => s.length)) == 3);
    assert(Stream!int.of(int.max, 1).collect(Collectors.summingInt((int value) => value)) == int.min);
    assert(Stream!long.of(long.max, 1L).collect(Collectors.summingLong((long value) => value)) == long.min);
}

@("averagingInt and averagingLong divide the wrapped sum by the count")
unittest
{
    assert(Stream!string.empty().collect(Collectors.averagingInt((string s) => s.length)) == 0.0);
    assert(Stream!string.of("a", "bb", "ccc").collect(Collectors.averagingInt((string s) => s.length)) == 2.0);
    assert(Stream!int.of(int.max, int.max).collect(Collectors.averagingInt((int value) => value)) == 2.147483647e9);
    assert(Stream!long.of(long.max, long.max, long.max)
            .collect(Collectors.averagingLong((long value) => value)) == 3.0744573456182584e18);
}

@("summing and averaging apply a null mapper lazily")
unittest
{
    auto nullIntMapper = Collectors.summingInt(cast(ToIntFunction!string) null);
    assert(Stream!string.empty().collect(nullIntMapper) == 0);
    try
    {
        Stream!string.of("a").collect(nullIntMapper);
        assert(0, "a null mapper must throw NullPointerException when it is applied");
    }
    catch (NullPointerException)
    {
    }
    auto nullLongMapper = Collectors.averagingLong(cast(ToLongFunction!string) null);
    assert(Stream!string.empty().collect(nullLongMapper) == 0.0);
    try
    {
        Stream!string.of("a").collect(nullLongMapper);
        assert(0, "a null mapper must throw NullPointerException when it is applied");
    }
    catch (NullPointerException)
    {
    }
}
