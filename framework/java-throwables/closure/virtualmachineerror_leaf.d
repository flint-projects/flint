// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module virtualmachineerror_probe;

import flint.java.lang.virtualmachineerror : VirtualMachineError;

@safe:

// The leaf's closure: a program that makes, throws and catches one, through the first public constructor that
// takes no argument, a message or a cause; or that names the class when it has none (abstract, package-private).
int main(string[] args)
{
    static if (__traits(isAbstractClass, VirtualMachineError))
        return cast(int) typeid(VirtualMachineError).name.length & 127;
    else static if (__traits(compiles, new VirtualMachineError()))
        return thrown(new VirtualMachineError());
    else static if (__traits(compiles, new VirtualMachineError("x")))
        return thrown(new VirtualMachineError(args.length > 1 ? args[1] : "x"));
    else static if (__traits(compiles, new VirtualMachineError(cast(Throwable) null)))
        return thrown(new VirtualMachineError(cast(Throwable) null));
    else static if (__traits(compiles, new VirtualMachineError("x", null)))
        return thrown(new VirtualMachineError(args.length > 1 ? args[1] : "x", null));
    else
        return cast(int) typeid(VirtualMachineError).name.length & 127;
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
