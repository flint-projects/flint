module app;

import flint.engine.aot.any : Any;
import flint.java.util.collection : Collection;
import std.traits : ReturnType;

@safe:

private final class ProbeCollection : Collection!int
{
    private int[] items;

    override ReturnType!(typeof(Collection!int.iterator)) iterator()
    {
        return null;
    }

    // Both forEach overloads come from Iterable's defaults, reached through the probe's own leaf.
    mixin Collection!int.Defaults;

    override int opApply(scope int delegate(int) @safe dg)
    {
        return 0;
    }

    override bool isEmpty()
    {
        return items.length == 0;
    }

    override bool contains(int o)
    {
        foreach (e; items)
            if (e == o)
                return true;
        return false;
    }

    override bool containsAll(Collection!int c)
    {
        return c is this;
    }

    override bool add(int e)
    {
        items ~= e;
        return true;
    }

    override bool remove(int o)
    {
        return false;
    }

    override bool addAll(Collection!int c)
    {
        return false;
    }

    override bool removeAll(Collection!int c)
    {
        return false;
    }

    override bool retainAll(Collection!int c)
    {
        return false;
    }

    override bool removeIf(bool delegate(int) @safe filter)
    {
        return false;
    }

    override int[] toArray()
    {
        return items;
    }

    override bool equals(Object o)
    {
        return o is this;
    }

    override int hashCode()
    {
        return cast(int) items.length;
    }

    override string toString() const
    {
        return "[]";
    }

    override int size()
    {
        return cast(int) items.length;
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
        items = null;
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
    Collection!int collection = new ProbeCollection;
    collection.add(cast(int) args.length);
    return (collection.contains(cast(int) args.length) ? collection.size() : 0) & 127;
}
