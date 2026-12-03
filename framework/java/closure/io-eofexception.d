module app;

import flint.java.io.eofexception : EOFException;

@safe:

int main(string[] args)
{
    try
        throw new EOFException(args.length > 1 ? args[1] : null);
    catch (EOFException failure)
        return (failure.getMessage() is null ? 1 : 2);
}
