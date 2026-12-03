/// Java SE 21 `java.io.EOFException`. The package module `flint.java.io` re-exports it, so
/// `import flint.java.io : EOFException` keeps working.
module flint.java.io.eofexception;

import flint.engine.aot.name : CanonicalName, typeNameOf;
import flint.java.io.ioexception : CanonicalIOName, IOException;

@safe:

/// Java's checked `EOFException`: an end of file was reached unexpectedly.
@CanonicalName("flint.java.io.EOFException")
class EOFException : IOException
{
    mixin CanonicalIOName;

    /// Java's `EOFException()` and `(String)`: `message` and a cause that a later `initCause` can still set.
    this(string message = null, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(message, file, line);
    }
}
