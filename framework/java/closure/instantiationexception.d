module app;

import flint.java.lang.instantiationexception : InstantiationException;

@safe:

int main(string[] args)
{
    try
        throw new InstantiationException(args.length > 1 ? args[1] : null);
    catch (InstantiationException failure)
        return (failure.msg is null ? 1 : 2) + (cast(int) failure.toString().length & 3);
}
