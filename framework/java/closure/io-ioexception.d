module app;

import flint.java.io.ioexception : IOException;

@safe:

int main(string[] args)
{
    try
        throw new IOException(args.length > 1 ? args[1] : null);
    catch (IOException failure)
        return (failure.getMessage() is null ? 1 : 2);
}
