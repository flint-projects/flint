module app;

import flint.java.util.abstractcollection : AbstractCollection;

@safe:

private final class ProbeCollection : AbstractCollection!int
{
    override typeof(super.iterator()) iterator()
    {
        return null;
    }

    override int size()
    {
        return 0;
    }

    override bool equals(Object o)
    {
        return o is this;
    }

    override int hashCode()
    {
        return 0;
    }
}

int main(string[] args)
{
    AbstractCollection!int collection = new ProbeCollection;
    return (collection.isEmpty() ? 0 : 1) & 127;
}
