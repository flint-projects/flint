/*
 * Ported from openjdk 21.0.13 java.util (see flint.java.util/package.d).
 * Modified by the Flint authors.
 */
module flint.java.util.linkedhashset;

import flint.java.lang : IllegalStateException;
import flint.java.util.collection : Collection;
import flint.java.util.hashset : HashSet;

@safe:

class LinkedHashSet(T) : HashSet!T
{
    /// An empty set.
    this() pure nothrow @nogc
    {
    }

    /// A set of `c`'s elements.
    this(Collection!T c)
    {
        super(c);
    }

    /// A set of `elements`.
    this(T[] elements)
    {
        super(elements);
    }
}

private import flint.java.lang : IllegalStateException;

