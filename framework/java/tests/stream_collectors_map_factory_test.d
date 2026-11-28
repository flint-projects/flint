module stream_collectors_map_factory_test;

import flint.java.lang : NullPointerException;
import flint.java.util : LinkedHashMap;
import flint.java.util.function_ : BinaryOperator, Function, Supplier;
import flint.java.util.stream : Collectors, Stream;

@safe:

// Expected values and exception behaviour come from Temurin 21.0.13+9. `toMap(keyMapper, valueMapper,
// mergeFunction, mapFactory)` collects into the exact map `mapFactory` supplies (called once, even for an empty
// stream, whose result is that map unchanged), merges a duplicate key with `mergeFunction` in encounter order, and
// removes the key when the merge result is null. The factory, both mappers and the merge function are unchecked when
// the collector is made and applied lazily: a null factory throws at the start of collection, while a null mapper,
// value or merge function throws only when an element reaches it.

private alias StringMap = LinkedHashMap!(int, string);
private alias StringMapSupplier = Supplier!StringMap;

@("toMap with a map factory collects into the map type the factory supplies")
unittest
{
    auto factory = StringMapSupplier.of(() => new StringMap());
    auto merged = Stream!string.of("a", "bb", "cc").collect(Collectors.toMap((string s) => cast(int) s.length,
            (string s) => s, (string x, string y) => x ~ "/" ~ y, factory));
    assert(merged.size() == 2);
    assert(merged.get(1) == "a");
    assert(merged.get(2) == "bb/cc");
    auto keys = merged.keySet().toArray();
    assert(keys.length == 2 && keys[0] == 1 && keys[1] == 2);
}

@("toMap with a map factory calls the factory once and returns its instance, even for an empty stream")
unittest
{
    auto created = 0;
    auto factory = StringMapSupplier.of(() {
        ++created;
        auto map = new StringMap();
        map.put(0, "seed");
        return map;
    });
    auto empty = Stream!string.empty().collect(Collectors.toMap((string s) => cast(int) s.length,
            (string s) => s, (string x, string y) => x ~ y, factory));
    assert(created == 1);
    assert(empty.size() == 1 && empty.get(0) == "seed");
}

@("toMap with a null map factory throws NullPointerException even for an empty stream")
unittest
{
    auto collector = Collectors.toMap((string s) => cast(int) s.length, (string s) => s, (string x,
            string _) => x, cast(StringMapSupplier) null);
    try
    {
        Stream!string.empty().collect(collector);
        assert(0, "a null map factory must throw NullPointerException when collecting");
    }
    catch (NullPointerException)
    {
    }
}

@("toMap with a map factory applies a null keyMapper lazily")
unittest
{
    auto factory = StringMapSupplier.of(() => new StringMap());
    auto collector = Collectors.toMap(cast(Function!(string, int)) null, (string s) => s, (string x,
            string _) => x, factory);
    assert(Stream!string.empty().collect(collector).isEmpty());
    try
    {
        Stream!string.of("a").collect(collector);
        assert(0, "a null keyMapper must throw NullPointerException when it is applied");
    }
    catch (NullPointerException)
    {
    }
}

@("toMap with a map factory applies a null valueMapper lazily")
unittest
{
    auto factory = StringMapSupplier.of(() => new StringMap());
    auto collector = Collectors.toMap((string s) => cast(int) s.length, cast(Function!(string,
            string)) null, (string x, string _) => x, factory);
    assert(Stream!string.empty().collect(collector).isEmpty());
    try
    {
        Stream!string.of("a").collect(collector);
        assert(0, "a null valueMapper must throw NullPointerException when it is applied");
    }
    catch (NullPointerException)
    {
    }
}

@("toMap with a map factory checks the merge function and value lazily")
unittest
{
    auto factory = StringMapSupplier.of(() => new StringMap());
    auto nullMerge = Collectors.toMap((string s) => cast(int) s.length, (string s) => s,
            cast(BinaryOperator!string) null, factory);
    assert(Stream!string.empty().collect(nullMerge).isEmpty());
    try
    {
        Stream!string.of("a").collect(nullMerge);
        assert(0, "a null mergeFunction must throw NullPointerException on the first element");
    }
    catch (NullPointerException)
    {
    }

    auto nullValue = Collectors.toMap((string s) => cast(int) s.length, (string s) {
        cast(void) s;
        return cast(string) null;
    }, (string x, string _) => x, factory);
    try
    {
        Stream!string.of("a").collect(nullValue);
        assert(0, "a null value must throw NullPointerException on the first element");
    }
    catch (NullPointerException)
    {
    }
}

@("toMap with a map factory removes a key whose merge result is null")
unittest
{
    auto factory = StringMapSupplier.of(() => new StringMap());
    auto removed = Stream!string.of("a", "b").collect(Collectors.toMap((string s) => 1,
            (string s) => s, (string x, string y) {
            cast(void) x;
            cast(void) y;
            return cast(string) null;
        }, factory));
    assert(removed.isEmpty());
}

@("toMap accepts a D delegate as the map factory")
unittest
{
    auto merged = Stream!string.of("a", "bb").collect(Collectors.toMap((string s) => cast(int) s.length,
            (string s) => s, (string x, string _) => x, () => new StringMap()));
    assert(merged.size() == 2 && merged.get(2) == "bb");
}
