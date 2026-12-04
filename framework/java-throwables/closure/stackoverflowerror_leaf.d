// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module stackoverflowerror_probe;

import flint.java.lang.stackoverflowerror : StackOverflowError;

@safe:

// The leaf's closure: a program that makes, throws and catches one, through the first public constructor that
// takes no argument, a message or a cause; or that names the class when it has none (abstract, package-private).
int main(string[] args)
{
    static if (__traits(isAbstractClass, StackOverflowError))
        return cast(int) typeid(StackOverflowError).name.length & 127;
    else static if (__traits(compiles, new StackOverflowError()))
        return thrown(new StackOverflowError());
    else static if (__traits(compiles, new StackOverflowError("x")))
        return thrown(new StackOverflowError(args.length > 1 ? args[1] : "x"));
    else static if (__traits(compiles, new StackOverflowError(cast(Throwable) null)))
        return thrown(new StackOverflowError(cast(Throwable) null));
    else static if (__traits(compiles, new StackOverflowError("x", null)))
        return thrown(new StackOverflowError(args.length > 1 ? args[1] : "x", null));
    else
        return cast(int) typeid(StackOverflowError).name.length & 127;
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
