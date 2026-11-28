module stream_collectors_grouping_factory_test;

import flint.java.lang : NullPointerException;
import flint.java.util : LinkedHashMap, List;
import flint.java.util.function_ : Function, Supplier;
import flint.java.util.stream : Collectors, Stream;

@safe:

// Expected values and exception behaviour come from Temurin 21.0.13+9. `groupingBy(classifier, mapFactory,
// downstream)` collects into the exact map `mapFactory` supplies (called once, even for an empty stream, whose
// result is that map unchanged), groups in first-seen order, and finishes each group with `downstream`. The
// downstream is checked when the collector is made (Java reads its supplier then), while the factory and classifier
// are applied lazily: a null factory throws at the start of collection, a null classifier when an element reaches it,
// and a null group key while accumulating.

private alias StringGroups = LinkedHashMap!(int, List!string);
private alias StringGroupsSupplier = Supplier!StringGroups;

@("groupingBy with a map factory collects into the supplied map type in first-seen order")
unittest
{
    auto factory = StringGroupsSupplier.of(() => new StringGroups());
    auto grouped = Stream!string.of("a", "bb", "c", "dd")
        .collect(Collectors.groupingBy((string s) => cast(int) s.length, factory, Collectors.toList()));
    assert(grouped.size() == 2);
    auto keys = grouped.keySet().toArray();
    assert(keys.length == 2 && keys[0] == 1 && keys[1] == 2);
    auto ones = grouped.get(1);
    assert(ones.size() == 2 && ones.get(0) == "a" && ones.get(1) == "c");
    auto twos = grouped.get(2);
    assert(twos.size() == 2 && twos.get(0) == "bb" && twos.get(1) == "dd");
}

@("groupingBy with a map factory calls the factory once, even for an empty stream")
unittest
{
    auto created = 0;
    auto factory = StringGroupsSupplier.of(() { ++created; return new StringGroups(); });
    auto empty = Stream!string.empty().collect(Collectors.groupingBy((string s) => cast(int) s.length,
            factory, Collectors.toList()));
    assert(created == 1);
    assert(empty.isEmpty());
}

@("groupingBy with a null map factory throws NullPointerException even for an empty stream")
unittest
{
    auto collector = Collectors.groupingBy((string s) => cast(int) s.length,
            cast(StringGroupsSupplier) null, Collectors.toList());
    try
    {
        Stream!string.empty().collect(collector);
        assert(0, "a null map factory must throw NullPointerException when collecting");
    }
    catch (NullPointerException)
    {
    }
}

@("groupingBy with a map factory applies a null classifier lazily")
unittest
{
    auto factory = StringGroupsSupplier.of(() => new StringGroups());
    auto collector = Collectors.groupingBy(cast(Function!(string, int)) null, factory, Collectors.toList());
    assert(Stream!string.empty().collect(collector).isEmpty());
    try
    {
        Stream!string.of("a").collect(collector);
        assert(0, "a null classifier must throw NullPointerException when it is applied");
    }
    catch (NullPointerException)
    {
    }
}

@("groupingBy with a map factory rejects a null group key while accumulating")
unittest
{
    auto factory = Supplier!(LinkedHashMap!(string, List!string)).of(() => new LinkedHashMap!(string, List!string)());
    try
    {
        Stream!string.of("a", cast(string) null).collect(Collectors.groupingBy((string s) => s,
                factory, Collectors.toList()));
        assert(0, "a null group key must throw NullPointerException");
    }
    catch (NullPointerException e)
    {
        assert(e.msg == "element cannot be mapped to a null key");
    }
}

@("groupingBy with a map factory finishes each group with a scalar downstream result")
unittest
{
    auto factory = Supplier!(LinkedHashMap!(int, long)).of(() => new LinkedHashMap!(int, long)());
    auto counts = Stream!string.of("a", "bb", "c")
        .collect(Collectors.groupingBy((string s) => cast(int) s.length, factory, Collectors.counting()));
    assert(counts.size() == 2 && counts.get(1) == 2 && counts.get(2) == 1);
}

@("groupingBy with a map factory composes a downstream collector")
unittest
{
    auto factory = StringGroupsSupplier.of(() => new StringGroups());
    auto grouped = Stream!string.of("a", "bb", "c")
        .collect(Collectors.groupingBy((string s) => cast(int) s.length, factory,
                Collectors.mapping((string s) => "x" ~ s, Collectors.toList())));
    assert(grouped.size() == 2);
    auto ones = grouped.get(1);
    assert(ones.size() == 2 && ones.get(0) == "xa" && ones.get(1) == "xc");
    assert(grouped.get(2).get(0) == "xbb");
}

@("groupingBy accepts a D delegate as the map factory")
unittest
{
    auto factory = () => new StringGroups();
    auto byLength = Collectors.groupingBy((string s) => cast(int) s.length, factory, Collectors.toList());
    auto grouped = Stream!string.of("a", "bb").collect(byLength);
    assert(grouped.size() == 2 && grouped.get(2).get(0) == "bb");
}
