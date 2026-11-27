/++
One process-wide instance of a class, for Java's shared constants: `statelessInstance` for a class that has no
fields, such as `Collections.emptyList()`'s `EMPTY_LIST`, and `sharedInstance` for a class whose fields Java's
`static final` constant shares as well, such as Spring AI's `EmbeddingResultMetadata.EMPTY`, and `constantInstance`
for a class whose fields are all `immutable`, built at compile time, such as `InetAddress.getLoopbackAddress()`'s
object. Java hands out one
object, and identity comparisons with it rely on that; building a new one per call also costs an allocation.

For `statelessInstance`, a class qualifies only when no class in its hierarchy declares a field (`isStateless`, checked at compile time), so
threads that share the instance share no state of the class's own. The instance is built at compile time into the
data segment (not read-only memory), so druntime's monitor word stays writable for `synchronized`. Private to
`flint:engine-aot`'s callers through `flint.engine.aot.objects`.
+/
module flint.engine.aot.sys.constant;

@safe:

/// Whether no class in `T`'s hierarchy, `Object` excepted, declares a field.
template isStateless(T) if (is(T == class))
{
    static if (is(T == Object))
        enum bool isStateless = true;
    else static if (is(T Bases == super))
        enum bool isStateless = T.tupleof.length == 0 && isStateless!(Bases[0]);
}

/// The one instance of the stateless class `T`, the same object on every call and every thread.
// SAFETY: the instance is built at compile time and never reassigned; T has no fields (isStateless), so sharing it
// across threads shares only druntime's monitor, which druntime synchronizes itself.
@trusted T statelessInstance(T)() nothrow @nogc if (is(T == class) && isStateless!T)
{
    __gshared T instance = new T();
    return instance;
}

/// The one process-wide instance of class `T`, built by `new T()` on first use; the same object on every call and
/// every thread, GC-owned and never freed (Java's `static final T X = new T()`). Its fields are shared mutable state,
/// with the races Java's shared static has: callers treat it as read-only. `T`'s constructor runs once, in `@safe`
/// code, and must not itself ask for `sharedInstance!T`: that call throws instead of waiting for itself.
///
/// A thin typed wrapper: the state flag, back-off and publication are `sharedObject`'s, compiled once, so each `T`
/// costs this function, its constructor literal and `assumeClass!T`.
T sharedInstance(T)() if (is(T == class) && !__traits(isAbstractClass, T) && is(typeof(new T())))
{
    import flint.engine.aot.sys.erasure : assumeClass;

    static shared SharedSlot slot;
    return assumeClass!T(sharedObject(slot, function Object() @safe => new T(), T.stringof));
}

/// One `sharedInstance!T`'s state, in that instantiation's `static shared` variable.
private struct SharedSlot
{
    /// The published instance; null until then.
    Object instance;
    /// 0: empty, 1: one thread is constructing, 2: published.
    ubyte state;
    /// The constructing thread's id, so a constructor asking for its own instance fails instead of waiting.
    ulong builder;
}

/// `sharedInstance`'s non-template core: the instance in `slot`, built by `create` on first use.
/// Not druntime's `synchronized`, whose lazily created mutex races its own initialization (ThreadSanitizer).
private Object sharedObject(ref shared SharedSlot slot, scope Object function() @safe create, string name)
{
    import core.atomic : MemoryOrder, atomicLoad, atomicStore, cas, pause;
    import core.thread : Thread;
    import core.time : Duration, dur;

    enum Duration backoff = dur!"usecs"(200); // computed at compile time (S-9)
    if (auto existing = acquireSlot(slot))
        return existing;
    const self = currentThread();
    uint waits;
    while (true)
    {
        if (auto existing = acquireSlot(slot))
            return existing;
        if (cas(&slot.state, cast(ubyte) 0, cast(ubyte) 1))
        {
            atomicStore!(MemoryOrder.raw)(slot.builder, self);
            // A throwing constructor leaves the slot empty for the next caller, as a failed Java class
            // initializer does not publish its field.
            scope (failure)
            {
                atomicStore!(MemoryOrder.raw)(slot.builder, 0UL);
                atomicStore!(MemoryOrder.rel)(slot.state, cast(ubyte) 0);
            }
            auto created = create();
            releaseSlot(slot, created);
            atomicStore!(MemoryOrder.raw)(slot.builder, 0UL);
            atomicStore!(MemoryOrder.rel)(slot.state, cast(ubyte) 2);
            return created;
        }
        if (self != 0 && atomicLoad!(MemoryOrder.raw)(slot.builder) == self)
            throw new Exception("sharedInstance!(" ~ name ~ ") is being constructed on this thread: its "
                    ~ "constructor asked for its own instance, or a fiber suspended inside it");
        // Another thread is constructing: spin briefly, then sleep, so waiters do not hold a core.
        if (++waits <= 64)
            pause();
        else
            Thread.sleep(backoff);
    }
}

/// The calling thread's identity for `sharedObject`'s re-entrance check; 0 for a thread druntime does not know.
private ulong currentThread() @nogc
{
    import core.thread : Thread;

    auto thread = Thread.getThis();
    return thread is null ? 0 : cast(ulong) thread.id;
}

// SAFETY: `slot.instance` is written once, by releaseSlot, with a fully constructed object; this acquire load pairs
// with its release store, so a reader sees the object's construction. The object is GC-owned and never freed.
private @trusted Object acquireSlot(ref shared SharedSlot slot) nothrow @nogc
{
    import core.atomic : MemoryOrder, atomicLoad;

    return cast(Object) atomicLoad!(MemoryOrder.acq)(slot.instance);
}

// SAFETY: called once per slot, by the one thread that won sharedObject's state CAS, after `value` is fully
// constructed; the release store publishes it to acquireSlot. Nothing writes the slot again.
private @trusted void releaseSlot(ref shared SharedSlot slot, Object value) nothrow @nogc
{
    import core.atomic : MemoryOrder, atomicStore;

    atomicStore!(MemoryOrder.rel)(slot.instance, cast(shared) value);
}

/// Whether every field of every class in `T`'s hierarchy, `Object` excepted, is `immutable`. `immutable` is
/// transitive, so such an object reaches no mutable data.
template isImmutableState(T) if (is(T == class))
{
    static if (is(T == Object))
        enum bool isImmutableState = true;
    else static if (is(T Bases == super))
        enum bool isImmutableState = () {
            bool all = true;
            static foreach (Field; typeof(T.tupleof))
                all = all && is(Field == immutable);
            return all;
        }() && isImmutableState!(Bases[0]);
}

/// The one object `make` returns when evaluated at compile time, the same object on every call and every thread
/// (Java's shared constants with state, such as `InetAddress.getLoopbackAddress()`). `make` is a factory, such as a
/// private static function or a lambda, so a class whose constructor is private or package still qualifies: the
/// alias is resolved where `constantInstance` is instantiated.
// SAFETY: the instance is built at compile time and never reassigned; every field in its class hierarchy is immutable
// (isImmutableState), so threads share only immutable data and druntime's monitor, which druntime synchronizes itself.
@trusted auto constantInstance(alias make)() nothrow @nogc
        if (is(typeof(make()) == class) && isImmutableState!(typeof(make())))
{
    __gshared typeof(make()) instance = make();
    return instance;
}

unittest
{
    static class Base
    {
        int size() const pure nothrow @nogc @safe
        {
            return 0;
        }
    }

    static final class Empty : Base
    {
    }

    static class Counter
    {
        int count;
    }

    static final class DerivedFromCounter : Counter
    {
    }

    // Positive: the same object every call, of the requested class.
    static assert(isStateless!Empty);
    auto first = statelessInstance!Empty();
    assert(first !is null && first is statelessInstance!Empty() && first.size() == 0);
    assert(typeid(first) is typeid(Empty));
    // Negative: a class with a field, or deriving from one, does not qualify.
    static assert(!isStateless!Counter && !isStateless!DerivedFromCounter);
    static assert(!__traits(compiles, statelessInstance!Counter()));
    static assert(!__traits(compiles, statelessInstance!DerivedFromCounter()));
}

unittest
{
    static class Metadata
    {
        int[string] values;
        string model;

        this()
        {
            model = "none";
        }
    }

    static abstract class Abstract
    {
    }

    static class NeedsArgument
    {
        this(int)
        {
        }
    }

    static struct Value
    {
        int x;
    }

    // Positive: one object of the requested class, fields as its constructor left them, on every call.

    const first = sharedInstance!Metadata();
    assert(first !is null && first is sharedInstance!Metadata() && first.model == "none");
    assert(typeid(first) is typeid(Metadata));
    // Negative: abstract classes, classes without a default constructor, and structs (a @system constructor called
    // from @safe code: tests/constant_test.d, which can declare one).
    static assert(!__traits(compiles, sharedInstance!Abstract()));
    static assert(!__traits(compiles, sharedInstance!NeedsArgument()));
    static assert(!__traits(compiles, sharedInstance!Value()));

    // A constructor that throws publishes nothing: the next call constructs again, and then the object stays.
    static class FailsOnce
    {
        static int attempts;

        this()
        {
            if (attempts++ == 0)
                throw new Exception("not yet");
        }
    }

    // Negative: a constructor asking for its own instance fails at once, every time, instead of waiting for itself.
    static class AsksForItself
    {
        this() @safe
        {
            sharedInstance!AsksForItself();
        }
    }

    foreach (attempt; 0 .. 2)
    {
        string message;
        try
            sharedInstance!AsksForItself();
        catch (Exception e)
            message = e.msg;
        assert(message.length > 0 && message[0 .. 38] == "sharedInstance!(AsksForItself) is bein");
    }

    bool threw;
    try
        sharedInstance!FailsOnce();
    catch (Exception e)
        threw = e.msg == "not yet";
    assert(threw);
    const built = sharedInstance!FailsOnce();
    assert(built !is null && built is sharedInstance!FailsOnce() && FailsOnce.attempts == 2);
}

unittest
{
    static class Address
    {
        immutable string host;
        immutable int port;

        this(string host, int port) pure nothrow @safe
        {
            this.host = host;
            this.port = port;
        }
    }

    static final class Loopback : Address
    {
        immutable ubyte[4] octets;

        this(string host, int port, ubyte[4] octets) pure nothrow @safe
        {
            super(host, port);
            this.octets = octets;
        }
    }

    static class Mutable
    {
        immutable int fixed;
        int count;
    }

    static final class FromMutable : Mutable
    {
        immutable int extra;
    }

    static class ConstOnly
    {
        const int value;
    }

    // Positive: one object per factory, built by it at compile time, shared by every call.
    static assert(isImmutableState!Loopback);
    alias local80 = () => new Loopback("localhost", 80, [127, 0, 0, 1]);
    alias local81 = () => new Loopback("localhost", 81, [127, 0, 0, 1]);
    const first = constantInstance!local80();
    assert(first is constantInstance!local80());
    assert(first.host == "localhost" && first.port == 80 && first.octets == [127, 0, 0, 1]);
    assert(typeid(first) is typeid(Loopback));
    assert(constantInstance!local81() !is first);

    // Negative: a mutable field, a mutable field in a base class, or a const (not immutable) field.
    static assert(!isImmutableState!Mutable && !isImmutableState!FromMutable && !isImmutableState!ConstOnly);
    static assert(!__traits(compiles, constantInstance!(() => new Mutable)()));
    static assert(!__traits(compiles, constantInstance!(() => new FromMutable)()));
    static assert(!__traits(compiles, constantInstance!(() => new ConstOnly)()));
}
