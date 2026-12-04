// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module exceptionininitializererror_probe;

import flint.java.lang.exceptionininitializererror : ExceptionInInitializerError;

@safe:

// The leaf's closure: a program that makes, throws and catches one, through the first public constructor that
// takes no argument, a message or a cause; or that names the class when it has none (abstract, package-private).
int main(string[] args)
{
    static if (__traits(isAbstractClass, ExceptionInInitializerError))
        return cast(int) typeid(ExceptionInInitializerError).name.length & 127;
    else static if (__traits(compiles, new ExceptionInInitializerError()))
        return thrown(new ExceptionInInitializerError());
    else static if (__traits(compiles, new ExceptionInInitializerError("x")))
        return thrown(new ExceptionInInitializerError(args.length > 1 ? args[1] : "x"));
    else static if (__traits(compiles, new ExceptionInInitializerError(cast(Throwable) null)))
        return thrown(new ExceptionInInitializerError(cast(Throwable) null));
    else static if (__traits(compiles, new ExceptionInInitializerError("x", null)))
        return thrown(new ExceptionInInitializerError(args.length > 1 ? args[1] : "x", null));
    else
        return cast(int) typeid(ExceptionInInitializerError).name.length & 127;
}

private int thrown(T)(T made)
{
    static if (is(T : Throwable))
    {
        try
            throw made;
        catch (T caught)
            return cast(int) caught.msg.length & 127;
    }
    else
        return cast(int) made.toHash() & 127;
}
