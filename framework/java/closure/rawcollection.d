module app;

import flint.java.util.rawcollection : RawCollection;
import flint.engine.aot.any : Any;

@safe:

private final class ProbeRawCollection : RawCollection
{
    override int size()
    {
        return 0;
    }

    override Any[] toAnyArray()
    {
        return null;
    }

    override void addAny(Any element)
    {
    }

    override void clear()
    {
    }

    override string elementTypeName()
    {
        return "int";
    }

    override bool isSet()
    {
        return false;
    }
}

int main(string[] args)
{
    RawCollection collection = new ProbeRawCollection;
    return (collection.size() + (collection.isSet() ? 1 : 0)) & 127;
}
