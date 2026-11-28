module stream_distinct_array_test;

import flint.engine.aot.any : Any;
import flint.java.util : ArrayList, List;
import flint.java.util.stream : Stream;

@safe:

// Temurin 21.0.13+9: Stream.distinct() for a reference stream uses equals/hashCode, and Object.equals on an array is
// reference identity. Two distinct arrays with equal contents are both kept, in encounter order, and the same array
// object is kept once (Java's List<Object[]> keeps each row as its own array object).

unittest
{
    int[] first = [1, 2];
    int[] second = [1, 2];
    int[] third = [3];
    auto kept = Stream!(int[]).of(first, second, third).distinct().toArray();
    assert(kept.length == 3, "distinct merged equal-content arrays");
    assert(kept[0] is first && kept[1] is second && kept[2] is third);
}

unittest
{
    int[] row = [1, 2];
    auto iterator = Stream!(int[]).of(row, row).distinct().iterator();
    assert(iterator.hasNext() && iterator.next() is row);
    assert(!iterator.hasNext(), "distinct kept the same array object twice");
}

unittest
{
    List!(Any[]) rows = new ArrayList!(Any[]);
    rows.add([Any.of(1), Any.of("a")]);
    rows.add([Any.of(1), Any.of("a")]);
    rows.add([Any.of(2)]);
    assert(rows.stream().distinct().count() == 3, "distinct merged equal-content object arrays");
}
