module stream_collectors_partitioning_test;

import flint.java.lang : NullPointerException;
import flint.java.util.function_ : Predicate;
import flint.java.util.stream : Collectors, Stream;

@safe:

// Expected values and exception behaviour come from Temurin 21.0.13+9. `partitioningBy` always returns both the
// `false` and `true` keys, in that order, an empty partition holding the downstream's empty result. The predicate is
// applied lazily (a null one throws only when an element reaches it), while a null downstream is checked when the
// collector is made.

@("partitioningBy splits the elements into the false and true lists, in false-then-true order")
unittest
{
    auto isOne = (string s) => s.length == 1;
    auto grouped = Stream!string.of("a", "bb", "c", "dd").collect(Collectors.partitioningBy(isOne));
    assert(grouped.size() == 2);
    auto keys = grouped.keySet().toArray();
    assert(keys.length == 2 && keys[0] == false && keys[1] == true);
    auto ones = grouped.get(true);
    assert(ones.size() == 2 && ones.get(0) == "a" && ones.get(1) == "c");
    auto twos = grouped.get(false);
    assert(twos.size() == 2 && twos.get(0) == "bb" && twos.get(1) == "dd");
}

@("partitioningBy keeps both keys, as empty lists, for an empty stream")
unittest
{
    auto grouped = Stream!string.empty().collect(Collectors.partitioningBy((string s) => s.length == 1));
    assert(grouped.size() == 2);
    assert(grouped.get(false).isEmpty());
    assert(grouped.get(true).isEmpty());
}

@("partitioningBy reduces each partition with the downstream collector")
unittest
{
    auto counts = Stream!string.of("a", "bb", "c")
        .collect(Collectors.partitioningBy((string s) => s.length == 1, Collectors.counting()));
    assert(counts.size() == 2);
    auto keys = counts.keySet().toArray();
    assert(keys.length == 2 && keys[0] == false && keys[1] == true);
    assert(counts.get(false) == 1);
    assert(counts.get(true) == 2);
}

@("partitioningBy finishes an empty partition with the downstream's empty result")
unittest
{
    auto counts = Stream!string.empty().collect(Collectors.partitioningBy((string s) => s.length == 1,
            Collectors.counting()));
    assert(counts.size() == 2 && counts.get(false) == 0 && counts.get(true) == 0);
}

@("partitioningBy composes a downstream collector")
unittest
{
    auto grouped = Stream!string.of("a", "bb", "c")
        .collect(Collectors.partitioningBy((string s) => s.length == 1,
                Collectors.mapping((string s) => "x" ~ s, Collectors.toList())));
    auto ones = grouped.get(true);
    assert(ones.size() == 2 && ones.get(0) == "xa" && ones.get(1) == "xc");
    auto twos = grouped.get(false);
    assert(twos.size() == 1 && twos.get(0) == "xbb");
}

@("partitioningBy applies a null predicate lazily")
unittest
{
    auto collector = Collectors.partitioningBy(cast(Predicate!string) null);
    auto grouped = Stream!string.empty().collect(collector);
    assert(grouped.size() == 2);
    try
    {
        Stream!string.of("a").collect(collector);
        assert(0, "a null predicate must throw NullPointerException when it is applied");
    }
    catch (NullPointerException)
    {
    }
}

@("partitioningBy rejects a null downstream when the collector is made")
unittest
{
    try
    {
        Collectors.partitioningBy((string s) => s.length == 1, cast(NullableCounter) null);
        assert(0, "a null downstream must throw NullPointerException when the collector is made");
    }
    catch (NullPointerException)
    {
    }
}

@("partitioningBy accepts a D delegate as the predicate")
unittest
{
    bool isShort(string s)
    {
        return s.length == 1;
    }

    auto grouped = Stream!string.of("a", "bb").collect(Collectors.partitioningBy(&isShort));
    assert(grouped.get(true).size() == 1 && grouped.get(true).get(0) == "a");
    assert(grouped.get(false).size() == 1 && grouped.get(false).get(0) == "bb");
}

private final class NullableCounter
{
    long supply(E)()
    {
        return 0;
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
