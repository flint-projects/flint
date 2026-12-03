module app;

import flint.java.io.utfdataformatexception : UTFDataFormatException;

@safe:

int main(string[] args)
{
    try
        throw new UTFDataFormatException(args.length > 1 ? args[1] : null);
    catch (UTFDataFormatException failure)
        return (failure.getMessage() is null ? 1 : 2);
}
