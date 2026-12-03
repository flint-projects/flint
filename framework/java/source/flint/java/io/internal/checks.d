/// Helpers shared by the `flint.java.io` leaves; not public API.
module flint.java.io.internal.checks;

@safe:

pragma(inline, false) package(flint.java.io) noreturn rejectNullIoArgument() pure
{
    import flint.java.lang.nullpointerexception : NullPointerException;

    throw new NullPointerException;
}

package(flint.java.io) void checkReadRange(size_t capacity, int offset, int length)
{
    import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;

    if (offset < 0 || length < 0 || cast(size_t) offset > capacity || cast(size_t) length > capacity - offset)
        throw new IndexOutOfBoundsException("Read range exceeds the byte array");
}

/// Copy `length` bytes between possibly overlapping byte arrays, as `System.arraycopy` does.
package(flint.java.io) void copyRange(scope ubyte[] destination, size_t destinationOffset,
        scope const(ubyte)[] source, size_t sourceOffset, size_t length) @safe
{
    if (destinationOffset < sourceOffset)
        foreach (index; 0 .. length)
            destination[destinationOffset + index] = source[sourceOffset + index];
    else
        foreach_reverse (index; 0 .. length)
            destination[destinationOffset + index] = source[sourceOffset + index];
}
