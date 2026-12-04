/// Java SE 21 `java.io.StringWriter`. The package module `flint.java.io` re-exports it, so
/// `import flint.java.io : StringWriter` keeps working.
module flint.java.io.stringwriter;

import flint.engine.aot.name : CanonicalName;
import flint.java.io.writer : Writer;

@safe:

/// A `Writer` collecting text in memory.
@CanonicalName("flint.java.io.StringWriter")
class StringWriter : Writer
{
    private string buffer;

    /// Starts empty.
    this() pure nothrow @nogc
    {
    }

    /// Starts empty with a buffer capacity hint. Zero is allowed; a negative size is rejected.
    this(int initialSize)
    {
        import flint.java.lang.illegalargumentexception : IllegalArgumentException;

        if (initialSize < 0)
            throw new IllegalArgumentException("Negative buffer size");
    }

    alias write = Writer.write;

    override void write(scope const(char)[] text)
    {
        buffer ~= text;
    }

    /// Java's `append(char)` with a `StringWriter` result.
    override StringWriter append(wchar c)
    {
        write(cast(dchar) c);
        return this;
    }

    /// The text written.
    override string toString() const
    {
        return buffer;
    }
}
