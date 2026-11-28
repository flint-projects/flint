module stream_collectors_to_collection_test;

import flint.java.lang : NullPointerException;
import flint.java.util : ArrayList, LinkedHashSet;
import flint.java.util.function_ : Supplier;
import flint.java.util.stream : Collectors, Stream;

@safe:

// Expected values and exception behaviour come from Temurin 21.0.13+9. `toCollection` collects into the exact
// collection the factory supplies, calling it once when collection starts; a null factory throws then, even for an
// empty stream.

@("toCollection collects into the supplied list, keeping every element and its order")
unittest
{
    auto factory = Supplier!(ArrayList!string).of(() => new ArrayList!string());
    auto list = Stream!string.of("a", "bb", "a").collect(Collectors.toCollection(factory));
    assert(list.size() == 3);
    assert(list.get(0) == "a" && list.get(1) == "bb" && list.get(2) == "a");
}

@("toCollection collects into a set that removes duplicates in insertion order")
unittest
{
    auto factory = Supplier!(LinkedHashSet!string).of(() => new LinkedHashSet!string());
    auto set = Stream!string.of("a", "bb", "a").collect(Collectors.toCollection(factory));
    assert(set.size() == 2);
    auto items = set.toArray();
    assert(items.length == 2 && items[0] == "a" && items[1] == "bb");
}

@("toCollection calls the factory once and returns the supplied empty collection for an empty stream")
unittest
{
    auto created = 0;
    auto factory = Supplier!(ArrayList!string).of(() { ++created; return new ArrayList!string(); });
    auto list = Stream!string.empty().collect(Collectors.toCollection(factory));
    assert(created == 1);
    assert(list.isEmpty());
}

@("toCollection accepts a D delegate as the factory")
unittest
{
    auto list = Stream!string.of("a", "bb").collect(Collectors.toCollection(() => new ArrayList!string()));
    assert(list.size() == 2 && list.get(0) == "a" && list.get(1) == "bb");
}

@("toCollection applies a null factory lazily")
unittest
{
    auto collector = Collectors.toCollection(cast(Supplier!(ArrayList!string)) null);
    try
    {
        Stream!string.empty().collect(collector);
        assert(0, "a null factory must throw NullPointerException when collection starts");
    }
    catch (NullPointerException)
    {
    }
}

@("toCollection returns the factory's null collection for an empty stream and rejects it on the first element")
unittest
{
    auto nullFactory = Supplier!(ArrayList!string).of(() => null);
    assert(Stream!string.empty().collect(Collectors.toCollection(nullFactory)) is null);
    try
    {
        Stream!string.of("a").collect(Collectors.toCollection(nullFactory));
        assert(0, "a null collection must throw NullPointerException when an element is added");
    }
    catch (NullPointerException)
    {
    }
}
