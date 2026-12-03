/// Java SE 21 `java.io.UTFDataFormatException`. The package module `flint.java.io` re-exports it, so
/// `import flint.java.io : UTFDataFormatException` keeps working.
module flint.java.io.utfdataformatexception;

import flint.engine.aot.name : CanonicalName, typeNameOf;
import flint.java.io.ioexception : CanonicalIOName, IOException;

@safe:

/// Java's checked `UTFDataFormatException`: malformed modified UTF-8, or text too long for `writeUTF`.
@CanonicalName("flint.java.io.UTFDataFormatException")
class UTFDataFormatException : IOException
{
    mixin CanonicalIOName;

    /// Java's `UTFDataFormatException()` and `(String)`: `message` and a cause that a later `initCause` can set.
    this(string message = null, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(message, file, line);
    }
}
