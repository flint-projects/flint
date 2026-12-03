module flint.java.util.rawcollection;

import flint.engine.aot.name : CanonicalName;
import flint.engine.aot.any : Any;

@safe:

// ---------------------------------------------------------------------------------------------------------------
// Erased views (ADR-030 section 5)

/// The erased view every collection offers, for descriptor-driven engines.
@CanonicalName("flint.java.util.RawCollection")
interface RawCollection
{
    /// How many elements.
    int size();
    /// Every element, boxed, in iteration order.
    Any[] toAnyArray();
    /// Add an element given as an `Any` holding the element type. Throws `UnsupportedOperationException` when the
    /// collection is unmodifiable.
    void addAny(Any element);
    /// Remove every element.
    void clear();
    /// The element type's canonical name.
    string elementTypeName();
    /// `TypeKind`-style shape: true for a set, false for a list.
    bool isSet();
}

/// The erased view every map offers, for descriptor-driven engines.
