module app;

import flint.java.util.iterator : Iterator;

@safe:

private final class ProbeIterator : Iterator!int
{
    private bool used;

    override bool hasNext()
    {
        return !used;
    }

    override int next()
    {
        used = true;
        return 0;
    }

    override void remove()
    {
    }
}

int main(string[] args)
{
    Iterator!int iterator = new ProbeIterator;
    return (iterator.hasNext() ? iterator.next() : 0) & 127;
}
