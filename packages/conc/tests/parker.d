module flint.conc.parker_test;

import core.atomic : atomicLoad, atomicOp, atomicStore;
import core.thread : Thread;
import core.time : dur;
import flint.conc : Deadline;
import flint.conc.parker : Attach, Parked, Parker, replaceParkHook, WakeTarget;

@safe:

@("Parker: an unpark from another thread ends an untimed native park")
@system unittest
{
    auto parker = new Parker;
    shared bool released;
    auto other = new Thread({
        Thread.sleep(dur!"msecs"(2));
        atomicStore(released, true);
        parker.unpark();
    });
    other.start();
    while (!atomicLoad(released))
        parker.park();
    other.join();
}

@("Parker: two threads hand a token back and forth 20,000 times without a lost wake")
@system unittest
{
    enum rounds = 20_000;
    auto left = new Parker, right = new Parker;
    shared int turn; // even: left runs, odd: right runs
    auto other = new Thread({
        foreach (i; 0 .. rounds)
        {
            while (atomicLoad(turn) != 2 * i + 1)
                right.park();
            atomicOp!"+="(turn, 1);
            left.unpark();
        }
    });
    other.start();
    foreach (i; 0 .. rounds)
    {
        while (atomicLoad(turn) != 2 * i)
            left.park();
        atomicOp!"+="(turn, 1);
        right.unpark();
    }
    while (atomicLoad(turn) != 2 * rounds)
        left.park();
    other.join();
}

private uint hookCalls;
private uint signals;

private void countSignal(WakeTarget target) nothrow @nogc
{
    assert(target.words[0] == 7);
    ++signals;
}

private Parked fakeTask(Parker parker, long) nothrow @nogc
{
    ++hookCalls;
    if (parker.attach(WakeTarget(null, [7, 0, 0], &countSignal)) != Attach.attached)
        return Parked.resumed;
    assert(parker.attach(WakeTarget(null, [8, 0, 0], &countSignal)) == Attach.occupied,
            "a second task must not replace the first task's wake");
    // A task would suspend here; the test unparks from the "other side" instead.
    parker.unpark();
    parker.detach();
    return Parked.resumed;
}

@("Parker: an installed hook parks cooperatively, and unpark signals the attached wake")
unittest
{
    hookCalls = signals = 0;
    const previous = replaceParkHook(&fakeTask);
    scope (exit)
        replaceParkHook(previous);
    auto parker = new Parker;
    parker.park();
    assert(hookCalls == 1 && signals == 1, "unpark signals the attached task");
    assert(!parker.available(), "the hook's wake consumed the permit");

    parker.unpark();
    parker.park();
    assert(hookCalls == 1, "an available permit returns before the hook runs");

    auto other = new Parker;
    other.unpark();
    assert(other.attach(WakeTarget(null, [7, 0, 0], &countSignal)) == Attach.permitAvailable,
            "attach refuses when the permit is there");
    assert(other.tryConsume());
}

private Parked notATask(Parker, long) nothrow @nogc
{
    ++hookCalls;
    return Parked.notATask;
}

@("Parker: a hook that reports no active task falls back to the native sleep")
unittest
{
    hookCalls = 0;
    const previous = replaceParkHook(&notATask);
    scope (exit)
        replaceParkHook(previous);
    auto parker = new Parker;
    parker.parkNanos(1_000_000);
    assert(hookCalls == 1);
}

private Parker installedTaskParker;

private Parker fakeTaskParker() @safe nothrow
{
    return installedTaskParker;
}

@("logicalParker and sectionOwner: the task's parker, else the thread's; a section owner is stable per thread")
@system unittest
{
    import flint.conc.parker : logicalParker, rememberThreadParker, replaceTaskParker, sectionOwner, taskParker;

    // A plain thread: no task, no remembered parker. Its section owner is made once and stays (a section may
    // re-enter), and it is not the parker the thread's Java Thread is remembered with.
    Parker first, second, remembered, afterRemember;
    bool logicalNull;
    auto plain = new Thread({
        logicalNull = taskParker() is null && logicalParker() is null;
        first = sectionOwner();
        second = sectionOwner();
        remembered = new Parker;
        rememberThreadParker(remembered);
        afterRemember = sectionOwner();
        assert(logicalParker() is remembered);
    });
    plain.start();
    plain.join();
    assert(logicalNull && first !is null && first is second && afterRemember is first && first !is remembered);
    Parker other;
    auto another = new Thread({ other = sectionOwner(); });
    another.start();
    another.join();
    assert(other !is null && other !is first, "each thread has its own section owner");

    // With a resolver (what a reactor worker installs), the task's parker wins over the thread's.
    auto thread = new Parker;
    auto task = new Parker;
    rememberThreadParker(thread);
    installedTaskParker = task;
    const previous = replaceTaskParker(&fakeTaskParker);
    assert(taskParker() is task && logicalParker() is task && sectionOwner() is task);
    installedTaskParker = null; // the resolver answers "no task": the thread's own parkers
    assert(logicalParker() is thread && sectionOwner() !is thread);
    replaceTaskParker(previous);
    assert(logicalParker() is thread);
    rememberThreadParker(null);
}
