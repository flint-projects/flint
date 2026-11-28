module stream_collectors_composition_test;

import flint.java.lang : NullPointerException;
import flint.java.util : List;
import flint.java.util.function_ : Function, Predicate;
import flint.java.util.stream : Collectors, Stream;

@safe:

// Expected values and exception behaviour come from Temurin 21.0.13+9. The composed collectors hold a downstream
// collector and forward to its supply/accumulate/finish, so no nominal `Collector` is involved. Java checks the
// downstream argument (and `collectingAndThen`'s finisher) when the composed collector is made and applies the
// mapped element's function or predicate lazily. `groupingBy` rejects a null group key and keeps first-seen group
// order (Java's map order is unspecified).

@("mapping maps each element before the downstream collector")
unittest
{
    auto lengths = Stream!string.of("a", "bb")
        .collect(Collectors.mapping((string s) => cast(int) s.length, Collectors.toList()));
    assert(lengths.size() == 2 && lengths.get(0) == 1 && lengths.get(1) == 2);
    assert(Stream!string.empty().collect(Collectors.mapping((string s) => cast(int) s.length,
            Collectors.toList())).isEmpty());
}

@("mapping allows a null mapped value for a downstream that does")
unittest
{
    auto nulls = Stream!string.of("a", "b").collect(Collectors.mapping((string s) {
            cast(void) s;
            return cast(string) null;
        }, Collectors.toList()));
    assert(nulls.size() == 2 && nulls.get(0) is null && nulls.get(1) is null);
}

@("mapping applies a null mapper lazily")
unittest
{
    auto mapping = Collectors.mapping(cast(Function!(string, int)) null, Collectors.toList());
    assert(Stream!string.empty().collect(mapping).isEmpty());
    try
    {
        Stream!string.of("a").collect(mapping);
        assert(0, "a null mapper must throw NullPointerException when it is applied");
    }
    catch (NullPointerException)
    {
    }
}

@("filtering keeps only the elements the predicate matches")
unittest
{
    auto evens = Stream!int.of(1, 2, 3, 4).collect(Collectors.filtering((int value) => value % 2 == 0,
            Collectors.toList()));
    assert(evens.size() == 2 && evens.get(0) == 2 && evens.get(1) == 4);
    auto odds = Stream!int.of(1, 3).collect(Collectors.filtering((int value) => value % 2 == 0, Collectors.toList()));
    assert(odds.isEmpty());
    auto empty = Stream!int.empty().collect(Collectors.filtering((int value) => value % 2 == 0, Collectors.toList()));
    assert(empty.isEmpty());
}

@("filtering applies a null predicate lazily")
unittest
{
    auto filtering = Collectors.filtering(cast(Predicate!int) null, Collectors.toList());
    assert(Stream!int.empty().collect(filtering).isEmpty());
    try
    {
        Stream!int.of(1).collect(filtering);
        assert(0, "a null predicate must throw NullPointerException when it is applied");
    }
    catch (NullPointerException)
    {
    }
}

@("collectingAndThen applies the finisher to the downstream result")
unittest
{
    auto sizes = Collectors.collectingAndThen(Collectors.toList(), (List!string list) => cast(int) list.size());
    assert(Stream!string.of("a", "bb", "ccc").collect(sizes) == 3);
    assert(Stream!string.empty().collect(sizes) == 0);
}

@("collectingAndThen checks the finisher when the collector is made")
unittest
{
    try
    {
        Collectors.collectingAndThen(Collectors.toList(), cast(Function!(List!string, int)) null);
        assert(0, "a null finisher must throw NullPointerException when the collector is made");
    }
    catch (NullPointerException)
    {
    }
}

@("groupingBy(classifier, downstream) collects each group with the downstream collector")
unittest
{
    auto counts = Stream!string.of("a", "bb", "c", "dd")
        .collect(Collectors.groupingBy((string s) => cast(int) s.length, Collectors.counting()));
    assert(counts.size() == 2 && counts.get(1) == 2 && counts.get(2) == 2);
    auto keys = counts.keySet().toArray();
    assert(keys.length == 2 && keys[0] == 1 && keys[1] == 2);
}

@("groupingBy composes a downstream mapping and keeps first-seen group order")
unittest
{
    auto grouped = Stream!string.of("a", "bb", "c")
        .collect(Collectors.groupingBy((string s) => cast(int) s.length,
                Collectors.mapping((string s) => "x" ~ s, Collectors.toList())));
    assert(grouped.size() == 2);
    auto ones = grouped.get(1);
    assert(ones.size() == 2 && ones.get(0) == "xa" && ones.get(1) == "xc");
    assert(grouped.get(2).get(0) == "xbb");
}

@("groupingBy of an empty stream is empty")
unittest
{
    assert(Stream!string.empty().collect(Collectors.groupingBy((string s) => cast(int) s.length,
            Collectors.toList())).isEmpty());
}

@("groupingBy composes over another groupingBy")
unittest
{
    auto inner = Collectors.groupingBy((string s) => s[0 .. 1]);
    auto byLength = Collectors.groupingBy((string s) => cast(int) s.length, inner);
    auto nested = Stream!string.of("a", "bb", "b", "cc").collect(byLength);
    assert(nested.size() == 2);
    auto ones = nested.get(1);
    assert(ones.size() == 2 && ones.get("a").size() == 1 && ones.get("a").get(0) == "a");
    assert(ones.get("b").get(0) == "b");
    auto twos = nested.get(2);
    assert(twos.size() == 2 && twos.get("b").get(0) == "bb" && twos.get("c").get(0) == "cc");
}

@("groupingBy rejects a null group key while accumulating")
unittest
{
    try
    {
        Stream!string.of("a", cast(string) null).collect(Collectors.groupingBy((string s) => s, Collectors.toList()));
        assert(0, "a null group key must throw NullPointerException");
    }
    catch (NullPointerException e)
    {
        assert(e.msg == "element cannot be mapped to a null key");
    }
}

@("groupingBy applies a null classifier lazily")
unittest
{
    auto grouping = Collectors.groupingBy(cast(Function!(string, int)) null, Collectors.toList());
    assert(Stream!string.empty().collect(grouping).isEmpty());
    try
    {
        Stream!string.of("a").collect(grouping);
        assert(0, "a null classifier must throw NullPointerException when it is applied");
    }
    catch (NullPointerException)
    {
    }
}

@("a composed collector applies over a D array")
unittest
{
    auto lengths = Collectors.mapping((string s) => cast(int) s.length, Collectors.toList());
    auto list = lengths.apply(["a", "bb", "ccc"]);
    assert(list.size() == 3 && list.get(2) == 3);
}
