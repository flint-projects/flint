/++
`java.util.stream` (rulebook R10): a lazy, sequential `Stream!T` with Java's method names, and `Collectors`.

Elements are pulled one at a time through a delegate, so intermediate operations run lazily and short-circuiting
terminals (`findFirst`, `anyMatch`, `limit`) evaluate only what they need, in Java's order. Parallel streams are not
offered: `parallel()` returns the same sequential stream.
+/
module flint.java.util.stream;

import flint.java.lang.illegalstateexception : IllegalStateException;
import flint.java.lang.string : valueOf;
public import flint.java.util.stream.collector : Collector;
import flint.java.util.function_ : BiConsumer, Consumer, DoubleConsumer, IntConsumer, IntFunction,
    LongConsumer, Supplier, ToIntFunction, ToLongFunction;
import flint.java.util.arraylist : ArrayList;
import flint.java.util.collection : Collection;
import flint.java.util.comparator : Comparator, compareNatural, stableSort;
import flint.java.util.hashmap : HashMap;
import flint.java.util.iterator : Iterator;
import flint.java.util.linkedhashmap : LinkedHashMap;
import flint.java.util.linkedhashset : LinkedHashSet;
import flint.java.util.list : List;
import flint.java.util.map : Map;
import flint.java.util.nosuchelementexception : NoSuchElementException;
import flint.java.util.objects : Objects;
import flint.java.util.optional : Optional;
import flint.java.util.set : Set;

@safe:

/// Java's `Stream`: a lazy sequence of elements with aggregate operations.
final class Stream(T)
{
    private bool delegate(out T) @safe pull;
    private bool consumed;
    private bool derived; // an intermediate stage, not a source: Java checks forEach's action before taking it

    private this(bool delegate(out T) @safe pull) pure nothrow @nogc
    {
        this.pull = pull;
    }

    private this(bool derived, bool delegate(out T) @safe pull) pure nothrow @nogc
    {
        this.pull = pull;
        this.derived = derived;
    }

    /// A stream of a copy of `items`.
    static Stream!T ofArray(T[] items)
    {
        size_t position;
        return new Stream!T((out T next) {
            if (position >= items.length)
                return false;
            next = items[position++];
            return true;
        });
    }

    /// A stream of `items`.
    static Stream!T of(T[] items...)
    {
        return ofArray(items.dup);
    }

    /// The empty stream.
    static Stream!T empty()
    {
        return new Stream!T((out T next) => false);
    }

    /// Java's `Stream.Builder` (Java 8): append elements, then build their stream.
    interface Builder : Consumer!T
    {
        /// Append `t` and return this builder.
        final Builder add(T t)
        {
            accept(t);
            return this;
        }

        /// The stream of the appended elements. A builder builds once; a second build throws `IllegalStateException`.
        Stream!T build();
    }

    /// A new `Stream.Builder`.
    static Builder builder()
    {
        return new StreamBuilder;
    }

    private static final class StreamBuilder : Builder
    {
        private T[] items;
        private bool built;

        void accept(T t)
        {
            if (built)
                throw new IllegalStateException();
            items ~= t;
        }

        Stream!T build()
        {
            if (built)
                throw new IllegalStateException();
            built = true;
            return Stream!T.ofArray(items);
        }
    }

    /// A stream of `t`, or the empty stream when `t` is null (Java's `ofNullable`).
    static Stream!T ofNullable(T t)
    {
        static if (__traits(compiles, t is null))
        {
            if (t is null)
                return empty();
        }
        return ofArray([t]);
    }

    /// `a`'s elements, then `b`'s.
    static Stream!T concat()(Stream!T a, Stream!T b)
    {
        if (a is null || b is null)
            throwNullPointerException();
        auto first = a.take(), second = b.take();
        bool onSecond;
        return new Stream!T((out T next) {
            if (!onSecond)
            {
                if (first(next))
                    return true;
                onSecond = true;
            }
            return second(next);
        });
    }

    /// `seed`, `next(seed)`, `next(next(seed))`, ...: an infinite stream; bound it with `limit`.
    static Stream!T iterate()(T seed, T delegate(T) @safe next)
    {
        if (next is null)
            throwNullPointerException();
        bool started;
        T current = seed;
        return new Stream!T((out T element) {
            if (started)
                current = next(current);
            started = true;
            element = current;
            return true;
        });
    }

    /// `seed`, `next(seed)`, ... while `hasNext` holds; the seed is checked before it is emitted (Java's
    /// three-argument `iterate`).
    static Stream!T iterate()(T seed, bool delegate(T) @safe hasNext, T delegate(T) @safe next)
    {
        if (next is null)
            throwNullPointerException();
        if (hasNext is null)
            throwNullPointerException();
        bool started;
        T current = seed;
        return new Stream!T((out T element) {
            if (started)
                current = next(current);
            started = true;
            if (!hasNext(current))
                return false;
            element = current;
            return true;
        });
    }

    /// `supplier()`'s results, forever: an infinite stream; bound it with `limit`.
    static Stream!T generate()(Supplier!T supplier)
    {
        if (supplier is null)
            throwNullPointerException();
        return new Stream!T((out T next) { next = supplier.get(); return true; });
    }

    private bool delegate(out T) @safe take()
    {
        if (consumed)
            throw new IllegalStateException("stream has already been operated upon or closed");
        consumed = true;
        return pull;
    }

    /// The elements matching `predicate`.
    Stream!T filter()(bool delegate(T) @safe predicate)
    {
        if (predicate is null)
            throwNullPointerException();
        auto source = take();
        return new Stream!T(true, (out T next) {
            while (source(next))
                if (predicate(next))
                    return true;
            return false;
        });
    }

    /// The longest prefix whose elements satisfy `predicate` (Java 9's `takeWhile`).
    Stream!T takeWhile()(bool delegate(T) @safe predicate)
    {
        if (predicate is null)
            throwNullPointerException();
        auto source = take();
        bool taking = true;
        return new Stream!T(true, (out T next) {
            if (!taking || !source(next))
                return false;
            if (!predicate(next))
            {
                taking = false;
                return false;
            }
            return true;
        });
    }

    /// The elements after the longest prefix whose elements satisfy `predicate` (Java 9's `dropWhile`).
    Stream!T dropWhile()(bool delegate(T) @safe predicate)
    {
        if (predicate is null)
            throwNullPointerException();
        auto source = take();
        bool dropping = true;
        return new Stream!T(true, (out T next) {
            if (dropping)
            {
                while (source(next))
                    if (!predicate(next))
                    {
                        dropping = false;
                        return true;
                    }
                return false;
            }
            return source(next);
        });
    }

    /// Each element transformed by `mapper`.
    Stream!R map(R)(R delegate(T) @safe mapper)
    {
        if (mapper is null)
            throwNullPointerException();
        auto source = take();
        return new Stream!R(true, (out R next) {
            T element;
            if (!source(element))
                return false;
            next = mapper(element);
            return true;
        });
    }

    /// The elements of the stream `mapper` returns for each element, in order.
    Stream!R flatMap(R)(Stream!R delegate(T) @safe mapper)
    {
        if (mapper is null)
            throwNullPointerException();
        auto source = take();
        bool delegate(out R) @safe inner;
        return new Stream!R(true, (out R next) {
            for (;;)
            {
                if (inner !is null && inner(next))
                    return true;
                T element;
                if (!source(element))
                    return false;
                auto mapped = mapper(element);
                inner = mapped is null ? null : mapped.take();
            }
        });
    }

    /// Java's `mapToInt`: each element as an `int`.
    Stream!int mapToInt()(int delegate(T) @safe mapper)
    {
        return map!int(mapper);
    }

    /// Java's `mapToLong`: each element as a `long`.
    Stream!long mapToLong()(long delegate(T) @safe mapper)
    {
        return map!long(mapper);
    }

    /// Java's `mapToDouble`: each element as a `double`.
    Stream!double mapToDouble()(double delegate(T) @safe mapper)
    {
        return map!double(mapper);
    }

    /// Java's `flatMapToInt`: each element replaced by the elements of an `int` stream.
    Stream!int flatMapToInt()(Stream!int delegate(T) @safe mapper)
    {
        return flatMap!int(mapper);
    }

    /// Java's `flatMapToLong`: each element replaced by the elements of a `long` stream.
    Stream!long flatMapToLong()(Stream!long delegate(T) @safe mapper)
    {
        return flatMap!long(mapper);
    }

    /// Java's `flatMapToDouble`: each element replaced by the elements of a `double` stream.
    Stream!double flatMapToDouble()(Stream!double delegate(T) @safe mapper)
    {
        return flatMap!double(mapper);
    }

    /// Replace each element with the elements `mapper` passes to its sink, in order (Java 16's `mapMulti`). The
    /// mapper runs only when the stream is pulled, and the elements it emitted before throwing are still delivered
    /// before the throw, as Java's push sink does.
    Stream!R mapMulti(R)(void delegate(T, Consumer!R) @safe mapper)
    {
        if (mapper is null)
            throwNullPointerException();
        auto source = take();
        R[] buffer;
        size_t position;
        Exception failure;
        auto sink = Consumer!R.of((R value) { buffer ~= value; });
        return new Stream!R(true, (out R next) {
            for (;;)
            {
                if (position < buffer.length)
                {
                    next = buffer[position++];
                    return true;
                }
                if (failure !is null)
                {
                    auto error = failure;
                    failure = null;
                    throw error;
                }
                T element;
                if (!source(element))
                    return false;
                buffer.length = 0;
                position = 0;
                try
                    mapper(element, sink);
                catch (Exception error)
                    failure = error;
            }
        });
    }

    /// Java's `mapMultiToInt`: replace each element with the `int`s `mapper` passes to its sink.
    Stream!int mapMultiToInt()(void delegate(T, IntConsumer) @safe mapper)
    {
        return mapMultiIntLike!(int, IntConsumer)(mapper);
    }

    /// Java's `mapMultiToLong`: replace each element with the `long`s `mapper` passes to its sink.
    Stream!long mapMultiToLong()(void delegate(T, LongConsumer) @safe mapper)
    {
        return mapMultiIntLike!(long, LongConsumer)(mapper);
    }

    /// Java's `mapMultiToDouble`: replace each element with the `double`s `mapper` passes to its sink.
    Stream!double mapMultiToDouble()(void delegate(T, DoubleConsumer) @safe mapper)
    {
        return mapMultiIntLike!(double, DoubleConsumer)(mapper);
    }

    private Stream!R mapMultiIntLike(R, C)(void delegate(T, C) @safe mapper)
    {
        if (mapper is null)
            throwNullPointerException();
        auto source = take();
        R[] buffer;
        size_t position;
        Exception failure;
        auto sink = C.of((R value) { buffer ~= value; });
        return new Stream!R(true, (out R next) {
            for (;;)
            {
                if (position < buffer.length)
                {
                    next = buffer[position++];
                    return true;
                }
                if (failure !is null)
                {
                    auto error = failure;
                    failure = null;
                    throw error;
                }
                T element;
                if (!source(element))
                    return false;
                buffer.length = 0;
                position = 0;
                try
                    mapper(element, sink);
                catch (Exception error)
                    failure = error;
            }
        });
    }

    /// The elements without duplicates, keeping the first occurrence. Reference elements use equals/hashCode (so an
    /// array element is kept by identity, as `Object.equals` does), and `float`/`double` elements use
    /// `Float.equals`/`Double.equals` (all NaNs are one value, and the signed zeros are distinct).
    Stream!T distinct()()
    {
        auto source = take();
        static if (is(T : E[], E))
            return distinctByIdentity(source);
        else static if (is(T == float) || is(T == double))
            return distinctByJavaFloating(source);
        else static if (!__traits(compiles, { bool[T] probe; probe[T.init] = true; }))
            return distinctByValue(source);
        else
            return distinctByHash(source);
    }

    /// Distinct elements kept by reference identity: Java's array elements, where `Object.equals` is identity, so two
    /// distinct arrays with equal contents are both kept (Java's `List<Object[]>` keeps each row). A slice cannot key
    /// an associative array, so keep them in an array and compare pointers. A function template, so only the branch
    /// `distinct` selects is instantiated for an element type.
    private static Stream!E distinctByIdentity(E)(bool delegate(out E) @safe source)
    {
        E[] seen;
        return new Stream!E(true, (out E next) {
            while (source(next))
                if (keepDistinctIdentity(seen, next))
                    return true;
            return false;
        });
    }

    /// Distinct elements kept by value: an element type that cannot key an associative array.
    private static Stream!E distinctByValue(E)(bool delegate(out E) @safe source)
    {
        E[] seen;
        return new Stream!E(true, (out E next) {
            while (source(next))
                if (keepDistinctValue(seen, next))
                    return true;
            return false;
        });
    }

    /// Distinct elements kept by equals/hashCode, as Java's `HashSet` does.
    private static Stream!E distinctByHash(E)(bool delegate(out E) @safe source)
    {
        bool[E] seen;
        return new Stream!E(true, (out E next) {
            while (source(next))
            {
                if (next in seen)
                    continue;
                seen[next] = true;
                return true;
            }
            return false;
        });
    }

    /// Add `next` to `seen` by reference identity; true when it was not already there.
    private static bool keepDistinctIdentity(E)(ref E[] seen, E next)
    {
        foreach (previous; seen)
            if (previous is next)
                return false;
        seen ~= next;
        return true;
    }

    /// Add `next` to `seen` by value; true when it was not already there.
    private static bool keepDistinctValue(E)(ref E[] seen, E next)
    {
        foreach (previous; seen)
            if (previous == next)
                return false;
        seen ~= next;
        return true;
    }

    /// Distinct floating-point elements with Java's `Double.equals`/`Float.equals`: every NaN is one value, and the
    /// signed zeros are distinct. D's associative-array equality is the opposite on both counts, so key by Java's
    /// canonicalized bits instead. A function template, so only the floating branch is instantiated.
    private static Stream!E distinctByJavaFloating(E)(bool delegate(out E) @safe source)
    {
        static if (is(E == double))
            bool[ulong] seen;
        else
            bool[uint] seen;
        return new Stream!E(true, (out E next) {
            while (source(next))
            {
                auto key = javaFloatingBits(next);
                if (key in seen)
                    continue;
                seen[key] = true;
                return true;
            }
            return false;
        });
    }

    /// Java's `Double.doubleToLongBits`/`Float.floatToIntBits` key: NaNs collapse to Java's canonical pattern and a
    /// zero keeps its sign.
    private static auto javaFloatingBits(E)(E value)
    {
        static if (is(E == double))
        {
            union Bits
            {
                double value;
                ulong bits;
            }

            Bits b = Bits(value);
            const exponent = b.bits & 0x7ff0_0000_0000_0000UL;
            const mantissa = b.bits & 0x000f_ffff_ffff_ffffUL;
            if (exponent == 0x7ff0_0000_0000_0000UL && mantissa != 0)
                return 0x7ff8_0000_0000_0000UL;
            return b.bits;
        }
        else
        {
            union Bits
            {
                float value;
                uint bits;
            }

            Bits b = Bits(value);
            const exponent = b.bits & 0x7f80_0000U;
            const mantissa = b.bits & 0x007f_ffffU;
            if (exponent == 0x7f80_0000U && mantissa != 0)
                return 0x7fc0_0000U;
            return b.bits;
        }
    }

    /// The elements in natural order (stable), sorted on the first pull. After a failure, a retried pull keeps the
    /// elements already pulled, as Java's sorting sink does: it pulls on after an upstream failure and sorts again
    /// after a comparison failure.
    Stream!T sorted()()
    {
        auto source = take();
        T[] items;
        size_t position;
        bool ready;
        return new Stream!T(true, (out T next) {
            if (!ready)
            {
                pullAll(source, items);
                stableSort(items, (T a, T b) => compareNatural(a, b));
                ready = true;
            }
            if (position >= items.length)
                return false;
            next = items[position++];
            return true;
        });
    }

    /// The elements ordered by `comparator` (stable), sorted on the first pull and retried as `sorted()` is. As in
    /// Java, the upstream is taken before a null `comparator` throws `NullPointerException`.
    Stream!T sorted()(Comparator!T comparator)
    {
        auto source = take();
        if (comparator is null)
            throwNullPointerException();
        T[] items;
        size_t position;
        bool ready;
        return new Stream!T(true, (out T next) {
            if (!ready)
            {
                pullAll(source, items);
                stableSort(items, &comparator.compare);
                ready = true;
            }
            if (position >= items.length)
                return false;
            next = items[position++];
            return true;
        });
    }

    /// The elements ordered by `compare` (stable). Unlike the `Comparator` overload, this Flint convenience sorts when
    /// called, so `compare` can be a borrowed `scope` delegate.
    Stream!T sorted()(int delegate(T, T) @safe compare)
    {
        auto items = toArray();
        stableSort(items, compare);
        return ofArray(items);
    }

    /// Each element, after calling `action` on it as it passes.
    Stream!T peek()(void delegate(T) @safe action)
    {
        if (action is null)
            throwNullPointerException();
        auto source = take();
        return new Stream!T(true, (out T next) {
            if (!source(next))
                return false;
            action(next);
            return true;
        });
    }

    /// At most the first `maxSize` elements.
    Stream!T limit()(long maxSize)
    {
        if (maxSize < 0)
            throw new IllegalArgumentException(valueOf(maxSize));
        auto source = take();
        long taken;
        return new Stream!T(true, (out T next) {
            if (taken >= maxSize || !source(next))
                return false;
            taken++;
            return true;
        });
    }

    /// The elements after the first `n`.
    Stream!T skip()(long n)
    {
        if (n < 0)
            throw new IllegalArgumentException(valueOf(n));
        auto source = take();
        long skipped;
        return new Stream!T(true, (out T next) {
            while (skipped < n)
            {
                T ignored;
                if (!source(ignored))
                    return false;
                skipped++;
            }
            return source(next);
        });
    }

    /// The same stream: Flint streams are sequential.
    Stream!T parallel() pure nothrow @nogc
    {
        return this;
    }

    /// The same stream.
    Stream!T sequential() pure nothrow @nogc
    {
        return this;
    }

    /// The same stream: Flint streams are sequential, so there is no other order to drop.
    Stream!T unordered() pure nothrow @nogc
    {
        return this;
    }

    /// Call `action` on each element. A null `action` throws `NullPointerException`: a derived stage checks it
    /// first, while a source stream is taken (and spent) before the check, as Java's head pipeline does.
    void forEach()(void delegate(T) @safe action)
    {
        if (action is null)
            rejectNullAction();
        auto source = take();
        T next;
        while (source(next))
            action(next);
    }

    pragma(inline, false) private noreturn rejectNullAction()
    {
        if (!derived)
            take();
        throwNullPointerException();
    }

    /// Call `action` on each element, in order.
    void forEachOrdered()(void delegate(T) @safe action)
    {
        forEach(action);
    }

    /// The elements as a new D array.
    T[] toArray()()
    {
        return drain(take());
    }

    /// Java's typed `toArray(IntFunction<A[]>)`: read the elements, then call `generator` once with their count and
    /// copy them into the array it returns, in order. Extra slots the generator's array has stay at their default.
    /// A null `generator` throws `NullPointerException` before the source is taken. D requires the generator's
    /// element type to accept the stream's element type, so where Java's unrelated types fail a store with
    /// `ArrayStoreException`, the call does not compile.
    A[] toArray(A)(IntFunction!(A[]) generator)
    {
        if (generator is null)
            throwNullPointerException();
        return toArray!A(generator.asDelegate());
    }

    /// The same with a D delegate (R9).
    A[] toArray(A)(A[]delegate(int) @safe generator)
    {
        if (generator is null)
            throwNullPointerException();
        auto source = take();
        T[] items = drain(source);
        A[] result = generator(cast(int) items.length);
        foreach (i, item; items)
            result[i] = item;
        return result;
    }

    /// Append every remaining element of `source` to `items`, then drop `source`. A throwing `source` stays set, with
    /// the elements pulled so far kept, so a retry pulls on.
    private static void pullAll(ref bool delegate(out T) @safe source, ref T[] items)
    {
        if (source is null)
            return;
        T next;
        while (source(next))
            items ~= next;
        source = null;
    }

    private static T[] drain(scope bool delegate(out T) @safe source)
    {
        T[] result;
        T next;
        while (source(next))
            result ~= next;
        return result;
    }

    /// The elements as an unmodifiable list (Java 16's `Stream.toList`).
    List!T toList()()
    {
        return List!T.of(toArray());
    }

    /// Collect the elements with a collector from `Collectors`, or a Java `Collector`. As in Java, the collector
    /// supplies its container before the first element is pulled, accumulates each element as it is read and finishes
    /// after the last. A collector offering only `apply(T[])` receives every element at once.
    auto collect(C)(C collector)
    {
        import flint.java.util.stream.collector : Collector, collectWith;

        static if (is(C : Collector!(T, A, R), A, R))
            return collectWith!(T, A, R)(collector, &take);
        else static if (is(typeof(collector.supply!T())))
        {
            auto source = take();
            auto state = collector.supply!T();
            T next;
            while (source(next))
                collector.accumulate(state, next);
            return collector.finish(state);
        }
        else
            return collector.apply(toArray());
    }

    /// Java's three-argument `collect`: `supplier` makes the container before the first element is pulled,
    /// `accumulator` adds each element as it is read, and the container is the result. A sequential stream never
    /// calls `combiner`, but as in Java a null one throws `NullPointerException` before the source is taken.
    R collect(R)(R delegate() @safe supplier, void delegate(R, T) @safe accumulator, void delegate(R, R) @safe combiner)
    {
        if (supplier is null || accumulator is null || combiner is null)
            throwNullPointerException();
        auto source = take();
        R container = supplier();
        T next;
        while (source(next))
            accumulator(container, next);
        return container;
    }

    /// The same with Java's functional interfaces (R9).
    R collect(R)(Supplier!R supplier, BiConsumer!(R, T) accumulator, BiConsumer!(R, R) combiner)
    {
        if (supplier is null || accumulator is null || combiner is null)
            throwNullPointerException();
        return collect!R(supplier.asDelegate(), accumulator.asDelegate(), combiner.asDelegate());
    }

    /// How many elements.
    long count()()
    {
        auto source = take();
        long n;
        T next;
        while (source(next))
            n++;
        return n;
    }

    /// The first element, or empty. Throws `NullPointerException` when that element is null.
    Optional!T findFirst()()
    {
        auto source = take();
        T next;
        return source(next) ? Optional!T.of(next) : Optional!T.empty();
    }

    /// Some element (the first: Flint streams are sequential), or empty.
    Optional!T findAny()()
    {
        return findFirst();
    }

    /// Whether any element matches.
    bool anyMatch()(bool delegate(T) @safe predicate)
    {
        if (predicate is null)
            throwNullPointerException();
        auto source = take();
        T next;
        while (source(next))
            if (predicate(next))
                return true;
        return false;
    }

    /// Whether every element matches (true for an empty stream).
    bool allMatch()(bool delegate(T) @safe predicate)
    {
        if (predicate is null)
            throwNullPointerException();
        auto source = take();
        T next;
        while (source(next))
            if (!predicate(next))
                return false;
        return true;
    }

    /// Whether no element matches.
    bool noneMatch()(bool delegate(T) @safe predicate)
    {
        return !anyMatch(predicate);
    }

    /// The least element under `comparator`, or empty.
    Optional!T min()(Comparator!T comparator)
    {
        if (comparator is null)
            throwNullPointerException();
        return reduce((T a, T b) => comparator.compare(a, b) <= 0 ? a : b);
    }

    /// The greatest element under `comparator`, or empty.
    Optional!T max()(Comparator!T comparator)
    {
        if (comparator is null)
            throwNullPointerException();
        return reduce((T a, T b) => comparator.compare(a, b) >= 0 ? a : b);
    }

    /// Fold the elements with `accumulator`, starting from `identity`.
    T reduce()(T identity, T delegate(T, T) @safe accumulator)
    {
        if (accumulator is null)
            throwNullPointerException();
        auto source = take();
        T result = identity, next;
        while (source(next))
            result = accumulator(result, next);
        return result;
    }

    /// Java's three-argument `reduce`: fold the elements with `accumulator`, starting from `identity`. A sequential
    /// stream never calls `combiner`, but as in Java a null one throws `NullPointerException` before the source is
    /// taken. `identity` may be null, as in Java.
    U reduce(U)(U identity, U delegate(U, T) @safe accumulator, U delegate(U, U) @safe combiner)
    {
        if (accumulator is null || combiner is null)
            throwNullPointerException();
        auto source = take();
        U result = identity;
        T next;
        while (source(next))
            result = accumulator(result, next);
        return result;
    }

    /// Fold the elements with `accumulator`; empty for an empty stream. Throws `NullPointerException` for a null result.
    Optional!T reduce()(T delegate(T, T) @safe accumulator)
    {
        if (accumulator is null)
            throwNullPointerException();
        auto source = take();
        T result, next;
        if (!source(result))
            return Optional!T.empty();
        while (source(next))
            result = accumulator(result, next);
        return Optional!T.of(result);
    }

    static if (__traits(isArithmetic, T))
    {
        /// The sum of the elements (Java's `IntStream.sum`).
        T sum()()
        {
            return reduce(cast(T) 0, (T a, T b) => cast(T)(a + b));
        }
    }

    /// An iterator over the remaining elements.
    Iterator!T iterator()()
    {
        return new StreamIterator!T(take());
    }
}

private final class StreamIterator(T) : Iterator!T
{
    private bool delegate(out T) @safe source;
    private bool buffered, finished;
    private T buffer;

    this(bool delegate(out T) @safe source) pure nothrow @nogc
    {
        this.source = source;
    }

    bool hasNext()
    {
        if (!buffered && !finished)
        {
            buffered = source(buffer);
            finished = !buffered;
        }
        return buffered;
    }

    T next()
    {
        if (!hasNext())
            throw new NoSuchElementException();
        buffered = false;
        return buffer;
    }

    void remove()
    {
        import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;

        throw new UnsupportedOperationException("remove");
    }
}

private import flint.java.lang.illegalargumentexception : IllegalArgumentException;

// Java's eager `Objects.requireNonNull` on a stage or terminal callback, before the source is taken (R8). One
// out-of-line cold throw keeps each operation's common path small.
pragma(inline, false) private noreturn throwNullPointerException(string message = null)
{
    import flint.java.lang.nullpointerexception : NullPointerException;

    throw new NullPointerException(message);
}

// Java's eager `Objects.requireNonNull(argument, name)` on the collector factories that check at construction.
private F requireCollectorFunction(F)(F function_, string name)
{
    static if (__traits(compiles, function_ is null))
        if (function_ is null)
            throwNullPointerException(name);
    return function_;
}

/// Java's `Collectors`: the common terminal reductions for `Stream.collect`.
struct Collectors
{
    /// The elements in the collection `collectionFactory` supplies. The factory is applied when collection starts,
    /// as Java's `Collectors.toCollection` does: a null factory throws when collection starts, even for an empty
    /// stream.
    static ToCollection!(S) toCollection(S)(S collectionFactory)
    {
        return ToCollection!(S)(collectionFactory);
    }

    /// The elements as a mutable `ArrayList`.
    static ToList toList() pure nothrow @nogc
    {
        return ToList.init;
    }

    /// The elements as an unmodifiable list.
    static ToUnmodifiableList toUnmodifiableList() pure nothrow @nogc
    {
        return ToUnmodifiableList.init;
    }

    /// The elements as a mutable `HashSet` (insertion order).
    static ToSet toSet() pure nothrow @nogc
    {
        return ToSet.init;
    }

    /// The elements as an unmodifiable `Set`, without duplicates. A null element throws `NullPointerException`
    /// after every element has been accumulated, as Java's `Set.copyOf` does.
    static ToUnmodifiableSet toUnmodifiableSet() pure nothrow @nogc
    {
        return ToUnmodifiableSet.init;
    }

    /// The elements as strings, concatenated with `delimiter`, between `prefix` and `suffix`.
    static Joining joining(string delimiter = "", string prefix = "", string suffix = "") pure nothrow @nogc
    {
        return Joining(delimiter, prefix, suffix);
    }

    /// The number of elements.
    static Counting counting() pure nothrow @nogc
    {
        return Counting.init;
    }

    /// The least element under `comparator`, or empty. A null `comparator` throws `NullPointerException` when the
    /// collector is made, as Java's `BinaryOperator.minBy` does.
    static MinBy!(Comparator!E) minBy(E)(Comparator!E comparator)
    {
        if (comparator is null)
            throwNullPointerException();
        return MinBy!(Comparator!E)(comparator);
    }

    /// The greatest element under `comparator`, or empty. A null `comparator` throws `NullPointerException` when the
    /// collector is made.
    static MaxBy!(Comparator!E) maxBy(E)(Comparator!E comparator)
    {
        if (comparator is null)
            throwNullPointerException();
        return MaxBy!(Comparator!E)(comparator);
    }

    /// The elements folded left with `op`, or empty. As in Java, a null `op` throws only when a second element is
    /// folded, and a fold result of null ends the collection as an empty `Optional`.
    static ReducingOptional!Op reducing(Op)(Op op)
    {
        return ReducingOptional!Op(op);
    }

    /// The elements folded left with `op`, starting from `identity`.
    static ReducingValue!(Id, Op) reducing(Id, Op)(Id identity, Op op)
    {
        return ReducingValue!(Id, Op)(identity, op);
    }

    /// The elements mapped by `mapper` and folded left with `op`, starting from `identity`.
    static ReducingMapped!(Id, F, Op) reducing(Id, F, Op)(Id identity, F mapper, Op op)
    {
        return ReducingMapped!(Id, F, Op)(identity, mapper, op);
    }

    /// The sum of `mapper`'s results, as Java's wrapping `int`.
    static SummingInt!M summingInt(M)(M mapper)
    {
        return SummingInt!M(mapper);
    }

    /// The sum of `mapper`'s results, as Java's wrapping `long`.
    static SummingLong!M summingLong(M)(M mapper)
    {
        return SummingLong!M(mapper);
    }

    /// The mean of `mapper`'s results, or `0.0` for no elements.
    static AveragingInt!M averagingInt(M)(M mapper)
    {
        return AveragingInt!M(mapper);
    }

    /// The mean of `mapper`'s results, or `0.0` for no elements.
    static AveragingLong!M averagingLong(M)(M mapper)
    {
        return AveragingLong!M(mapper);
    }

    /// A map from `keyMapper`'s result to `valueMapper`'s. A duplicate key throws `IllegalStateException`, a null
    /// value `NullPointerException`.
    static ToMap!(KF, VF) toMap(KF, VF)(KF keyMapper, VF valueMapper)
    {
        return ToMap!(KF, VF)(keyMapper, valueMapper);
    }

    /// The same, merging a duplicate key's values with `mergeFunction`. A null value throws `NullPointerException`
    /// when the element is read, and a `mergeFunction` result of null removes the key, as Java's `Map.merge` does.
    static ToMapMerge!(KF, VF, MF) toMap(KF, VF, MF)(KF keyMapper, VF valueMapper, MF mergeFunction)
    {
        return ToMapMerge!(KF, VF, MF)(keyMapper, valueMapper, mergeFunction);
    }

    /// The same, collecting into the map `mapFactory` supplies. The factory, mappers and merge function are applied
    /// lazily, as Java's `Collectors.toMap(keyMapper, valueMapper, mergeFunction, mapFactory)` does: a null factory
    /// throws when collection starts, a null mapper, value or merge function when an element reaches it.
    static ToMapFactory!(KF, VF, MF, S) toMap(KF, VF, MF, S)(KF keyMapper, VF valueMapper,
            MF mergeFunction, S mapFactory)
    {
        return ToMapFactory!(KF, VF, MF, S)(keyMapper, valueMapper, mergeFunction, mapFactory);
    }

    /// An unmodifiable map from `keyMapper`'s result to `valueMapper`'s. Both arguments are checked at
    /// construction; a duplicate key throws `IllegalStateException` when it is read, a null value
    /// `NullPointerException` when it is read, and a null key `NullPointerException` when the map is finished.
    static ToUnmodifiableMap!(KF, VF) toUnmodifiableMap(KF, VF)(KF keyMapper, VF valueMapper)
    {
        requireCollectorFunction(keyMapper, "keyMapper");
        requireCollectorFunction(valueMapper, "valueMapper");
        return ToUnmodifiableMap!(KF, VF)(keyMapper, valueMapper);
    }

    /// The same, merging a duplicate key's values with `mergeFunction`. Its null result removes the key.
    static ToUnmodifiableMapMerge!(KF, VF, MF) toUnmodifiableMap(KF, VF, MF)(KF keyMapper,
            VF valueMapper, MF mergeFunction)
    {
        requireCollectorFunction(keyMapper, "keyMapper");
        requireCollectorFunction(valueMapper, "valueMapper");
        requireCollectorFunction(mergeFunction, "mergeFunction");
        return ToUnmodifiableMapMerge!(KF, VF, MF)(keyMapper, valueMapper, mergeFunction);
    }

    /// The elements grouped into lists by `classifier`'s result, in first-seen order. A null result throws
    /// `NullPointerException`.
    static GroupingBy!F groupingBy(F)(F classifier)
    {
        return GroupingBy!F(classifier);
    }

    /// The elements grouped by `classifier`'s result and collected in each group by `downstream`.
    static GroupingByDownstream!(F, D) groupingBy(F, D)(F classifier, D downstream)
    {
        requireCollectorFunction(downstream, "downstream");
        return GroupingByDownstream!(F, D)(classifier, downstream);
    }

    /// The same, collecting into the map `mapFactory` supplies. The downstream is checked when the collector is
    /// made, while the factory and classifier are applied lazily, as Java's `groupingBy(classifier, mapFactory,
    /// downstream)` does: a null factory throws when collection starts, a null classifier when an element reaches it.
    static GroupingByFactory!(F, S, D) groupingBy(F, S, D)(F classifier, S mapFactory, D downstream)
    {
        requireCollectorFunction(downstream, "downstream");
        return GroupingByFactory!(F, S, D)(classifier, mapFactory, downstream);
    }

    /// The elements split into the partitions `predicate` selects, each collected as a list. Both the `false` and
    /// `true` keys are always present, in that order, an empty partition being an empty list. A null `predicate` is
    /// applied lazily, as Java's `partitioningBy(Predicate)` does.
    static PartitioningBy!(P, ToList) partitioningBy(P)(P predicate)
    {
        return PartitioningBy!(P, ToList)(predicate, ToList.init);
    }

    /// The same, with each partition reduced by `downstream`. A null `downstream` throws at construction, while a
    /// null `predicate` is applied lazily.
    static PartitioningBy!(P, D) partitioningBy(P, D)(P predicate, D downstream)
    {
        requireCollectorFunction(downstream, "downstream");
        return PartitioningBy!(P, D)(predicate, downstream);
    }

    /// Each element collected by both `downstream1` and `downstream2`, whose results `merger` combines. All three
    /// arguments are checked when the collector is made, as Java's `Collectors.teeing` does.
    static Teeing!(D1, D2, M) teeing(D1, D2, M)(D1 downstream1, D2 downstream2, M merger)
    {
        requireCollectorFunction(downstream1, "downstream1");
        requireCollectorFunction(downstream2, "downstream2");
        requireCollectorFunction(merger, "merger");
        return Teeing!(D1, D2, M)(downstream1, downstream2, merger);
    }

    /// `mapper`'s result for each element, collected by `downstream`. As Java does when it builds the composed
    /// collector, a null `downstream` throws at construction; a null `mapper` is applied lazily.
    static Mapping!(F, D) mapping(F, D)(F mapper, D downstream)
    {
        requireCollectorFunction(downstream, "downstream");
        return Mapping!(F, D)(mapper, downstream);
    }

    /// The elements matching `predicate`, collected by `downstream`. A null `predicate` is applied lazily.
    static Filtering!(P, D) filtering(P, D)(P predicate, D downstream)
    {
        requireCollectorFunction(downstream, "downstream");
        return Filtering!(P, D)(predicate, downstream);
    }

    /// `downstream`'s result, then `finisher`'s. Both arguments are checked at construction with Java's
    /// `NullPointerException`, as `Collectors.collectingAndThen` does.
    static CollectingAndThen!(D, F) collectingAndThen(D, F)(D downstream, F finisher)
    {
        requireCollectorFunction(downstream, "downstream");
        requireCollectorFunction(finisher, "finisher");
        return CollectingAndThen!(D, F)(downstream, finisher);
    }
}

/++
The collectors share one static protocol, which `Stream.collect` drives: `supply!E()` makes the container,
`accumulate(container, element)` adds each element and `finish(container)` returns the result. `apply(items)` runs the
same three steps over a D array.
+/
private auto collectArray(C, E)(ref C collector, E[] items)
{
    auto state = collector.supply!E();
    foreach (e; items)
        collector.accumulate(state, e);
    return collector.finish(state);
}

// The container of a `minBy`/`maxBy`/`reducing(op)` collector: Java's `Optional.ofNullable` at the end distinguishes
// an empty fold from a fold that produced null.
private struct MinState(T)
{
    T value;
    bool present;
}

private struct OptionalBox(T)
{
    T value;
    bool present;
}

private struct AverageState
{
    long count;
    long sum;
}

// A collector composed over a downstream one holds the downstream container and forwards to the downstream
// collector's `supply`/`accumulate`/`finish` (the same structural protocol `Stream.collect` drives), so a composed
// collector needs no nominal `Collector`. The container type is whatever the downstream collector supplies for the
// element type it receives: the mapped type for `mapping`, the stream's own for `filtering`/`collectingAndThen`.
private struct DownstreamStage(D, U)
{
    typeof(D.init.supply!U()) inner;
}

// `groupingBy(classifier, downstream)`: one downstream container per group, keyed by the classifier's result. A
// holder class keeps the group's container off the map's value slot as a struct (a map boxes a struct value into an
// `Any`, which the grouping never needs), and gives `accumulate` a stable place to mutate.
private final class GroupHolder(D, E)
{
    typeof(D.init.supply!E()) value;

    this(typeof(D.init.supply!E()) value)
    {
        this.value = value;
    }
}

private struct GroupingStage(K, D, E)
{
    LinkedHashMap!(K, GroupHolder!(D, E)) groups;
}

// The same for a map the caller supplies: `result` is the factory's map (finished into at the end), while the
// downstream containers are held per group until then.
private struct GroupingFactoryStage(K, M, D, E)
{
    M result;
    LinkedHashMap!(K, GroupHolder!(D, E)) groups;
}

// `partitioningBy`: the `false` and `true` partitions' downstream containers, both made before the first element, so
// a partition with no elements still finishes to its downstream's empty result.
private struct PartitionStage(A)
{
    A forFalse;
    A forTrue;
}

// `teeing`: the two downstream collectors' containers, both made before the first element.
private struct TeePair(A1, A2)
{
    A1 left;
    A2 right;
}

// The type a downstream collector finishes with, without needing an lvalue container. Used only in `typeof`.
private auto downstreamResult(D, C)()
{
    D collector;
    C container;
    return collector.finish(container);
}

// A functional argument may be a D delegate/function or Java's interface; these call whichever it is, and throw
// Java's `NullPointerException` when a null is actually applied (lazily, as the collectors that do not check at
// construction do).
private auto callBinary(Op, E)(Op op, E left, E right)
{
    static if (__traits(compiles, op is null))
        if (op is null)
            throwNullPointerException();
    static if (__traits(compiles, op.apply(left, right)))
        return op.apply(left, right);
    else
        return op(left, right);
}

// The same for a two-argument function whose arguments have different types, as `teeing`'s merger's do.
private auto callBi(Op, L, R)(Op op, L left, R right)
{
    static if (__traits(compiles, op is null))
        if (op is null)
            throwNullPointerException();
    static if (__traits(compiles, op.apply(left, right)))
        return op.apply(left, right);
    else
        return op(left, right);
}

private auto callFunction(F, E)(F function_, E value)
{
    static if (__traits(compiles, function_ is null))
        if (function_ is null)
            throwNullPointerException();
    static if (__traits(compiles, function_.apply(value)))
        return function_.apply(value);
    else
        return function_(value);
}

private auto callSupplier(S)(S supplier)
{
    static if (__traits(compiles, supplier is null))
        if (supplier is null)
            throwNullPointerException();
    static if (__traits(compiles, supplier.get()))
        return supplier.get();
    else
        return supplier();
}

private int callAsInt(M, E)(M mapper, E value)
{
    static if (__traits(compiles, mapper is null))
        if (mapper is null)
            throwNullPointerException();
    static if (__traits(compiles, mapper.applyAsInt(value)))
        return mapper.applyAsInt(value);
    else
        return cast(int) mapper(value);
}

private long callAsLong(M, E)(M mapper, E value)
{
    static if (__traits(compiles, mapper is null))
        if (mapper is null)
            throwNullPointerException();
    static if (__traits(compiles, mapper.applyAsLong(value)))
        return mapper.applyAsLong(value);
    else
        return cast(long) mapper(value);
}

private bool callPredicate(P, E)(P predicate, E value)
{
    static if (__traits(compiles, predicate is null))
        if (predicate is null)
            throwNullPointerException();
    static if (__traits(compiles, predicate.test(value)))
        return predicate.test(value);
    else
        return predicate(value);
}

/// `Collectors.toCollection(collectionFactory)`.
struct ToCollection(S)
{
    /// Supplies the collection to collect into.
    S collectionFactory;

    /// The collection `collectionFactory` supplies, before the first element is read.
    auto supply(E)()
    {
        return callSupplier(collectionFactory);
    }

    /// Add `element` to `collection`. A null collection throws `NullPointerException`, as Java's
    /// `Collection.add` dereference does.
    void accumulate(C, E)(C collection, E element)
    {
        static if (__traits(compiles, collection is null))
            if (collection is null)
                throwNullPointerException();
        collection.add(element);
    }

    /// The supplied collection.
    C finish(C)(C collection)
    {
        return collection;
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.toList()`.
struct ToList
{
    /// A new, empty `ArrayList`.
    ArrayList!E supply(E)()
    {
        return new ArrayList!E();
    }

    /// Add `element`.
    void accumulate(E)(ArrayList!E list, E element)
    {
        list.add(element);
    }

    /// The list.
    List!E finish(E)(ArrayList!E list)
    {
        return list;
    }

    /// Collect `items`.
    List!E apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.toUnmodifiableList()`.
struct ToUnmodifiableList
{
    /// No elements yet.
    E[] supply(E)()
    {
        return null;
    }

    /// Append `element`.
    void accumulate(E)(ref E[] items, E element)
    {
        items ~= element;
    }

    /// The elements as an unmodifiable list. Throws `NullPointerException` for a null element, as Java's does after
    /// accumulating them all.
    List!E finish(E)(ref E[] items)
    {
        foreach (e; items)
            if (Objects.isNull(e))
                throwNullPointerException();
        return List!E.of(items);
    }

    /// Collect `items`.
    List!E apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.toSet()`.
struct ToSet
{
    /// A new, empty `LinkedHashSet`.
    LinkedHashSet!E supply(E)()
    {
        return new LinkedHashSet!E();
    }

    /// Add `element`.
    void accumulate(E)(LinkedHashSet!E set, E element)
    {
        set.add(element);
    }

    /// The set.
    Set!E finish(E)(LinkedHashSet!E set)
    {
        return set;
    }

    /// Collect `items`.
    Set!E apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.toUnmodifiableSet()`.
struct ToUnmodifiableSet
{
    /// A new, empty `LinkedHashSet`.
    LinkedHashSet!E supply(E)()
    {
        return new LinkedHashSet!E();
    }

    /// Add `element`.
    void accumulate(E)(LinkedHashSet!E set, E element)
    {
        set.add(element);
    }

    /// The elements as an unmodifiable set, without duplicates. Throws `NullPointerException` for a null element,
    /// as Java's `Set.copyOf` does after accumulating them all.
    Set!E finish(E)(LinkedHashSet!E set)
    {
        foreach (e; set)
            if (Objects.isNull(e))
                throwNullPointerException();
        return Set!E.copyOf(set);
    }

    /// Collect `items`.
    Set!E apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.joining(...)`.
struct Joining
{
    /// Between elements.
    string delimiter;
    /// Before the first element.
    string prefix;
    /// After the last element.
    string suffix;

    /// The text so far, and whether an element was added.
    static struct State
    {
        /// The joined text, without the suffix.
        string text;
        /// Whether `text` holds an element.
        bool any;
    }

    /// The prefix alone.
    State supply(E)()
    {
        return State(prefix);
    }

    /// Append `element`, after the delimiter unless it is the first.
    void accumulate(E)(ref State state, E element)
    {
        if (state.any)
            state.text ~= delimiter;
        state.text ~= valueOf(element);
        state.any = true;
    }

    /// The text with the suffix.
    string finish(ref State state)
    {
        return state.text ~ suffix;
    }

    /// Collect `items`.
    string apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.counting()`.
struct Counting
{
    /// Zero.
    long supply(E)()
    {
        return 0;
    }

    /// Count `element`.
    void accumulate(E)(ref long count, E element)
    {
        count++;
    }

    /// The count.
    long finish(ref long count)
    {
        return count;
    }

    /// Collect `items`.
    long apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.minBy(comparator)`.
struct MinBy(C)
{
    /// Orders the elements.
    C comparator;

    /// An empty container.
    MinState!E supply(E)()
    {
        return MinState!E.init;
    }

    /// Keep the least of `element` and the one held so far.
    void accumulate(E)(ref MinState!E state, E element)
    {
        if (state.present && comparator.compare(state.value, element) <= 0)
            return;
        state.value = element;
        state.present = true;
    }

    /// The least element, or empty.
    Optional!E finish(E)(ref MinState!E state)
    {
        return state.present ? Optional!E.ofNullable(state.value) : Optional!E.empty();
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.maxBy(comparator)`.
struct MaxBy(C)
{
    /// Orders the elements.
    C comparator;

    /// An empty container.
    MinState!E supply(E)()
    {
        return MinState!E.init;
    }

    /// Keep the greatest of `element` and the one held so far.
    void accumulate(E)(ref MinState!E state, E element)
    {
        if (state.present && comparator.compare(state.value, element) >= 0)
            return;
        state.value = element;
        state.present = true;
    }

    /// The greatest element, or empty.
    Optional!E finish(E)(ref MinState!E state)
    {
        return state.present ? Optional!E.ofNullable(state.value) : Optional!E.empty();
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.reducing(op)`.
struct ReducingOptional(Op)
{
    /// Folds two elements.
    Op op;

    /// An empty container.
    OptionalBox!E supply(E)()
    {
        return OptionalBox!E.init;
    }

    /// Fold `element` into the value held so far.
    void accumulate(E)(ref OptionalBox!E state, E element)
    {
        if (state.present)
            state.value = callBinary(op, state.value, element);
        else
        {
            state.value = element;
            state.present = true;
        }
    }

    /// The folded value, or empty.
    Optional!E finish(E)(ref OptionalBox!E state)
    {
        return state.present ? Optional!E.ofNullable(state.value) : Optional!E.empty();
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.reducing(identity, op)`.
struct ReducingValue(Id, Op)
{
    /// The value an empty stream folds to.
    Id identity;
    /// Folds the value so far and an element.
    Op op;

    /// `identity`.
    Id supply(E)()
    {
        return identity;
    }

    /// Fold `element` into `state`.
    void accumulate(E)(ref Id state, E element)
    {
        state = callBinary(op, state, element);
    }

    /// The folded value.
    Id finish(ref Id state)
    {
        return state;
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.reducing(identity, mapper, op)`.
struct ReducingMapped(Id, F, Op)
{
    /// The value an empty stream folds to.
    Id identity;
    /// Maps an element before folding it.
    F mapper;
    /// Folds the value so far and a mapped element.
    Op op;

    /// `identity`.
    Id supply(E)()
    {
        return identity;
    }

    /// Fold `mapper`'s result for `element` into `state`.
    void accumulate(E)(ref Id state, E element)
    {
        Id mapped = cast(Id) callFunction(mapper, element);
        state = callBinary(op, state, mapped);
    }

    /// The folded value.
    Id finish(ref Id state)
    {
        return state;
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.summingInt(mapper)`.
struct SummingInt(M)
{
    /// Maps an element to its `int`.
    M mapper;

    /// Zero.
    int supply(E)()
    {
        return 0;
    }

    /// Add `mapper`'s result for `element`, wrapping on overflow as Java's `int` does.
    void accumulate(E)(ref int sum, E element)
    {
        sum += callAsInt(mapper, element);
    }

    /// The sum.
    int finish(ref int sum)
    {
        return sum;
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.summingLong(mapper)`.
struct SummingLong(M)
{
    /// Maps an element to its `long`.
    M mapper;

    /// Zero.
    long supply(E)()
    {
        return 0;
    }

    /// Add `mapper`'s result for `element`, wrapping on overflow as Java's `long` does.
    void accumulate(E)(ref long sum, E element)
    {
        sum += callAsLong(mapper, element);
    }

    /// The sum.
    long finish(ref long sum)
    {
        return sum;
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.averagingInt(mapper)`.
struct AveragingInt(M)
{
    /// Maps an element to its `int`.
    M mapper;

    /// No elements, no sum.
    AverageState supply(E)()
    {
        return AverageState.init;
    }

    /// Add `mapper`'s result for `element`.
    void accumulate(E)(ref AverageState state, E element)
    {
        state.sum += callAsInt(mapper, element);
        state.count++;
    }

    /// The mean, or `0.0` when there were no elements.
    double finish(ref AverageState state)
    {
        return state.count == 0 ? 0.0 : cast(double) state.sum / state.count;
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.averagingLong(mapper)`.
struct AveragingLong(M)
{
    /// Maps an element to its `long`.
    M mapper;

    /// No elements, no sum.
    AverageState supply(E)()
    {
        return AverageState.init;
    }

    /// Add `mapper`'s result for `element`, wrapping on overflow as Java's `long` does.
    void accumulate(E)(ref AverageState state, E element)
    {
        state.sum += callAsLong(mapper, element);
        state.count++;
    }

    /// The mean, or `0.0` when there were no elements.
    double finish(ref AverageState state)
    {
        return state.count == 0 ? 0.0 : cast(double) state.sum / state.count;
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.toMap(keyMapper, valueMapper)`.
struct ToMap(KF, VF)
{
    /// Computes each key.
    KF keyMapper;
    /// Computes each value.
    VF valueMapper;

    /// A new, empty `HashMap`.
    auto supply(E)()
    {
        alias K = typeof(keyMapper(E.init));
        alias V = typeof(valueMapper(E.init));
        return new HashMap!(K, V)();
    }

    /// Map `element` to its key and value. A null value throws `NullPointerException`, a key already present
    /// `IllegalStateException`.
    void accumulate(K, V, E)(HashMap!(K, V) map, E element)
    {
        auto key = keyMapper(element);
        auto value = valueMapper(element);
        if (Objects.isNull(value))
            throwNullPointerException();
        if (map.containsKey(key))
            throw duplicateKey(valueOf(key), valueOf(map.get(key)), valueOf(value));
        map.put(key, value);
    }

    /// The map.
    Map!(K, V) finish(K, V)(HashMap!(K, V) map)
    {
        return map;
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.toMap(keyMapper, valueMapper, mergeFunction)`.
struct ToMapMerge(KF, VF, MF)
{
    /// Computes each key.
    KF keyMapper;
    /// Computes each value.
    VF valueMapper;
    /// Merges a duplicate key's existing and new values; a null result removes the key.
    MF mergeFunction;

    /// A new, empty `HashMap`.
    auto supply(E)()
    {
        alias K = typeof(keyMapper(E.init));
        alias V = typeof(valueMapper(E.init));
        return new HashMap!(K, V)();
    }

    /// Map `element` to its key and value, merging a value already mapped to that key. A null value or a null
    /// `mergeFunction` throws `NullPointerException`, as Java's `Map.merge` does before it looks at the key.
    void accumulate(K, V, E)(HashMap!(K, V) map, E element)
    {
        auto key = keyMapper(element);
        auto value = valueMapper(element);
        if (Objects.isNull(value))
            throwNullPointerException();
        static if (__traits(compiles, mergeFunction is null))
            if (mergeFunction is null)
                throwNullPointerException();
        if (map.containsKey(key))
        {
            V merged = mergeFunction(map.get(key), value);
            if (Objects.isNull(merged))
                map.remove(key);
            else
                map.put(key, merged);
        }
        else
            map.put(key, value);
    }

    /// The map.
    Map!(K, V) finish(K, V)(HashMap!(K, V) map)
    {
        return map;
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.toMap(keyMapper, valueMapper, mergeFunction, mapFactory)`.
struct ToMapFactory(KF, VF, MF, S)
{
    /// Computes each key.
    KF keyMapper;
    /// Computes each value.
    VF valueMapper;
    /// Merges a duplicate key's existing and new values; a null result removes the key.
    MF mergeFunction;
    /// Supplies the map to collect into.
    S mapFactory;

    /// The map `mapFactory` supplies, before the first element is read.
    auto supply(E)()
    {
        return callSupplier(mapFactory);
    }

    /// Map `element` to its key and value, merging a value already mapped to that key. A null value or a null
    /// `mergeFunction` throws `NullPointerException`, as Java's `Map.merge` does before it looks at the key.
    void accumulate(M, E)(M map, E element)
    {
        auto key = callFunction(keyMapper, element);
        auto value = callFunction(valueMapper, element);
        if (Objects.isNull(value))
            throwNullPointerException();
        static if (__traits(compiles, mergeFunction is null))
            if (mergeFunction is null)
                throwNullPointerException();
        if (map.containsKey(key))
        {
            auto merged = callBinary(mergeFunction, map.get(key), value);
            if (Objects.isNull(merged))
                map.remove(key);
            else
                map.put(key, merged);
        }
        else
            map.put(key, value);
    }

    /// The supplied map.
    M finish(M)(M map)
    {
        return map;
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.toUnmodifiableMap(keyMapper, valueMapper)`.
struct ToUnmodifiableMap(KF, VF)
{
    /// Computes each key.
    KF keyMapper;
    /// Computes each value.
    VF valueMapper;

    /// A new, empty `HashMap`.
    auto supply(E)()
    {
        alias K = typeof(keyMapper(E.init));
        alias V = typeof(valueMapper(E.init));
        return new HashMap!(K, V)();
    }

    /// Map `element` to its key and value. A null value throws `NullPointerException` and a key already present
    /// `IllegalStateException`, as Java's throwing merge does.
    void accumulate(K, V, E)(HashMap!(K, V) map, E element)
    {
        auto key = keyMapper(element);
        auto value = valueMapper(element);
        if (Objects.isNull(value))
            throwNullPointerException();
        if (map.containsKey(key))
            throw duplicateKey(valueOf(key), valueOf(map.get(key)), valueOf(value));
        map.put(key, value);
    }

    /// The map as an unmodifiable snapshot. Throws `NullPointerException` for a null key, as Java's `Map.copyOf`
    /// does after accumulating them all.
    Map!(K, V) finish(K, V)(HashMap!(K, V) map)
    {
        foreach (key, value; map)
            if (Objects.isNull(key) || Objects.isNull(value))
                throwNullPointerException();
        return Map!(K, V).copyOf(map);
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.toUnmodifiableMap(keyMapper, valueMapper, mergeFunction)`.
struct ToUnmodifiableMapMerge(KF, VF, MF)
{
    /// Computes each key.
    KF keyMapper;
    /// Computes each value.
    VF valueMapper;
    /// Merges a duplicate key's existing and new values; a null result removes the key.
    MF mergeFunction;

    /// A new, empty `HashMap`.
    auto supply(E)()
    {
        alias K = typeof(keyMapper(E.init));
        alias V = typeof(valueMapper(E.init));
        return new HashMap!(K, V)();
    }

    /// Map `element` to its key and value, merging a value already mapped to that key. A null value throws
    /// `NullPointerException`, as Java's `Map.merge` does.
    void accumulate(K, V, E)(HashMap!(K, V) map, E element)
    {
        auto key = keyMapper(element);
        auto value = valueMapper(element);
        if (Objects.isNull(value))
            throwNullPointerException();
        if (map.containsKey(key))
        {
            V merged = mergeFunction(map.get(key), value);
            if (Objects.isNull(merged))
                map.remove(key);
            else
                map.put(key, merged);
        }
        else
            map.put(key, value);
    }

    /// The map as an unmodifiable snapshot. Throws `NullPointerException` for a null key, as Java's `Map.copyOf`
    /// does after accumulating them all.
    Map!(K, V) finish(K, V)(HashMap!(K, V) map)
    {
        foreach (key, value; map)
            if (Objects.isNull(key) || Objects.isNull(value))
                throwNullPointerException();
        return Map!(K, V).copyOf(map);
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

private IllegalStateException duplicateKey(string key, string existing, string added)
{
    return new IllegalStateException(
            "Duplicate key " ~ key ~ " (attempted merging values " ~ existing ~ " and " ~ added ~ ")");
}

/// `Collectors.groupingBy(classifier)`.
struct GroupingBy(F)
{
    /// Computes each element's group.
    F classifier;

    /// A new, empty `LinkedHashMap`.
    auto supply(E)()
    {
        alias K = typeof(classifier(E.init));
        return new LinkedHashMap!(K, List!E)();
    }

    /// Add `element` to its group. A null group key throws `NullPointerException`.
    void accumulate(K, E)(LinkedHashMap!(K, List!E) groups, E element)
    {
        auto key = classifier(element);
        if (Objects.isNull(key))
            throwNullPointerException("element cannot be mapped to a null key");
        auto group = groups.get(key);
        if (group is null)
        {
            group = new ArrayList!E();
            groups.put(key, group);
        }
        group.add(element);
    }

    /// The groups.
    Map!(K, List!E) finish(K, E)(LinkedHashMap!(K, List!E) groups)
    {
        return groups;
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.groupingBy(classifier, downstream)`.
struct GroupingByDownstream(F, D)
{
    /// Computes each element's group.
    F classifier;
    /// Collects each group's elements.
    D downstream;

    /// One downstream container per group, in a new `LinkedHashMap`.
    auto supply(E)()
    {
        alias K = typeof(callFunction(classifier, E.init));
        return GroupingStage!(K, D, E)(new LinkedHashMap!(K, GroupHolder!(D, E))());
    }

    /// Add `element` to its group's downstream container. A null group key throws `NullPointerException`.
    void accumulate(K, D2, E)(ref GroupingStage!(K, D2, E) state, E element)
    {
        auto key = callFunction(classifier, element);
        if (Objects.isNull(key))
            throwNullPointerException("element cannot be mapped to a null key");
        auto group = state.groups.get(key);
        if (group is null)
        {
            group = new GroupHolder!(D, E)(downstream.supply!E());
            state.groups.put(key, group);
        }
        downstream.accumulate(group.value, element);
    }

    /// Each group's downstream result, in first-seen group order.
    auto finish(K, D2, E)(ref GroupingStage!(K, D2, E) state)
    {
        alias Inner = typeof(D2.init.supply!E());
        alias R = typeof(downstreamResult!(D2, Inner)());
        auto result = new LinkedHashMap!(K, R)();
        foreach (key, group; state.groups)
            result.put(key, downstream.finish(group.value));
        return result;
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.groupingBy(classifier, mapFactory, downstream)`.
struct GroupingByFactory(F, S, D)
{
    /// Computes each element's group.
    F classifier;
    /// Supplies the map to collect into.
    S mapFactory;
    /// Collects each group's elements.
    D downstream;

    /// The map `mapFactory` supplies and one downstream container per group, in a new `LinkedHashMap`.
    auto supply(E)()
    {
        alias K = typeof(callFunction(classifier, E.init));
        alias M = typeof(callSupplier(mapFactory));
        return GroupingFactoryStage!(K, M, D, E)(callSupplier(mapFactory), new LinkedHashMap!(K,
                GroupHolder!(D, E))());
    }

    /// Add `element` to its group's downstream container. A null group key throws `NullPointerException`.
    void accumulate(K, M, D2, E)(ref GroupingFactoryStage!(K, M, D2, E) state, E element)
    {
        auto key = callFunction(classifier, element);
        if (Objects.isNull(key))
            throwNullPointerException("element cannot be mapped to a null key");
        auto group = state.groups.get(key);
        if (group is null)
        {
            group = new GroupHolder!(D, E)(downstream.supply!E());
            state.groups.put(key, group);
        }
        downstream.accumulate(group.value, element);
    }

    /// Each group's downstream result, written into the supplied map in first-seen group order.
    auto finish(K, M, D2, E)(ref GroupingFactoryStage!(K, M, D2, E) state)
    {
        foreach (key, group; state.groups)
            state.result.put(key, downstream.finish(group.value));
        return state.result;
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.partitioningBy(predicate)` and `Collectors.partitioningBy(predicate, downstream)`.
struct PartitioningBy(P, D)
{
    /// Splits each element into the `true` or `false` partition.
    P predicate;
    /// Collects each partition's elements.
    D downstream;

    /// Both partitions' downstream containers, made before the first element.
    auto supply(E)()
    {
        alias A = typeof(D.init.supply!E());
        return PartitionStage!A(downstream.supply!E(), downstream.supply!E());
    }

    /// Add `element` to the partition its predicate selects. A null predicate throws `NullPointerException` when
    /// the element reaches it.
    void accumulate(A, E)(ref PartitionStage!A state, E element)
    {
        if (callPredicate(predicate, element))
            downstream.accumulate(state.forTrue, element);
        else
            downstream.accumulate(state.forFalse, element);
    }

    /// Both partitions' downstream results, the `false` partition first, as Java's `Partition` iterates.
    auto finish(A)(ref PartitionStage!A state)
    {
        alias R = typeof(downstreamResult!(D, A)());
        auto result = new LinkedHashMap!(bool, R)();
        result.put(false, downstream.finish(state.forFalse));
        result.put(true, downstream.finish(state.forTrue));
        return result;
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.teeing(downstream1, downstream2, merger)`.
struct Teeing(D1, D2, M)
{
    /// Collects every element the first way.
    D1 downstream1;
    /// Collects every element the second way.
    D2 downstream2;
    /// Combines the two results.
    M merger;

    /// Both downstream containers, made before the first element.
    auto supply(E)()
    {
        alias A1 = typeof(D1.init.supply!E());
        alias A2 = typeof(D2.init.supply!E());
        return TeePair!(A1, A2)(downstream1.supply!E(), downstream2.supply!E());
    }

    /// Add `element` to both downstream containers.
    void accumulate(A1, A2, E)(ref TeePair!(A1, A2) state, E element)
    {
        downstream1.accumulate(state.left, element);
        downstream2.accumulate(state.right, element);
    }

    /// Both downstream results, then `merger`'s. A null merger throws `NullPointerException` when it is applied.
    auto finish(A1, A2)(ref TeePair!(A1, A2) state)
    {
        auto left = downstream1.finish(state.left);
        auto right = downstream2.finish(state.right);
        return callBi(merger, left, right);
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.mapping(mapper, downstream)`.
struct Mapping(F, D)
{
    /// Maps an element before the downstream collector receives it.
    F mapper;
    /// Collects the mapped elements.
    D downstream;

    /// The downstream container for `mapper`'s result type.
    auto supply(E)()
    {
        alias U = typeof(callFunction(mapper, E.init));
        return DownstreamStage!(D, U)(downstream.supply!U());
    }

    /// Accumulate `mapper`'s result for `element`.
    void accumulate(D2, U, E)(ref DownstreamStage!(D2, U) state, E element)
    {
        downstream.accumulate(state.inner, callFunction(mapper, element));
    }

    /// The downstream result.
    auto finish(D2, U)(ref DownstreamStage!(D2, U) state)
    {
        return downstream.finish(state.inner);
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.filtering(predicate, downstream)`.
struct Filtering(P, D)
{
    /// Whether an element reaches the downstream collector.
    P predicate;
    /// Collects the matching elements.
    D downstream;

    /// The downstream container.
    auto supply(E)()
    {
        return DownstreamStage!(D, E)(downstream.supply!E());
    }

    /// Accumulate `element` when `predicate` matches it.
    void accumulate(D2, E)(ref DownstreamStage!(D2, E) state, E element)
    {
        if (callPredicate(predicate, element))
            downstream.accumulate(state.inner, element);
    }

    /// The downstream result.
    auto finish(D2, E)(ref DownstreamStage!(D2, E) state)
    {
        return downstream.finish(state.inner);
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// `Collectors.collectingAndThen(downstream, finisher)`.
struct CollectingAndThen(D, F)
{
    /// Collects the elements.
    D downstream;
    /// Transforms the downstream result.
    F finisher;

    /// The downstream container.
    auto supply(E)()
    {
        return DownstreamStage!(D, E)(downstream.supply!E());
    }

    /// Accumulate `element` into the downstream container.
    void accumulate(D2, E)(ref DownstreamStage!(D2, E) state, E element)
    {
        downstream.accumulate(state.inner, element);
    }

    /// Apply `finisher` to the downstream result.
    auto finish(D2, E)(ref DownstreamStage!(D2, E) state)
    {
        return callFunction(finisher, downstream.finish(state.inner));
    }

    /// Collect `items`.
    auto apply(E)(E[] items)
    {
        return collectArray(this, items);
    }
}

/// Collections of `T` as streams, for code that holds a D array: `stream(items).filter(...)`.
Stream!T stream(T)(T[] items)
{
    return Stream!T.ofArray(items);
}

/// The elements of `collection` as a stream.
Stream!T stream(T)(Collection!T collection)
{
    return collection.stream();
}
