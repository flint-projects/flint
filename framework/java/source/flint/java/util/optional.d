/*
 * Ported from openjdk 21.0.13 java.util (see flint.java.util/package.d).
 * Modified by the Flint authors.
 */
module flint.java.util.optional;

import flint.engine.aot.any : Any;
import flint.engine.aot.descriptor : TypeKind;
import flint.engine.aot.name : typeNameOf;
import flint.engine.aot.objects : assumeClass, assumeClasses, asObjects, objectEquals, statelessInstance;
import flint.java.lang : ClassCastException, IllegalArgumentException, IllegalStateException, IndexOutOfBoundsException, Iterable, NullPointerException, RuntimeException, UnsupportedOperationException, javaEquals, javaHashCode, valueOf;
import flint.java.util.function_.consumer : Consumer;
import flint.java.util.stream : Stream;
import flint.java.util.nosuchelementexception : NoSuchElementException;
import flint.java.util.concurrentmodificationexception : ConcurrentModificationException;
import flint.java.util.objects : Objects;
import flint.java.util.rawcollection : RawCollection;
import flint.java.util.rawmap : RawMap;
import flint.java.util.iterator : Iterator;
import flint.java.util.comparator : Comparator, compareNatural, stableSort;
import flint.java.util.collection : Collection;
import flint.java.util.list : List;
import flint.java.util.set : Set;
import flint.java.util.abstractcollection : AbstractCollection;
import flint.java.util.abstractlist : AbstractList;
import flint.java.util.arraylist : ArrayList, EmptyList, ImmutableList, UnmodifiableListIterator, isErasedListElement, isErasedElement, isListInterface, ErasedList, ErasedArrayList, ErasedUnmodifiableList, checkIndex;
import flint.java.util.hashset : HashSet, ErasedHashSet;
import flint.java.util.linkedhashset : LinkedHashSet;
import flint.java.util.mapentry : MapEntry;
import flint.java.util.map : Map;
import flint.java.util.hashmap : HashMap;
import flint.java.util.linkedhashmap : LinkedHashMap;
import flint.java.util.collections : Collections;
import flint.java.util.arrays : Arrays;

@safe:

// ---------------------------------------------------------------------------------------------------------------
// Optional (R5)

/// Java's `Optional`: a value that may be absent.
struct Optional(T)
{
    /// Descriptor hooks: an optional of `T` (flint.engine.aot.descriptor).
    alias __flintElementType = T;

    private T value_;
    private bool present_;

    /// Descriptor builder hook (`flint.engine.aot.descriptor`): the value, or nothing.
    static T[] __flintUnwrap(Optional self)
    {
        return self.present_ ? [self.value_] : null;
    }

    /// Descriptor builder hook: `ofNullable(value)`, or empty.
    static Optional __flintWrap(T value, bool present)
    {
        return present ? ofNullable(value) : Optional.init;
    }

    /// An `Optional` holding `value`. Throws `NullPointerException` for a null reference.
    static Optional of(T value)
    {
        if (Objects.isNull(value))
            throw new NullPointerException();
        Optional result;
        result.value_ = value;
        result.present_ = true;
        return result;
    }

    /// An `Optional` holding `value`, or empty for a null reference.
    static Optional ofNullable(T value)
    {
        return Objects.isNull(value) ? Optional.init : of(value);
    }

    /// The empty `Optional`.
    static Optional empty() pure nothrow @nogc
    {
        return Optional.init;
    }

    /// Whether a value is present.
    bool isPresent() const pure nothrow @nogc
    {
        return present_;
    }

    /// Whether no value is present.
    bool isEmpty() const pure nothrow @nogc
    {
        return !present_;
    }

    /// The value. Throws `NoSuchElementException("No value present")` when empty.
    inout(T) get() inout
    {
        if (!present_)
            throw new NoSuchElementException("No value present");
        return value_;
    }

    /// The value, or `other` when empty.
    T orElse(T other)
    {
        return present_ ? value_ : other;
    }

    /// The value, or the result of `supplier` when empty.
    T orElseGet(T delegate() @safe supplier)
    {
        return present_ ? value_ : supplier();
    }

    /// The value. Throws `NoSuchElementException("No value present")` when empty.
    T orElseThrow()
    {
        return get();
    }

    /// The value; throws what `exceptionSupplier` returns when empty.
    T orElseThrow(E : Throwable)(E delegate() @safe exceptionSupplier)
    {
        if (!present_)
            throw exceptionSupplier();
        return value_;
    }

    /// Call `action` with the value when present.
    void ifPresent(void delegate(T) @safe action)
    {
        if (present_)
            action(value_);
    }

    /// Call `action` with the value when present, else `emptyAction`.
    void ifPresentOrElse(void delegate(T) @safe action, void delegate() @safe emptyAction)
    {
        if (present_)
            action(value_);
        else
            emptyAction();
    }

    /// This `Optional` when its value matches `predicate`, else empty.
    Optional filter(bool delegate(T) @safe predicate)
    {
        return present_ && predicate(value_) ? this : Optional.init;
    }

    /// The result of `mapper` on the value, as an `Optional` (empty when the result is null).
    Optional!R map(R)(R delegate(T) @safe mapper)
    {
        return present_ ? Optional!R.ofNullable(mapper(value_)) : Optional!R.init;
    }

    /// The `Optional` that `mapper` returns for the value; empty when this is empty.
    Optional!R flatMap(R)(Optional!R delegate(T) @safe mapper)
    {
        return present_ ? mapper(value_) : Optional!R.init;
    }

    /// This `Optional` when present, else the one `supplier` returns.
    Optional or(Optional delegate() @safe supplier)
    {
        return present_ ? this : supplier();
    }

    /// A stream of the value, or an empty stream. A template, so `Optional!T` instantiates `Stream!T` only where
    /// it is called.
    Stream!T stream()()
    {
        return present_ ? Stream!T.of(value_) : Stream!T.empty();
    }

    /// Whether both are empty, or both hold equal values.
    bool opEquals(Optional other)
    {
        if (present_ != other.present_)
            return false;
        return !present_ || javaEquals(cast() value_, cast() other.value_);
    }

    /// Java's `Optional.equals`.
    bool equals(Optional other)
    {
        return opEquals(other);
    }

    /// The value's hash, or 0 when empty.
    size_t toHash() const nothrow
    {
        static if (is(T == class) || is(T == interface))
            return present_ ? 1 : 0; // a const reference cannot reach the @safe Object bridge
        else
        {
            try
                return present_ ? cast(uint) javaHashCode(value_) : 0;
            catch (Exception)
                return 0;
        }
    }

    /// `Optional[value]` or `Optional.empty`.
    string toString()
    {
        return present_ ? "Optional[" ~ valueOf(value_) ~ "]" : "Optional.empty";
    }
}

