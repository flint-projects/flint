/// R8's no-argument constructor (coordinator decision, 2026-12-04). A ported class's `new X()` reaches a template
/// that records the caller's file and line, beside the message constructor, so `new X("msg")` is not ambiguous; its
/// body is a protected `(line, file)` constructor, which a subclass's no-argument constructor calls as
/// `super(line, file)`. A compiled throwable's `this()` is plain and out of line instead (CL82): it records no file
/// or line, as Java has none.
module flint.java.r8_no_argument_constructors_test;

import flint.java.io.ioexception : IOException;
import flint.java.lang.arithmeticexception : ArithmeticException;
import flint.java.lang.classcastexception : ClassCastException;
import flint.java.lang.clonenotsupportedexception : CloneNotSupportedException;
import flint.java.lang.error : Error_;
import flint.java.lang.illegalmonitorstateexception : IllegalMonitorStateException;
import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;
import flint.java.lang.instantiationexception : InstantiationException;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.numberformatexception : NumberFormatException;
import flint.java.lang.runtimeexception : RuntimeException;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.illegalstateexception : IllegalStateException;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.lang.virtualmachineerror : VirtualMachineError;
import flint.java.lang.internalerror : InternalError;

@safe:

private alias AliasSeq(T...) = T;

/// What a generated subclass's no-argument constructor looks like (r8Default in tools/porter).
private class Derived(Base) : Base
{
    this()(string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(line, file);
    }

    protected this(size_t line, string file) pure nothrow
    {
        super(line, file);
    }

    this(string s, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(s, file, line);
    }
}

private void noArgument(X)()
{
    auto e = new X();
    assert(e.msg is null, X.stringof);
    const at = __LINE__ + 1;
    auto m = new X("msg");
    assert(m.msg == "msg" && m.file == __FILE__ && m.line == at, X.stringof);
    // IndexOutOfBoundsException(long index) is Java's own: (1, "f.d") is that index and a file, not (line, file)
    static if (!is(X == IndexOutOfBoundsException))
        static assert(!__traits(compiles, new X(1, "f.d")), X.stringof ~ ": the (line, file) constructor is protected");
}

private void subclassed(Base)()
{
    const at = __LINE__ + 1;
    auto d = new Derived!Base();
    assert(d.msg is null && d.file == __FILE__ && d.line == at, Base.stringof);
    assert(cast(Base) d !is null);
    assert(new Derived!Base("m").msg == "m");
}

private void causes(X)()
{
    auto cause = new RuntimeException("inner");
    auto both = new X("msg", cause);
    assert(both.msg == "msg" && both.getCause() is cause, X.stringof);
    auto closed = new X("msg", null);
    assert(closed.msg == "msg" && closed.getCause() is null, X.stringof);
    auto only = new X(cause);
    assert(only.getCause() is cause && only.msg !is null, X.stringof);
}

@("every family keeps new X() and new X(\"msg\"), and its (line, file) constructor is protected")
unittest
{
    static foreach (X; AliasSeq!(RuntimeException, IllegalStateException, IllegalArgumentException,
            ArithmeticException, ClassCastException, IllegalMonitorStateException, InstantiationException,
            NullPointerException, NumberFormatException, UnsupportedOperationException,
            Error_, InternalError, IndexOutOfBoundsException, IOException, CloneNotSupportedException))
        noArgument!X();
}

@("a generated subclass's no-argument constructor reaches each hand base as super(line, file)")
unittest
{
    static foreach (Base; AliasSeq!(RuntimeException, IllegalStateException,
            IllegalArgumentException, UnsupportedOperationException,
            Error_, VirtualMachineError, InternalError, IndexOutOfBoundsException, IOException,
            CloneNotSupportedException))
        subclassed!Base();
}

@("message and cause, an explicit null cause, and a cause alone keep Java's constructors")
unittest
{
    // the compiled family (ADR-038 cutover 2) has Java's constructors only: these declare (String, Throwable) and
    // (Throwable); ArithmeticException, ClassCastException, IllegalMonitorStateException, InstantiationException,
    // NullPointerException and NumberFormatException don't in Java
    static foreach (X; AliasSeq!(RuntimeException, IllegalStateException, IllegalArgumentException,
            UnsupportedOperationException, Error_, IOException))
        causes!X();
    // InternalError and IndexOutOfBoundsException take message and cause; IndexOutOfBoundsException's Java API has
    // no cause constructor, and InternalError has no typeof(null) overload yet
    auto cause = new RuntimeException("inner");
    assert(new InternalError("m", cause).getCause() is cause && new InternalError(cause).getCause() is cause);
    assert(new IndexOutOfBoundsException("m", null).msg == "m");
}

@("the compiled no-argument constructor is plain and out of line, without a file or line (CL82)")
unittest
{
    auto e = new CloneNotSupportedException();
    assert(e.msg is null && e.file is null && e.line == size_t.max);
}

@("no existing caller changes: a no-argument RuntimeException's cause can still be initialized once")
unittest
{
    auto e = new RuntimeException();
    auto cause = new IllegalStateException("cause");
    assert(e.initCause(cause) is e && e.getCause() is cause);
    bool threw;
    try
        e.initCause(cause);
    catch (IllegalStateException)
        threw = true;
    assert(threw);
    // a hand subclass relying on D's implicit super() still compiles and runs
    static class Implicit : RuntimeException
    {
        int x;

        this(int x) pure nothrow
        {
            this.x = x;
        }
    }

    auto i = new Implicit(3);
    assert(i.x == 3 && i.msg is null);
}
