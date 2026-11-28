module stream_collectors_unmodifiable_map_test;

import flint.java.lang : IllegalStateException, NullPointerException, UnsupportedOperationException;
import flint.java.util.stream : Collectors, Stream;

@safe:

// Expected values, exception types and orders come from Temurin 21.0.13+9. `toMap`'s accumulator runs Java's
// `Map.merge` per element, so a null value or merge function throws before the key is looked at and a null merge
// result removes the key. `toUnmodifiableMap` checks its arguments at construction, merges or rejects duplicates as
// each element is read and copies the accumulated map at the end, where `Map.copyOf` rejects a null key.

private alias MergeFn = string delegate(string, string) @safe;

private string nullMerge(string existing, string added)
{
    assert(existing == "a");
    assert(added == "b");
    return null;
}

private void countElement(string element)
{
    cast(void) element;
}

@("toMap merges a duplicate key with mergeFunction in encounter order")
unittest
{
    auto merged = Stream!string.of("a", "bb", "cc").collect(Collectors.toMap((string s) => s.length,
            (string s) => s, (string a, string b) => a ~ "/" ~ b));
    assert(merged.size() == 2);
    assert(merged.get(1) == "a");
    assert(merged.get(2) == "bb/cc");
}

@("toMap removes a key whose mergeFunction returns null")
unittest
{
    auto merged = Stream!string.of("a", "b").collect(Collectors.toMap((string s) => 1, (string s) => s, &nullMerge));
    assert(merged.isEmpty());
}

@("toMap throws NullPointerException for a null value before the merge")
unittest
{
    auto visited = 0;
    try
    {
        Stream!string.of("a", "b").peek((string e) { countElement(e); ++visited; }).collect(
                Collectors.toMap((string s) => s, (string s) => s == "b" ? cast(string) null : s,
                (string a, string b) => a ~ b));
        assert(false);
    }
    catch (NullPointerException e)
    {
        assert(e.msg.length == 0);
    }
    assert(visited == 2);
}

@("toMap throws NullPointerException for a null mergeFunction on the first element")
unittest
{
    try
    {
        Stream!string.of("a").collect(Collectors.toMap((string s) => s, (string s) => s, cast(MergeFn) null));
        assert(false);
    }
    catch (NullPointerException e)
    {
        assert(e.msg.length == 0);
    }
    // An empty stream never calls the merge function.
    auto empty = Stream!string.empty().collect(Collectors.toMap((string s) => s, (string s) => s, cast(MergeFn) null));
    assert(empty.isEmpty());
}

@("toUnmodifiableSet removes duplicates and rejects a null after accumulating every element")
unittest
{
    auto set = Stream!string.of("a", "b", "a").collect(Collectors.toUnmodifiableSet());
    assert(set.size() == 2);
    assert(set.contains("a"));
    assert(set.contains("b"));
    try
    {
        set.add("c");
        assert(false);
    }
    catch (UnsupportedOperationException)
    {
    }
    assert(Stream!string.empty().collect(Collectors.toUnmodifiableSet()).isEmpty());

    auto visited = 0;
    try
    {
        Stream!string.of("a", null, "b").peek((string e) { countElement(e); ++visited; }).collect(
                Collectors.toUnmodifiableSet());
        assert(false);
    }
    catch (NullPointerException e)
    {
        assert(e.msg.length == 0);
    }
    assert(visited == 3);
}

@("toUnmodifiableMap copies into an unmodifiable map and rejects nulls at Java's points")
unittest
{
    auto unmodifiable = Collectors.toUnmodifiableMap((string s) => s.length, (string s) => s);
    auto map = Stream!string.of("a", "bb").collect(unmodifiable);
    assert(map.size() == 2);
    assert(map.get(1) == "a");
    assert(map.get(2) == "bb");
    try
    {
        map.put(3, "ccc");
        assert(false);
    }
    catch (UnsupportedOperationException)
    {
    }

    try
    {
        Stream!string.of("a").collect(Collectors.toUnmodifiableMap((string s) => nullKey(s), (string s) => s));
        assert(false);
    }
    catch (NullPointerException e)
    {
        assert(e.msg.length == 0);
    }
    try
    {
        Stream!string.of("a").collect(Collectors.toUnmodifiableMap((string s) => s, (string s) => nullValue(s)));
        assert(false);
    }
    catch (NullPointerException e)
    {
        assert(e.msg.length == 0);
    }
}

private string nullKey(string key)
{
    cast(void) key;
    return null;
}

private string nullValue(string value)
{
    cast(void) value;
    return null;
}

@("toUnmodifiableMap reports a duplicate key with Java's message")
unittest
{
    try
    {
        Stream!string.of("b", "a").collect(Collectors.toUnmodifiableMap((string _) => 1, (string s) => s));
        assert(false);
    }
    catch (IllegalStateException e)
    {
        assert(e.msg == "Duplicate key 1 (attempted merging values b and a)");
    }
}

@("toUnmodifiableMap checks keyMapper, valueMapper and mergeFunction at construction")
unittest
{
    try
    {
        Collectors.toUnmodifiableMap(cast(string delegate(string) @safe) null, (string s) => s);
        assert(false);
    }
    catch (NullPointerException e)
    {
        assert(e.msg == "keyMapper");
    }
    try
    {
        Collectors.toUnmodifiableMap((string s) => s, cast(string delegate(string) @safe) null);
        assert(false);
    }
    catch (NullPointerException e)
    {
        assert(e.msg == "valueMapper");
    }
    try
    {
        Collectors.toUnmodifiableMap((string s) => s, (string s) => s, cast(MergeFn) null);
        assert(false);
    }
    catch (NullPointerException e)
    {
        assert(e.msg == "mergeFunction");
    }
}

@("toUnmodifiableMap merges duplicates and removes a key whose merge result is null")
unittest
{
    auto merged = Stream!string.of("a", "b").collect(Collectors.toUnmodifiableMap((string _) => 1,
            (string s) => s, (string a, string b) => a ~ b));
    assert(merged.size() == 1);
    assert(merged.get(1) == "ab");

    auto removed = Stream!string.of("a", "b").collect(Collectors.toUnmodifiableMap((string _) => 1,
            (string s) => s, &nullMerge));
    assert(removed.isEmpty());

    try
    {
        Stream!string.of("a").collect(Collectors.toUnmodifiableMap((string s) => nullKey(s),
                (string s) => s, (string a, string b) => a ~ b));
        assert(false);
    }
    catch (NullPointerException e)
    {
        assert(e.msg.length == 0);
    }
}
