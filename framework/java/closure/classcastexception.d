module app;

import flint.java.lang.classcastexception : ClassCastException;

@safe:

int main(string[] args)
{
    try
        throw new ClassCastException(args.length > 1 ? args[1] : null);
    catch (ClassCastException failure)
        return (failure.msg is null ? 1 : 2) + (cast(int) failure.toString().length & 3);
}
