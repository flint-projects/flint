/// Java SE 21 `java.io.FilterInputStream`. The package module `flint.java.io` re-exports it, so
/// `import flint.java.io : FilterInputStream` keeps working.
module flint.java.io.filterinputstream;

import flint.engine.aot.name : CanonicalName;
import flint.java.io.inputstream : InputStream;

@safe:

/// Java's `FilterInputStream`: an input stream that delegates to a wrapped one.
@CanonicalName("flint.java.io.FilterInputStream")
class FilterInputStream : InputStream
{
    /// The wrapped stream. Java declares it `volatile`; a Flint stream is confined to one fiber.
    protected InputStream in_;

    /// Wrap `input`.
    protected this(InputStream input)
    {
        in_ = input;
    }

    alias read = InputStream.read;

    /// Delegate to the wrapped stream.
    override int read()
    {
        return in_.read();
    }

    /// Delegate to the wrapped stream.
    override int read(scope ubyte[] buffer)
    {
        const length = buffer.length > int.max ? int.max : cast(int) buffer.length;
        return read(buffer, 0, length);
    }

    /// Delegate to the wrapped stream.
    override int read(scope ubyte[] buffer, int offset, int length)
    {
        return in_.read(buffer, offset, length);
    }

    /// Delegate to the wrapped stream.
    override long skip(long count)
    {
        return in_.skip(count);
    }

    /// Delegate to the wrapped stream.
    override int available()
    {
        return in_.available();
    }

    /// Close the wrapped stream.
    override void close()
    {
        in_.close();
    }

    /// Mark the wrapped stream.
    override void mark(int readLimit)
    {
        in_.mark(readLimit);
    }

    /// Reset the wrapped stream.
    override void reset()
    {
        in_.reset();
    }

    /// Whether the wrapped stream supports marks.
    override bool markSupported()
    {
        return in_.markSupported();
    }
}
