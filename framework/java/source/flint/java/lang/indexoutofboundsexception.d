// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/// Java SE 21 `java.lang.IndexOutOfBoundsException`, implemented from the public contract. The package module
/// `flint.java.lang` re-exports it, so `import flint.java.lang : IndexOutOfBoundsException` keeps working.
module flint.java.lang.indexoutofboundsexception;

import flint.engine.aot.name : CanonicalName, typeNameOf;
import flint.java.lang.runtimeexception : CanonicalRuntimeName, RuntimeException;

@safe:

/// Thrown when an index is out of range.
@CanonicalName("flint.java.lang.IndexOutOfBoundsException")
class IndexOutOfBoundsException : RuntimeException
{
    mixin CanonicalRuntimeName;

    /// No message.
    this() pure nothrow
    {
        super();
    }

    /// R8: Java's no-argument constructor for a subclass's own, with that caller's file and line; the subclass calls it
    /// as `super(line, file)` (tools/porter r8Default).
    protected this(size_t line, string file) pure nothrow
    {
        super(line, file);
    }

    /// `message`, with a cause that can still be initialized.
    this(string message, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(message, file, line);
    }

    /// `message` and an initialized `cause`.
    this(string message, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(message, cause, file, line);
    }

    /// Select the cause overload when the caller supplies a null literal.
    this(string message, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(message, cast(Throwable) null, file, line);
    }

    /// Java's `IndexOutOfBoundsException(int index)`: "Index out of range: " and the index.
    this(long index, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super("Index out of range: " ~ indexText(index), file, line);
    }
}

// The decimal text of `index`. Not flint.java.lang's `decimal`: this leaf cannot import the package module that
// re-exports it.
private string indexText(long index) pure nothrow
{
    if (index == 0)
        return "0";
    const negative = index < 0;
    ulong magnitude = negative ? -(cast(ulong) index) : cast(ulong) index;
    char[20] buffer;
    size_t position = buffer.length;
    while (magnitude)
    {
        buffer[--position] = cast(char)('0' + magnitude % 10);
        magnitude /= 10;
    }
    return (negative ? "-" : "") ~ buffer[position .. $].idup;
}
