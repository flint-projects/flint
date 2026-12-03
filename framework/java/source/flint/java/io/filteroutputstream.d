/// Java SE 21 `java.io.FilterOutputStream`. The package module `flint.java.io` re-exports it, so
/// `import flint.java.io : FilterOutputStream` keeps working.
module flint.java.io.filteroutputstream;

import flint.engine.aot.name : CanonicalName;
import flint.java.io.outputstream : byteWriteEnd, OutputStream;

@safe:

/// Java's `FilterOutputStream`: an output stream that delegates to a wrapped one.
@CanonicalName("flint.java.io.FilterOutputStream")
class FilterOutputStream : OutputStream
{
    /// The wrapped stream. Java names it `out`; `out` is a D keyword.
    protected OutputStream out_;

    private bool closed_;
    private Object closeLock;

    /// Wrap `output`.
    this(OutputStream output)
    {
        out_ = output;
        closeLock = new Object;
    }

    alias write = OutputStream.write;

    /// Delegate to the wrapped stream.
    override void write(int value)
    {
        out_.write(value);
    }

    /// Delegate to the wrapped stream.
    override void write(scope const(ubyte)[] b)
    {
        for (; b.length > int.max; b = b[int.max .. $])
            write(b[0 .. int.max], 0, int.max);
        write(b, 0, cast(int) b.length);
    }

    /// Check the range, then write each byte through `write(int)`, as Java does.
    override void write(scope const(ubyte)[] b, int off, int len)
    {
        foreach (value; b[off .. byteWriteEnd(b.length, off, len)])
            write(cast(int) value);
    }

    /// Flush the wrapped stream.
    override void flush()
    {
        out_.flush();
    }

    /// Flush and close the wrapped stream once.
    override void close()
    {
        if (closed_)
            return;
        synchronized (closeLock)
        {
            if (closed_)
                return;
            closed_ = true;
        }
        try
        {
            flush();
        }
        catch (Exception flushFailure)
        {
            try
                out_.close();
            catch (Exception)
            {
                // Java records this close failure as a suppressed exception on flushFailure;
                // Flint's Throwable has no suppressed-exception API.
            }
            throw flushFailure;
        }
        out_.close();
    }
}
