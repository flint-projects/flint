module app;

import flint.java.io.uncheckedioexception : UncheckedIOException;

@safe:

// The probe imports only its leaf: the parameter type comes from the constructor.
static if (is(typeof(__traits(getOverloads, UncheckedIOException, "__ctor")[0]) Parameters == __parameters))
    alias IOException = Parameters[1];

int main(string[] args)
{
    try
        throw new UncheckedIOException(args.length > 1 ? args[1] : "x", new IOException);
    catch (UncheckedIOException failure)
        return (failure.getCause() is null ? 1 : 2) + (cast(int) failure.msg.length & 3);
}
