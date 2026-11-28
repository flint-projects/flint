module app;

import flint.java.util.concurrentmodificationexception : ConcurrentModificationException;

@safe:

int main(string[] args)
{
    try
    {
        if (args.length > 1)
            throw new ConcurrentModificationException(args[1]);
    }
    catch (ConcurrentModificationException error)
    {
        return cast(int) error.getMessage().length & 127;
    }
    return 0;
}
