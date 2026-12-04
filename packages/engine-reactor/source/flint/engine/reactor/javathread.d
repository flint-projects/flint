/++
The engine side of `java.lang.Thread.currentThread()` for the compiled JDK (ADR-038; the coordinator's decision in
stub-engines.md): the calling logical thread's `Thread` object, one per reactor task fiber and, off any task, one
per OS thread.

The compiled tree owns the `Thread` class, which an engine can't name, so the engine keeps the object as D's
`Object` (the tree's root class `Object_` derives from it) in a `FiberLocal!Object`, and the tree's binding casts it
back (the binding's result rule, compile round 5). The object is made lazily, on a logical thread's first call, by
a factory the compiled tree registers once at startup with `registerJavaThreadFactory`.

Identity is stable per logical thread: a task fiber gets its own object and keeps it until its task ends (a reused
fiber slot starts its next task without one, as `FiberLocal` does), and a platform thread keeps one for its life.

HotSpot attaches a thread's object before running its constructor, so the JDK's `Thread` constructor can ask
`currentThread()` and see itself (`attached = parent == this`). The factory may do the same: a constructor that calls
`adoptCurrentJavaThread(this)` first is the calling thread's object from then on, and a `currentJavaThread()` inside
the rest of the constructor returns it. A factory that asks before adopting is a bug in the tree (the JVM never runs
a thread with no object); it is reported as an `Error`, not by recursing.

Everything but the factory call is `nothrow @nogc`; the factory allocates the object and may throw what its
constructor throws. Process state is two `shared` declarations: the factory's `ProcessSlot` and the local's key.
+/
module flint.engine.reactor.javathread;

import flint.arena : Status;
import flint.conc.slot : ProcessSlot;
import flint.engine.reactor.local : FiberLocal;

@safe:

/// Makes the calling logical thread's `java.lang.Thread` (the compiled tree's adopted-thread constructor).
alias JavaThreadFactory = Object function() @safe;

/// Register the compiled tree's factory, once, at startup. True when `make` is (now) the registered factory; false
/// for null or when another factory is registered already.
bool registerJavaThreadFactory(JavaThreadFactory make) nothrow
{
    if (make is null)
        return false;
    auto existing = factory.get();
    if (existing is null)
        existing = factory.setIfAbsent(new Registration(make));
    return existing.make is make;
}

/++
Java's `Thread.currentThread()`: the calling logical thread's object, made by the registered factory on its first
call and the same object on every later call from that task fiber or platform thread. `Error` when no factory is
registered, when the factory returns null, when it asks for the current thread before adopting its object, or when
the process has no `FiberLocal` word left for the local.
+/
Object currentJavaThread()
{
    auto existing = current.get();
    if (existing !is null)
        return existing;
    auto registration = factory.get();
    if (registration is null)
        throw new Error("Thread.currentThread(): the compiled tree registered no java.lang.Thread factory");
    if (making.get())
        throw new Error("Thread.currentThread() inside the java.lang.Thread factory before adoptCurrentJavaThread");
    require(making.set(true).code);
    scope (exit)
        making.remove();
    auto made = registration.make();
    auto adopted = current.get();
    if (adopted !is null)
        return adopted; // the constructor adopted itself; `made` is that object
    if (made is null)
        throw new Error("Thread.currentThread(): the java.lang.Thread factory returned null");
    require(current.set(made).code);
    return made;
}

/// The calling logical thread's object when it has one already, else null. Never makes one.
Object knownJavaThread() nothrow @nogc
{
    return current.get();
}

/++
Make `self` the calling logical thread's object, as HotSpot attaches a thread's object before its constructor runs.
For the factory's constructor to call first. True when `self` is (now) the calling thread's object; false for null,
or when the thread has another object already (its identity never changes).
+/
bool adoptCurrentJavaThread(Object self) nothrow @nogc
{
    if (self is null)
        return false;
    auto existing = current.get();
    if (existing !is null)
        return existing is self;
    return current.set(self).code == Status.ok;
}

/// Forget the calling platform thread's object at its exit, so the object can be collected. A task fiber's object
/// goes when its task ends; a later call on this thread makes a new one.
void forgetCurrentJavaThread() nothrow @nogc
{
    current.remove();
}

private final class Registration
{
    JavaThreadFactory make;

    this(JavaThreadFactory make) pure nothrow @nogc
    {
        this.make = make;
    }
}

private shared ProcessSlot!Registration factory;
private shared FiberLocal!Object current;
private shared FiberLocal!bool making;

private void require(Status code)
{
    if (code != Status.ok)
        throw new Error("Thread.currentThread(): no FiberLocal word left for the thread's object "
                ~ "(raise ReactorOptions.fiberLocalWords)");
}
