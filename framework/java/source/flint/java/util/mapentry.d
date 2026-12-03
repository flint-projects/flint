module flint.java.util.mapentry;

import flint.engine.aot.name : CanonicalName;
import flint.java.lang.objectmethods : javaEquals, javaHashCode;
import flint.java.lang.string : valueOf;
import flint.java.util.map : Map;

@safe:

// ---------------------------------------------------------------------------------------------------------------
// Map (R10, R13: Map.Entry is hoisted as MapEntry and aliased back)

/// Java's `Map.Entry`, hoisted out of `Map` (R13).
@CanonicalName("flint.java.util.MapEntry")
class MapEntry(K, V)
{
    private K key_;
    private V value_;
    private Map!(K, V) owner;

    /// An entry of `owner`; `setValue` writes through to it when it is not null.
    this(K key, V value, Map!(K, V) owner = null) pure nothrow @nogc
    {
        key_ = key;
        value_ = value;
        this.owner = owner;
    }

    /// The key.
    K getKey()
    {
        return key_;
    }

    /// The value.
    V getValue()
    {
        return value_;
    }

    /// Replace the value, in the map too; the previous value.
    V setValue(V value)
    {
        auto previous = value_;
        value_ = value;
        if (owner !is null)
            owner.put(key_, value);
        return previous;
    }

    /// Equal keys and equal values.
    override bool opEquals(Object o)
    {
        auto that = cast(MapEntry!(K, V)) o;
        return that !is null && javaEquals(that.key_, key_) && javaEquals(that.value_, value_);
    }

    /// Java's `Map.Entry.hashCode`: `hashCode(key) ^ hashCode(value)`.
    override size_t toHash() @safe nothrow
    {
        try
            return cast(uint)(javaHashCode(key_) ^ javaHashCode(value_));
        catch (Exception)
            return 0;
    }

    /// `key=value`.
    override string toString()
    {
        return valueOf(key_) ~ "=" ~ valueOf(value_);
    }
}

/// Java's `Map`.
