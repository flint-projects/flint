/*
 * Ported from openjdk 21.0.13 java.util (see flint.java.util/package.d).
 * Modified by the Flint authors.
 */
module flint.java.util.iterator;

import flint.java.lang : NullPointerException;
import flint.java.util.function_.consumer : Consumer;

@safe:

// ---------------------------------------------------------------------------------------------------------------
// Iterator, Comparator

/// Java's `Iterator`.
interface Iterator(T)
{
    /// Whether another element follows.
    bool hasNext();
    /// The next element. Throws `NoSuchElementException` at the end.
    T next();
    /// Remove the element last returned. Throws `UnsupportedOperationException` unless supported.
    void remove();
    /// Perform `action` on every remaining element, in iterator order.
    final void forEachRemaining(Consumer!T action)
    {
        if (action is null)
            throw new NullPointerException();
        while (hasNext())
            action.accept(next());
    }
}

/// Java's `Comparator`: an ordering of `T`.
