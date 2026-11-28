module app;

import flint.java.util.abstractlist : AbstractList;

@safe:

private final class ProbeList : AbstractList!int
{
    override typeof(super.iterator()) iterator()
    {
        return null;
    }

    override int size()
    {
        return 0;
    }

    override int get(int index)
    {
        return index;
    }
}

int main(string[] args)
{
    AbstractList!int list = new ProbeList;
    return (list.indexOf(cast(int) args.length) >= 0 ? 0 : 1) & 127;
}
