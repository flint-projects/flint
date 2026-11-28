module app;

import flint.java.util.abstractset : AbstractSet;

@safe:

private final class ProbeSet : AbstractSet!int
{
    override typeof(super.iterator()) iterator()
    {
        return null;
    }

    override int size()
    {
        return 0;
    }
}

int main(string[] args)
{
    AbstractSet!int set = new ProbeSet;
    return (set.equals(null) ? 1 : 0) & 127;
}
