/// A process-wide 64-bit word, updated atomically by every thread.
module flint.conc.word;

import core.atomic : atomicExchange, atomicLoad, atomicStore, cas;

@safe:

/**
 * One `long` shared by every thread and fiber, with sequentially consistent (Java volatile) ordering: what a
 * Java `volatile long` field updated through a VarHandle is. Declare it `shared`. Its operations are not
 * templates, so a module that uses it compiles none of `core.atomic`'s instantiations (one `atomicLoad` of a
 * `shared long` costs 77 DMD template instances), as `ProcessSlot` does for references.
 */
struct ProcessWord
{
    private long value;

    /// The current value.
    long get() shared nothrow @nogc
    {
        return atomicLoad(value);
    }

    /// Store `newValue`.
    void set(long newValue) shared nothrow @nogc
    {
        atomicStore(value, newValue);
    }

    /// Replace the value if it equals `expected`; whether it did.
    bool compareAndSet(long expected, long newValue) shared nothrow @nogc
    {
        return cas(&value, expected, newValue);
    }

    /// Store `newValue` and return the previous value.
    long getAndSet(long newValue) shared nothrow @nogc
    {
        return atomicExchange(&value, newValue);
    }

    /**
     * Add `delta` and return the previous value: Java's `getAndAdd` of a `long`, which wraps on overflow. A
     * compare-and-set loop over the load and swap above, so no further `core.atomic` template is instantiated.
     */
    long getAndAdd(long delta) shared nothrow @nogc
    {
        long seen = atomicLoad(value);
        while (!cas(&value, seen, seen + delta))
            seen = atomicLoad(value);
        return seen;
    }

    /**
     * `getAndAdd` of a word that holds a Java `int` (sign-extended, as `set` stores one): the sum wraps at 32 bits,
     * as Java's `int` arithmetic does, so the word keeps a sign-extended `int`.
     */
    int getAndAddInt(int delta) shared nothrow @nogc
    {
        long seen = atomicLoad(value);
        while (!cas(&value, seen, cast(long) cast(int)(seen + delta)))
            seen = atomicLoad(value);
        return cast(int) seen;
    }

    /// AND `mask` into the value and return the previous value (Java's `getAndBitwiseAnd`).
    long getAndBitwiseAnd(long mask) shared nothrow @nogc
    {
        long seen = atomicLoad(value);
        while (!cas(&value, seen, seen & mask))
            seen = atomicLoad(value);
        return seen;
    }

    /// OR `mask` into the value and return the previous value (Java's `getAndBitwiseOr`).
    long getAndBitwiseOr(long mask) shared nothrow @nogc
    {
        long seen = atomicLoad(value);
        while (!cas(&value, seen, seen | mask))
            seen = atomicLoad(value);
        return seen;
    }
}

@("ProcessWord loads, stores, compares and exchanges one shared long")
unittest
{
    shared ProcessWord word;
    assert(word.get() == 0);
    word.set(5);
    assert(!word.compareAndSet(4, 9) && word.get() == 5);
    assert(word.compareAndSet(5, 9) && word.get() == 9);
    assert(word.getAndSet(-1) == 9 && word.get() == -1);
}

@("ProcessWord adds, ANDs and ORs as Java's VarHandle and Unsafe do, wrapping a long and an int")
unittest
{
    shared ProcessWord word;
    assert(word.getAndAdd(5) == 0 && word.get() == 5);
    assert(word.getAndAdd(-7) == 5 && word.get() == -2);
    word.set(long.max);
    assert(word.getAndAdd(1) == long.max && word.get() == long.min);
    word.set(int.max);
    assert(word.getAndAddInt(1) == int.max && word.get() == int.min, "an int word wraps at 32 bits");
    assert(word.compareAndSet(int.min, 3), "the wrapped int is stored sign-extended");
    assert(word.getAndAddInt(-4) == 3 && cast(int) word.get() == -1 && word.get() == -1);
    word.set(0b1110);
    assert(word.getAndBitwiseAnd(~0b0100L) == 0b1110 && word.get() == 0b1010);
    assert(word.getAndBitwiseOr(0b0001) == 0b1010 && word.get() == 0b1011);
    word.set(-1);
    assert(word.getAndBitwiseAnd(~1) == -1 && word.get() == -2, "an int's ~WAITING keeps the sign extension");
}
