module app;

import flint.java.io.filenotfoundexception : FileNotFoundException;

@safe:

int main(string[] args)
{
    try
        throw new FileNotFoundException(args.length > 1 ? args[1] : null);
    catch (FileNotFoundException failure)
        return (failure.getMessage() is null ? 1 : 2);
}
