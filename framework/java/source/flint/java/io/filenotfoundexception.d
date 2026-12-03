/// Java SE 21 `java.io.FileNotFoundException`. The package module `flint.java.io` re-exports it, so
/// `import flint.java.io : FileNotFoundException` keeps working.
module flint.java.io.filenotfoundexception;

import flint.engine.aot.name : CanonicalName, typeNameOf;
import flint.java.io.ioexception : CanonicalIOName, IOException;

@safe:

/// Thrown when a file or resource does not exist or cannot be opened.
@CanonicalName("flint.java.io.FileNotFoundException")
class FileNotFoundException : IOException
{
    mixin CanonicalIOName;

    /// Java's `FileNotFoundException()` and `(String)`: `message` names the missing file; the cause stays open.
    this(string message = null, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(message, file, line);
    }
}
