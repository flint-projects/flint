// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import flint.java.io.ioexception : IOException;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.runtimeexception : RuntimeException;

@safe:

int main(string[] args)
{
    try
    {
        if (args.length > 1)
            throw new IllegalArgumentException(args[1], new IOException(args[0]));
        throw new RuntimeException(args[0]);
    }
    catch (RuntimeException failure)
    {
        return cast(int) (failure.toString().length + (failure.getCause() is null ? 0 : 1)) & 127;
    }
}
