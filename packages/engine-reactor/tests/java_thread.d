module flint.engine.reactor.java_thread_test;

import core.atomic : atomicLoad, atomicOp;
import flint.arena : Status;
import flint.conc : Deadline;
import flint.engine.reactor : Reactor, ReactorOptions, TaskContext;
import flint.engine.reactor.javathread : adoptCurrentJavaThread, currentJavaThread, forgetCurrentJavaThread,
    knownJavaThread, registerJavaThreadFactory;

@safe:

// The compiled tree's java.lang.Thread stands in as a class with a serial number. Its constructor adopts itself
// first, as the JDK's Thread constructor sees itself through currentThread() (HotSpot attaches before it runs).
private final class FakeThread
{
    const uint serial;
    Object seenInConstructor;

    this()
    {
        serial = atomicOp!"+="(made, 1);
        assert(adoptCurrentJavaThread(this));
        seenInConstructor = currentJavaThread();
    }
}

private shared uint made;

// Per thread: makeThread builds the impatient object instead (module state of this test only).
private bool impatientMode;

private Object makeThread() @safe
{
    if (impatientMode)
        return new Impatient;
    return new FakeThread;
}

private Object otherFactory() @safe
{
    return new Object;
}

@("javathread: the factory registers once; currentJavaThread is one object per platform thread, made lazily")
unittest
{
    import core.thread.osthread : Thread;

    assert(registerJavaThreadFactory(&makeThread));
    assert(registerJavaThreadFactory(&makeThread), "the same factory again is accepted");
    assert(!registerJavaThreadFactory(&otherFactory), "another factory is refused");
    assert(!registerJavaThreadFactory(null));

    auto main = cast(FakeThread) currentJavaThread();
    assert(main !is null && main.seenInConstructor is main, "the constructor saw itself");
    assert(currentJavaThread() is main && knownJavaThread() is main);
    const before = atomicLoad(made);

    Object first, second, again;
    auto other = new Thread(() {
        first = currentJavaThread();
        second = currentJavaThread();
        forgetCurrentJavaThread();
        again = currentJavaThread();
    });
    () @trusted { other.start(); other.join(); }();
    assert(first !is null && first is second, "one object per platform thread");
    assert(first !is main, "another thread has another object");
    assert(again !is first, "after forget, the thread's next call makes a new object");
    assert(atomicLoad(made) == before + 2);
    assert(currentJavaThread() is main, "the main thread's object is unchanged");
}

// A factory that asks for the current thread before adopting its object recurses on the JVM's terms; the engine
// reports it instead.
private final class Impatient
{
    this()
    {
        currentJavaThread();
    }
}

@("javathread: a constructor asking currentThread before adopting is an Error, and the thread stays without one")
unittest
{
    import core.thread.osthread : Thread;

    assert(registerJavaThreadFactory(&makeThread));
    string message;
    Object known = new Object;
    Object afterwards;
    auto other = new Thread(() {
        impatientMode = true;
        try
            cast(void) currentJavaThread();
        catch (Error e)
            message = e.msg;
        known = knownJavaThread();
        impatientMode = false;
        afterwards = currentJavaThread(); // the guard was released: the next call makes the object
    });
    () @trusted { other.start(); other.join(); }();
    assert(message == "Thread.currentThread() inside the java.lang.Thread factory before adoptCurrentJavaThread",
            message);
    assert(known is null);
    assert(cast(FakeThread) afterwards !is null);
}

// Reactor tasks are `nothrow @nogc` and the factory allocates, so the fiber test adopts objects made beforehand: it
// checks what the identity rests on, that each task fiber has its own slot and keeps it across suspensions.
private final class Fibers
{
    Object[3] objects;
    Object[3] firstSeen;
    Object[3] laterSeen;
    Object[3] beforeAdopt;
    bool[3] refusedAnother;
    uint finished;

    this()
    {
        foreach (ref o; objects)
            o = new Object;
    }

    void play() nothrow @nogc
    {
        auto owner = Reactor.current();
        const self = cast(size_t) owner.currentTask().value.requestId;
        beforeAdopt[self] = knownJavaThread();
        assert(adoptCurrentJavaThread(objects[self]));
        firstSeen[self] = knownJavaThread();
        // Every task suspends while the others adopt their own objects on the same worker.
        assert(owner.yieldUntil(Deadline.afterMillis(1)).code == Status.ok);
        laterSeen[self] = knownJavaThread();
        refusedAnother[self] = !adoptCurrentJavaThread(objects[(self + 1) % 3]);
        if (++finished == 3)
            owner.stop();
    }
}

private final class Reused
{
    Object adopted;
    Object seenByNext;
    bool ran;

    this()
    {
        adopted = new Object;
    }

    void first() nothrow @nogc
    {
        assert(adoptCurrentJavaThread(adopted));
        ran = true;
    }

    void second() nothrow @nogc
    {
        seenByNext = knownJavaThread();
        Reactor.current().stop();
    }
}

@("javathread: two fibers on one worker have different objects, each fiber keeps its own, a new task starts with none")
unittest
{
    ReactorOptions options;
    options.cores = 1;
    options.fiberPoolSize = 4;
    auto owner = Reactor.create(options);
    assert(owner.ok);
    auto fibers = new Fibers;
    foreach (index; 0 .. 3)
        assert(owner.value.postStartup(0, &fibers.play, TaskContext(index)).code == Status.ok);
    assert(owner.value.run().code == Status.ok);
    assert(fibers.finished == 3);
    foreach (index; 0 .. 3)
    {
        assert(fibers.beforeAdopt[index] is null, "a task starts without an object");
        assert(fibers.firstSeen[index] is fibers.objects[index]);
        assert(fibers.laterSeen[index] is fibers.objects[index], "the same fiber keeps its object across a yield");
        assert(fibers.refusedAnother[index], "a fiber's identity never changes");
    }
    assert(fibers.objects[0] !is fibers.objects[1] && fibers.objects[1] !is fibers.objects[2]);

    ReactorOptions single;
    single.cores = 1;
    single.fiberPoolSize = 1;
    auto reuse = Reactor.create(single);
    assert(reuse.ok);
    auto reused = new Reused;
    assert(reuse.value.postStartup(0, &reused.first).code == Status.ok);
    assert(reuse.value.postStartup(0, &reused.second).code == Status.ok);
    assert(reuse.value.run().code == Status.ok);
    assert(reused.ran && reused.seenByNext is null, "the reused fiber slot's next task has no object");
}
