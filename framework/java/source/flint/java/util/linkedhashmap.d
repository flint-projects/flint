/*
 * Ported from openjdk 21.0.13 java.util (see flint.java.util/package.d).
 * Modified by the Flint authors.
 */
module flint.java.util.linkedhashmap;

import flint.java.util.map : Map;
import flint.java.util.hashmap : HashMap;

@safe:

class LinkedHashMap(K, V) : HashMap!(K, V)
{
    /// An empty map.
    this() pure nothrow @nogc
    {
    }

    /// An empty map with room for `initialCapacity` entries on its first insert (`HashMap(int)`).
    this(int initialCapacity)
    {
        super(initialCapacity);
    }

    /// A map of `m`'s entries.
    this(Map!(K, V) m)
    {
        super(m);
    }
}

