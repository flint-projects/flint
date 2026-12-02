// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import flint.java.lang.indexoutofboundsexception : IndexOutOfBoundsException;

@safe:

int main(string[] args)
{
    try
        throw new IndexOutOfBoundsException(cast(long) args.length);
    catch (IndexOutOfBoundsException failure)
        return (failure.getMessage() is null ? 1 : 2) + (failure.toString().length & 3);
}
