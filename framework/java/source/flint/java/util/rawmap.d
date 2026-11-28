/*
 * Ported from openjdk 21.0.13 java.util (see flint.java.util/package.d).
 * Modified by the Flint authors.
 */
module flint.java.util.rawmap;

import flint.engine.aot.any : Any;

@safe:

interface RawMap
{
    /// How many entries.
    int size();
    /// Every key, boxed, in iteration order.
    Any[] keysAsAny();
    /// Each entry, boxed, in iteration order, without copying the map; stops at the visitor's first nonzero result
    /// and returns it (`opApply`'s protocol). Adding or removing a key from the visitor is a concurrent
    /// modification.
    int forEachAny(scope int delegate(ref Any key, ref Any value) @safe visit);
    /// The value for a boxed key; `Any.init` when absent.
    Any getAny(Any key);
    /// Put a boxed entry.
    void putAny(Any key, Any value);
    /// The key type's canonical name.
    string keyTypeName();
    /// The value type's canonical name.
    string valueTypeName();
}

