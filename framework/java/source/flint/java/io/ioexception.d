/// Java SE 21 `java.io.IOException`. The package module `flint.java.io` re-exports it, so
/// `import flint.java.io : IOException` keeps working.
module flint.java.io.ioexception;

import flint.engine.aot.name : CanonicalName, typeNameOf;
import flint.java.lang.runtimeexception : CanonicalThrowable, javaToString;

@safe:

/// Java's checked `IOException`.
@CanonicalName("flint.java.io.IOException")
class IOException : Exception, CanonicalThrowable
{
    // As in Java's Throwable, `this` marks a cause that is not initialized yet, so the layout needs no flag.
    private Throwable cause_;

    mixin CanonicalIOName;

    /// Java's `IOException()` and `IOException(String)`: `message`, with a cause that can still be initialized.
    this(string message = null, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(message, file, line);
        cause_ = this;
    }

    /// R8: Java's `IOException()` for a subclass's no-argument constructor, with its caller's file and line; it calls
    /// this as `super(line, file)`.
    protected this(size_t line, string file) pure nothrow
    {
        this(cast(string) null, file, line);
    }

    /// Java's `IOException(String, Throwable)`: `message` and an initialized `cause`, even `null`.
    this(string message, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(message, file, line);
        cause_ = cause;
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string message, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(message, cast(Throwable) null, file, line);
    }

    /// Java's `IOException(Throwable)`: the message is `cause.toString()`, or null; the cause is initialized.
    this(Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(cause is null ? null : javaToString(cause), file, line);
        cause_ = cause;
    }

    /// The detail message; null when there is none.
    string getMessage() const pure nothrow @nogc
    {
        return msg;
    }

    /// The cause; null when unknown.
    inout(Throwable) getCause() inout pure nothrow @nogc
    {
        return cause_ is this ? null : cause_;
    }

    /// Set the cause once, as Java allows. Throws `IllegalStateException` when it was already initialized, by a
    /// constructor or an earlier call, and `IllegalArgumentException` for a self-cause; as in Java, either names this
    /// exception as its cause. Final, so the exceptions it
    /// throws link only into programs that call it, not into every program that constructs an `IOException`.
    final IOException initCause(Throwable cause)
    {
        import flint.java.lang.runtimeexception : IllegalArgumentException, IllegalStateException;

        if (cause_ !is this)
            throw new IllegalStateException("Can't overwrite cause with " ~ (cause is null
                    ? "a null" : javaToString(cause)), this);
        if (cause is this)
            throw new IllegalArgumentException("Self-causation not permitted", this);
        cause_ = cause;
        return this;
    }
}

/++
The class name `javaToString` reports for an `IOException` (`CanonicalThrowable`): the declaring class's
`@CanonicalName` when the runtime type is exactly that class, else the runtime type's raw name. A moved subclass
mixes it in again; one that does not keeps its own `typeid` name through the inherited method.
+/
package(flint) mixin template CanonicalIOName()
{
    /// The class name this exception reports; see `CanonicalThrowable`.
    override string runtimeName() const pure nothrow @nogc
    {
        alias Declared = typeof(cast() this);
        const actual = typeid(this);
        return actual is typeid(Declared) ? typeNameOf!Declared : actual.name;
    }
}
