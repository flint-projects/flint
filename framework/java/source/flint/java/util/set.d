/*
 * Ported from openjdk 21.0.13 java.util (see flint.java.util/package.d).
 * Modified by the Flint authors.
 */
module flint.java.util.set;

import flint.java.lang : IllegalArgumentException, valueOf;
import flint.java.util.collection : Collection;
import flint.java.util.linkedhashset : LinkedHashSet;

@safe:

interface Set(T) : Collection!T
{
    /// Descriptor builder hook (`flint.engine.aot.descriptor`): the elements.
    static T[] __flintElements(Set!T self)
    {
        return self is null ? null : self.toArray();
    }

    /// Descriptor builder hook: a new mutable set of `items`.
    static Set!T __flintFromElements(T[] items)
    {
        return new LinkedHashSet!T(items);
    }

    /// An unmodifiable set of `elements`. Throws `IllegalArgumentException` on a duplicate, as Java does.
    static Set!T of(T[] elements...)
    {
        auto result = new LinkedHashSet!T();
        foreach (e; elements)
            if (!result.add(e))
                throw new IllegalArgumentException("duplicate element: " ~ valueOf(e));
        result.freeze();
        return result;
    }

    /// An unmodifiable copy of `c`, without duplicates.
    static Set!T copyOf(Collection!T c)
    {
        auto result = new LinkedHashSet!T(c);
        result.freeze();
        return result;
    }
}

/// Java's `AbstractCollection`: everything but storage, iteration and `size`.
