module app;

import flint.engine.aot.any : Any;
import flint.java.util.sequencedcollection : SequencedCollection;
import std.traits : Parameters, ReturnType;

alias CollectionOf = Parameters!(typeof(SequencedCollection!int.containsAll))[0];

@safe:

private final class ProbeSequencedCollection : SequencedCollection!int
{
    private int[] items;

    override void addFirst(int e)
    {
    }

    override void addLast(int e)
    {
    }

    override int getFirst()
    {
        return 0;
    }

    override int getLast()
    {
        return 0;
    }

    override int removeFirst()
    {
        return 0;
    }

    override int removeLast()
    {
        return 0;
    }

    override ReturnType!(typeof(SequencedCollection!int.iterator)) iterator()
    {
        return null;
    }

    override void forEach(void delegate(int) @safe action)
    {
    }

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

    override bool containsAll(CollectionOf c)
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

    override bool addAll(CollectionOf c)
    {
        return false;
    }

    override bool removeAll(CollectionOf c)
    {
        return false;
    }

    override bool retainAll(CollectionOf c)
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

    override SequencedCollection!int reversed()
    {
        return this;
    }

    override bool equals(Object o)
    {
        return o is this;
    }

    override int hashCode()
    {
        return cast(int) items.length;
    }

    override string toString()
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
    SequencedCollection!int collection = new ProbeSequencedCollection;
    collection.add(cast(int) args.length);
    return (collection.contains(cast(int) args.length) ? collection.size() : 0) & 127;
}
