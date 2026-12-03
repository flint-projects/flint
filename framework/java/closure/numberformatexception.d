module app;

import flint.java.lang.numberformatexception : NumberFormatException;

@safe:

int main(string[] args)
{
    try
        throw new NumberFormatException(args.length > 1 ? args[1] : null);
    catch (NumberFormatException failure)
        return (failure.msg is null ? 1 : 2) + (cast(int) failure.toString().length & 3);
}
