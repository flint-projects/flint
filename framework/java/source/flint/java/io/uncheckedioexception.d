/// Java SE 21 `java.io.UncheckedIOException`. The package module `flint.java.io` re-exports it, so
/// `import flint.java.io : UncheckedIOException` keeps working.
module flint.java.io.uncheckedioexception;

import flint.engine.aot.name : CanonicalName, typeNameOf;
import flint.java.io.internal.checks : rejectNullIoArgument;
import flint.java.io.ioexception : IOException;
import flint.java.lang.runtimeexception : CanonicalRuntimeName, RuntimeException;

@safe:

/// Wraps an `IOException` where an API may not throw checked exceptions.
@CanonicalName("flint.java.io.UncheckedIOException")
class UncheckedIOException : RuntimeException
{
    mixin CanonicalRuntimeName;

    private IOException ioCause_;

    /// `message` and the wrapped `cause`. An empty message means no detail (R26).
    this(string message, IOException cause, string file = __FILE__, size_t line = __LINE__) pure
    {
        ioCause_ = requireIoCause(cause);
        super(message.length == 0 ? null : message, ioCause_, file, line);
    }

    /// The message is `cause.toString()`.
    this(IOException cause, string file = __FILE__, size_t line = __LINE__)
    {
        ioCause_ = requireIoCause(cause);
        super(cast(Throwable) ioCause_, file, line);
    }

    /// The checked cause supplied at construction.
    override inout(IOException) getCause() inout pure nothrow @nogc
    {
        return ioCause_;
    }
}

private IOException requireIoCause(IOException cause) pure
{
    if (cause is null)
        rejectNullIoArgument();
    return cause;
}
