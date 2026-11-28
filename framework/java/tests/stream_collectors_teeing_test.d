module stream_collectors_teeing_test;

import flint.java.lang : NullPointerException, valueOf;
import flint.java.util.function_ : BiFunction;
import flint.java.util.stream : Collectors, Stream;

@safe:

// Expected values and exception behaviour come from Temurin 21.0.13+9. `teeing(downstream1, downstream2, merger)`
// feeds every element to both downstream collectors, finishes both, then applies the merger to the two results. All
// three arguments are checked when the collector is made.

@("teeing collects every element with both downstream collectors and merges their results")
unittest
{
    const summary = Stream!string.of("a", "bb", "c")
        .collect(Collectors.teeing(Collectors.counting(), Collectors.joining(","), (long count,
                string text) => valueOf(count) ~ ":" ~ text));
    assert(summary == "3:a,bb,c");
}

@("teeing merges scalar results in the merger's own type")
unittest
{
    auto total = Stream!string.of("a", "bb", "c")
        .collect(Collectors.teeing(Collectors.summingInt((string s) => cast(int) s.length),
                Collectors.counting(), (long length, long count) => length + count));
    assert(total == 7);
}

@("teeing finishes both empty downstreams for an empty stream")
unittest
{
    const summary = Stream!string.empty().collect(Collectors.teeing(Collectors.counting(),
            Collectors.joining(","), (long count, string text) => valueOf(count) ~ ":" ~ text));
    assert(summary == "0:");
}

@("teeing supplies both downstream containers before the first element")
unittest
{
    auto supplied = 0;
    auto collector = Collectors.teeing(new NullableCounter(() { ++supplied; return 0L; }), new NullableCounter(() {
            ++supplied;
            return 0L;
        }), (long left, long right) => left + right);
    assert(supplied == 0);
    const total = Stream!string.of("a", "bb").collect(collector);
    assert(supplied == 2);
    assert(total == 4);
}

@("teeing applies the merger once")
unittest
{
    auto calls = 0;
    auto collector = Collectors.teeing(Collectors.counting(), Collectors.counting(), (long left, long right) {
        ++calls;
        return left + right;
    });
    assert(Stream!string.of("a", "bb").collect(collector) == 4);
    assert(calls == 1);
}

@("teeing rejects a null first downstream when the collector is made")
unittest
{
    try
    {
        Collectors.teeing(cast(NullableCounter) null, Collectors.counting(), (long l, long r) => l + r);
        assert(0, "a null first downstream must throw NullPointerException when the collector is made");
    }
    catch (NullPointerException)
    {
    }
}

@("teeing rejects a null second downstream when the collector is made")
unittest
{
    try
    {
        Collectors.teeing(Collectors.counting(), cast(NullableCounter) null, (long l, long r) => l + r);
        assert(0, "a null second downstream must throw NullPointerException when the collector is made");
    }
    catch (NullPointerException)
    {
    }
}

@("teeing rejects a null merger when the collector is made")
unittest
{
    try
    {
        Collectors.teeing(Collectors.counting(), Collectors.counting(), cast(BiFunction!(long, long, long)) null);
        assert(0, "a null merger must throw NullPointerException when the collector is made");
    }
    catch (NullPointerException)
    {
    }
}

private final class NullableCounter
{
    private long delegate() @safe supplier;

    this(long delegate() @safe supplier)
    {
        this.supplier = supplier;
    }

    long supply(E)()
    {
        return supplier();
    }

    void accumulate(E)(ref long count, E _)
    {
        count++;
    }

    long finish(ref long count)
    {
        return count;
    }
}
