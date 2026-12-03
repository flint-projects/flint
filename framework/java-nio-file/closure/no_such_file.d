// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import flint.java.nio.file.nosuchfileexception : NoSuchFileException;

@safe:

int main(string[] args)
{
    try
        throw new NoSuchFileException(args[0]);
    catch (NoSuchFileException failure)
        return cast(int)(failure.getFile().length & 127);
}
