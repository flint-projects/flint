module app;

import flint.java.lang.arithmeticexception : ArithmeticException;

@safe:

int main(string[] args)
{
    try
        throw new ArithmeticException(args.length > 1 ? args[1] : null);
    catch (ArithmeticException failure)
        return (failure.msg is null ? 1 : 2) + (cast(int) failure.toString().length & 3);
}
