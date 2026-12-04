// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/// Java's array checks for porter-translated bodies (rulebook B31): an index outside the array throws
/// `ArrayIndexOutOfBoundsException` with the JVM's detail and a negative size throws `NegativeArraySizeException`, as
/// JLS 15.10 says, before D's own bounds check (which stays on) could stop the program with a `RangeError`.
module flint.java.internal.arrays;

import flint.engine.aot.text : decimal;
import flint.java.lang.arrayindexoutofboundsexception : ArrayIndexOutOfBoundsException;
import flint.java.lang.negativearraysizeexception : NegativeArraySizeException;

@safe:

/// `index` when it is inside an array of `length` elements.
int checkIndex(int index, size_t length) pure
{
    if (cast(uint) index >= length)
        indexOutOfBounds(index, length);
    return index;
}

/// `size` as an array length when it is not negative.
size_t checkSize(int size) pure
{
    if (size < 0)
        negativeSize(size);
    return size;
}

pragma(inline, false) private noreturn indexOutOfBounds(int index, size_t length) pure
{
    throw arrayIndexOutOfBounds(index, cast(int) length);
}

/++
The JVM's detail for an implicit array access that is out of bounds: `Index N out of bounds for length M`, as
`Preconditions.outOfBoundsCheckIndex` builds it. Java has no factory for it (the JVM throws it), so the engines and
the ports that check an array bound explicitly use this where Java's own array access would throw. Before cutover 2
(ADR-038) it was the hand `ArrayIndexOutOfBoundsException.forArrayIndex`; the compiled class has Java's members only.
+/
ArrayIndexOutOfBoundsException arrayIndexOutOfBounds(int index, int length, string file = __FILE__,
        size_t line = __LINE__) pure nothrow
{
    return new ArrayIndexOutOfBoundsException(
            "Index " ~ decimal(index) ~ " out of bounds for length " ~ decimal(length), file, line);
}

pragma(inline, false) private noreturn negativeSize(int size) pure
{
    throw new NegativeArraySizeException(decimal(size));
}

///
unittest
{
    import std.exception : collectException;

    int[] values = [1, 2, 3];
    assert(values[checkIndex(2, values.length)] == 3);
    auto thrown = collectException(values[checkIndex(3, values.length)]);
    assert(typeid(thrown) is typeid(ArrayIndexOutOfBoundsException));
    assert(thrown.msg == "Index 3 out of bounds for length 3");
    assert(typeid(collectException(checkIndex(-1, values.length))) is typeid(ArrayIndexOutOfBoundsException));
    assert(checkSize(0) == 0 && checkSize(5) == 5);
    auto negative = collectException(checkSize(-2));
    assert(typeid(negative) is typeid(NegativeArraySizeException) && negative.msg == "-2");
}
