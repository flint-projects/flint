/*
 * Ported from openjdk 21.0.13 java.util (see flint.java.util/package.d).
 * Modified by the Flint authors.
 */
module flint.java.util.concurrentmodificationexception;

import flint.java.lang : RuntimeException;

@safe:

/// Thrown when a collection changes while it is being iterated.
class ConcurrentModificationException : RuntimeException
{
    /// The detail message, with a cause that can still be initialized.
    this(string message = null, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(message, file, line);
    }

    /// The supplied cause is initialized even when it is null.
    this(string message, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(message, cause, file, line);
    }

    /// Selects the cause overload when its argument is a null literal.
    this(string message, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(message, cast(Throwable) null, file, line);
    }
}

