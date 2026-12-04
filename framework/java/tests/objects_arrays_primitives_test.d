/// Original Java SE 21 cases for Objects.checkFromIndexSize and Arrays.copyOf, equals and binarySearch over arrays
/// of primitives, written from the specification and checked against Temurin 21.0.13's results.
module flint.java.objects_arrays_primitives_test;

import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;
import flint.java.lang.negativearraysizeexception : NegativeArraySizeException;
import flint.java.util.arrays : Arrays;
import flint.java.util.objects : Objects;

@safe:

private alias AliasSeq(T...) = T;

private string thrownMessage(E)(scope void delegate() @safe action)
{
    try
        action();
    catch (E e)
        return e.getMessage();
    assert(false, "nothing thrown");
}

private string rangeDetail(int fromIndex, int size, int length)
{
    return thrownMessage!IndexOutOfBoundsException(() {
        Objects.checkFromIndexSize(fromIndex, size, length);
    });
}

@("Objects.checkFromIndexSize returns fromIndex inside the range and throws Java's detail outside it")
unittest
{
    assert(Objects.checkFromIndexSize(0, 0, 0) == 0);
    assert(Objects.checkFromIndexSize(2, 3, 5) == 2);
    assert(Objects.checkFromIndexSize(5, 0, 5) == 5);
    assert(rangeDetail(2, 5, 4) == "Range [2, 2 + 5) out of bounds for length 4");
    assert(rangeDetail(-1, 1, 4) == "Range [-1, -1 + 1) out of bounds for length 4");
    assert(rangeDetail(0, -1, 4) == "Range [0, 0 + -1) out of bounds for length 4");
    assert(rangeDetail(0, 0, -1) == "Range [0, 0 + 0) out of bounds for length -1");
    // fromIndex + size overflows int: Java's check compares size with length - fromIndex
    assert(rangeDetail(1, int.max, int.max) == "Range [1, 1 + 2147483647) out of bounds for length 2147483647");
}

private void copyOfCase(T)()
{
    T[] original = [cast(T) 1, cast(T) 1, cast(T) 0];
    auto longer = Arrays.copyOf(original, 5);
    static assert(is(typeof(longer) == T[]));
    assert(longer.length == 5 && longer[0 .. 3] == original);
    // D's init is NaN for float and double and U+FFFF for wchar; Java pads with zero
    foreach (pad; longer[3 .. $])
        assert(pad == cast(T) 0, T.stringof);
    assert(Arrays.copyOf(original, 1) == original[0 .. 1]);
    assert(Arrays.copyOf(original, 0).length == 0);
    auto copy = Arrays.copyOf(original, 3);
    copy[0] = cast(T) 0;
    assert(original[0] == cast(T) 1, "the copy is a new array");
}

@("Arrays.copyOf truncates or pads with Java's zero for every primitive type")
unittest
{
    static foreach (T; AliasSeq!(byte, short, int, long, wchar, float, double, bool))
        copyOfCase!T();
    assert(thrownMessage!NegativeArraySizeException(() { Arrays.copyOf([1.0], -1); }) == "-1");
    // R26: Java's copyOf(null, 2) throws NullPointerException; a null D slice is empty
    double[] none;
    assert(Arrays.copyOf(none, 2) == [0.0, 0.0]);
}

private void equalsCase(T)()
{
    T[] a = [cast(T) 1, cast(T) 0];
    assert(Arrays.equals(a, [cast(T) 1, cast(T) 0]));
    assert(!Arrays.equals(a, [cast(T) 1]));
    assert(!Arrays.equals(a, [cast(T) 0, cast(T) 0]));
    assert(Arrays.equals(a, a));
}

@("Arrays.equals compares length and elements of integral, char and boolean arrays")
unittest
{
    static foreach (T; AliasSeq!(byte, short, int, long, wchar, bool))
        equalsCase!T();
    int[] none;
    assert(Arrays.equals(none, none));
    // R26: Java's equals(null, new int[0]) is false; a null D slice is empty
    assert(Arrays.equals(none, new int[0]));
    static assert(!__traits(compiles, Arrays.equals([1.0], [1.0])), "floating arrays need Java's bit comparison");
}

private void binarySearchCase(T)()
{
    T[] a = [cast(T) 2, cast(T) 4, cast(T) 6, cast(T) 8];
    assert(Arrays.binarySearch(a, cast(T) 6) == 2);
    assert(Arrays.binarySearch(a, cast(T) 2) == 0);
    assert(Arrays.binarySearch(a, cast(T) 1) == -1);
    assert(Arrays.binarySearch(a, cast(T) 5) == -3);
    assert(Arrays.binarySearch(a, cast(T) 9) == -5);
}

@("Arrays.binarySearch finds the index or encodes the insertion point")
unittest
{
    static foreach (T; AliasSeq!(byte, short, int, long, wchar))
        binarySearchCase!T();
    int[] none;
    assert(Arrays.binarySearch(none, 3) == -1);
    assert(Arrays.binarySearch([int.min, -1, 0, int.max], int.max) == 3);
    static assert(!__traits(compiles, Arrays.binarySearch([1.0], 1.0)));
}

private interface Shape
{
}

private final class Point : Shape
{
    import flint.java.lang.javaobject : JavaObject;

    int x;

    this(int x) pure nothrow
    {
        this.x = x;
    }

    bool equals(Object other)
    {
        auto that = cast(Point) other;
        return that !is null && that.x == x;
    }

    int hashCode()
    {
        return 31 + x;
    }

    mixin JavaObject;
}

@("the Object#equals and Object#hashCode engine bindings dispatch to the class's Java methods")
unittest
{
    import flint.java.lang.nullpointerexception : NullPointerException;
    import flint.java.lang.objectmethods : javaObjectEquals, javaObjectHashCode;

    Shape a = new Point(1), b = new Point(1), c = new Point(2);
    assert(javaObjectEquals(a, b) && !javaObjectEquals(a, c) && !javaObjectEquals(a, null));
    assert(javaObjectHashCode(a) == 32 && javaObjectHashCode(c) == 33);
    // a class without the mixin keeps identity (R11)
    Object plain = new Object;
    assert(javaObjectEquals(plain, plain) && !javaObjectEquals(plain, new Object));
    Shape none;
    assert(thrownMessage!NullPointerException(() { javaObjectEquals(none, a); }) is null);
    assert(thrownMessage!NullPointerException(() { javaObjectHashCode(none); }) is null);
}
