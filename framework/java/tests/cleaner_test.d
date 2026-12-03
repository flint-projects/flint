// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
`java.lang.ref.Cleaner` over the `gc.weak` engine and a daemon `Thread`. The argument checks follow Java's
`Objects.requireNonNull` messages; the collector-driven cleaning, which no golden can fix in time, is checked here.
+/
module cleaner_test;

import core.atomic : atomicLoad, atomicOp, atomicStore;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.ref_ : Cleaner;
import flint.java.lang.runnable : Runnable;
import flint.java.lang.thread : Thread;

@safe:

private final class Count : Runnable
{
    shared int runs;
    shared int onDaemon;
    shared int onCaller;
    Thread caller;
    Thread seen;

    void run()
    {
        auto self = Thread.currentThread();
        if (self is caller)
            atomicOp!"+="(onCaller, 1);
        else if (self.isDaemon())
            atomicOp!"+="(onDaemon, 1);
        seen = self;
        atomicOp!"+="(runs, 1);
    }
}

@("register rejects a null object and a null action with Java's messages")
unittest
{
    auto cleaner = Cleaner.create();
    auto action = new Count;
    string message;
    try
        cleaner.register(null, action);
    catch (NullPointerException e)
        message = e.msg;
    assert(message == "obj");
    message = null;
    try
        cleaner.register(new Object, null);
    catch (NullPointerException e)
        message = e.msg;
    assert(message == "action");
}

@("clean runs the action once, on the calling thread, and the collector never runs it again")
unittest
{
    import core.memory : GC;

    auto cleaner = Cleaner.create();
    auto action = new Count;
    action.caller = Thread.currentThread();
    auto held = new Object;
    auto cleanable = cleaner.register(held, action);
    cleanable.clean();
    cleanable.clean();
    assert(atomicLoad(action.runs) == 1 && atomicLoad(action.onCaller) == 1);
    held = null;
    GC.collect();
    Thread.sleep(30);
    assert(atomicLoad(action.runs) == 1);
}

// Register `count` objects nothing else holds, in a frame that is gone before the collection.
private void registerDropped(Cleaner cleaner, Count action, int count)
{
    foreach (_; 0 .. count)
        cleaner.register(new Object, action);
}

@("the cleaner thread, a daemon thread, runs the actions of objects the collector found unreachable")
unittest
{
    import core.memory : GC;

    auto cleaner = Cleaner.create();
    auto action = new Count;
    action.caller = Thread.currentThread();
    auto kept = new Object;
    auto keptAction = new Count;
    cleaner.register(kept, keptAction);
    registerDropped(cleaner, action, 64);
    foreach (_; 0 .. 500)
    {
        GC.collect();
        if (atomicLoad(action.runs) >= 32)
            break;
        Thread.sleep(10);
    }
    // The scan is conservative, so a stray stack word may keep a few objects; most must be cleaned.
    assert(atomicLoad(action.runs) >= 32);
    assert(atomicLoad(action.onCaller) == 0 && atomicLoad(action.onDaemon) == atomicLoad(action.runs));
    assert(atomicLoad(keptAction.runs) == 0);
    assert(kept !is null);
}

// A cleaner nothing else holds, whose thread is returned once it ran one action.
private Thread cleanerThreadOfDropped()
{
    auto cleaner = Cleaner.create();
    auto action = new Count;
    registerDropped(cleaner, action, 1);
    import core.memory : GC;

    foreach (_; 0 .. 500)
    {
        GC.collect();
        if (atomicLoad(action.runs) == 1)
            return action.seen;
        Thread.sleep(10);
    }
    return null;
}

@("the cleaner thread ends once the cleaner itself is unreachable and its list is empty")
unittest
{
    import core.memory : GC;

    auto thread = cleanerThreadOfDropped();
    assert(thread !is null && thread.isDaemon());
    foreach (_; 0 .. 500)
    {
        GC.collect();
        thread.join(10);
        if (!thread.isAlive())
            break;
    }
    assert(!thread.isAlive());
}
