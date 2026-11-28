module flint.java.sequenced_test;

import flint.java.lang : UnsupportedOperationException;
import flint.java.util : ArrayList, Collection, LinkedHashMap, LinkedHashSet, List, Map, MapEntry,
    NoSuchElementException, Set, SequencedCollection, SequencedMap, SequencedSet;

@safe:

unittest
{
    auto list = new ArrayList!int([1, 2, 3]);
    List!int view = list.reversed();
    assert(view.toArray() == [3, 2, 1]);
    assert(view.getFirst() == 3);
    assert(view.getLast() == 1);

    assert(view.set(0, 30) == 3);
    assert(list.toArray() == [1, 2, 30]);

    view.add(0, 9);
    assert(list.toArray() == [1, 2, 30, 9]);
    assert(view.toArray() == [9, 30, 2, 1]);

    view.addFirst(7);
    assert(list.toArray() == [1, 2, 30, 9, 7]);
    assert(view.toArray() == [7, 9, 30, 2, 1]);
    assert(view.removeFirst() == 7);
    assert(list.toArray() == [1, 2, 30, 9]);

    assert(view.reversed() is list);
    assert(list.reversed().reversed() is list);
}

unittest
{
    auto list = new ArrayList!int();
    auto view = list.reversed();
    assert(view.isEmpty());
    bool threw;
    try
        view.getFirst();
    catch (NoSuchElementException)
        threw = true;
    assert(threw);

    threw = false;
    try
        view.getLast();
    catch (NoSuchElementException)
        threw = true;
    assert(threw);
}

unittest
{
    auto frozen = List!int.of(1, 2, 3);
    auto view = frozen.reversed();
    assert(view.toArray() == [3, 2, 1]);

    bool threw;
    try
        view.addFirst(0);
    catch (UnsupportedOperationException)
        threw = true;
    assert(threw);

    threw = false;
    try
        view.set(0, 4);
    catch (UnsupportedOperationException)
        threw = true;
    assert(threw);
}

private final class Box
{
    private int value;

    this(int value) pure nothrow @nogc
    {
        this.value = value;
    }
}

unittest
{
    auto a = new Box(1);
    auto b = new Box(2);
    auto c = new Box(3);
    auto list = new ArrayList!Object([a, b, c]);
    List!Object view = list.reversed();
    auto items = view.toArray();
    assert(items.length == 3 && items[0] is c && items[1] is b && items[2] is a);
    view.addFirst(c);
    assert(list.size() == 4 && list.get(3) is c);
    assert(view.getFirst() is c);
    assert(view.reversed() is list);
}

unittest
{
    auto set = new LinkedHashSet!int([1, 2, 3]);
    assert(set.getFirst() == 1);
    assert(set.getLast() == 3);

    set.addFirst(0);
    assert(set.toArray() == [0, 1, 2, 3]);
    set.addFirst(1);
    assert(set.toArray() == [1, 0, 2, 3]);
    set.addLast(0);
    assert(set.toArray() == [1, 2, 3, 0]);

    SequencedSet!int view = set.reversed();
    assert(view.toArray() == [0, 3, 2, 1]);
    assert(view.getFirst() == 0);
    assert(view.getLast() == 1);
    assert(view.equals(cast(Object) set));
    assert(set.equals(cast(Object) view));
    assert(view.hashCode() == set.hashCode());

    view.addFirst(9);
    assert(set.toArray() == [1, 2, 3, 0, 9]);
    assert(view.toArray() == [9, 0, 3, 2, 1]);
    assert(view.removeFirst() == 9);
    assert(set.toArray() == [1, 2, 3, 0]);
    assert(view.reversed() is set);
}

unittest
{
    auto set = new LinkedHashSet!int();
    bool threw;
    try
        set.getFirst();
    catch (NoSuchElementException)
        threw = true;
    assert(threw);
}

unittest
{
    auto a = new Box(1);
    auto b = new Box(2);
    auto c = new Box(3);
    auto set = new LinkedHashSet!Object([a, b]);
    SequencedSet!Object view = set.reversed();
    auto items = view.toArray();
    assert(items.length == 2 && items[0] is b && items[1] is a);
    view.addFirst(c);
    auto ordered = set.toArray();
    assert(ordered.length == 3 && ordered[0] is a && ordered[1] is b && ordered[2] is c);
}

unittest
{
    auto map = new LinkedHashMap!(string, int)();
    map.put("a", 1);
    map.put("b", 2);
    map.put("c", 3);

    assert(map.firstEntry().getKey() == "a");
    assert(map.firstEntry().getValue() == 1);
    assert(map.lastEntry().getKey() == "c");

    auto first = map.firstEntry();
    first.setValue(99);
    assert(map.get("a") == 1, "firstEntry is an unmodifiable copy");

    map.putFirst("c", 3);
    assert(map.keySet().toArray() == ["c", "a", "b"]);
    map.putLast("c", 3);
    assert(map.keySet().toArray() == ["a", "b", "c"]);
    map.putFirst("z", 26);
    assert(map.keySet().toArray() == ["z", "a", "b", "c"]);

    auto polled = map.pollFirstEntry();
    assert(polled.getKey() == "z");
    assert(!map.containsKey("z"));
    polled = map.pollLastEntry();
    assert(polled.getKey() == "c");
    assert(!map.containsKey("c"));
}

unittest
{
    auto map = new LinkedHashMap!(string, int)();
    map.put("a", 1);
    map.put("b", 2);
    map.put("c", 3);

    SequencedMap!(string, int) view = map.reversed();
    assert(view.keySet().toArray() == ["c", "b", "a"]);
    assert(view.entrySet().toArray() == [new MapEntry!(string, int)("c", 3),
        new MapEntry!(string, int)("b", 2), new MapEntry!(string, int)("a", 1)]);
    assert(view.get("b") == 2);
    assert(view.firstEntry().getKey() == "c");
    assert(view.lastEntry().getKey() == "a");
    assert(view.reversed() is map);

    view.put("d", 4);
    assert(map.get("d") == 4);
    view.putFirst("b", 2);
    assert(map.keySet().toArray() == ["a", "c", "d", "b"]);
    assert(view.keySet().toArray() == ["b", "d", "c", "a"]);

    assert(view.sequencedKeySet().toArray() == ["b", "d", "c", "a"]);
    assert(view.sequencedValues().toArray() == [2, 4, 3, 1]);
    auto entries = view.sequencedEntrySet().toArray();
    assert(entries[0].getKey() == "b");
    assert(entries[0].getValue() == 2);
    assert(view.pollFirstEntry().getKey() == "b");
    assert(!map.containsKey("b"));
}

unittest
{
    auto map = new LinkedHashMap!(string, int)();
    SequencedMap!(string, int) view = map.reversed();
    assert(view.firstEntry() is null);
    assert(view.lastEntry() is null);
    assert(view.pollFirstEntry() is null);
    assert(view.pollLastEntry() is null);
}
