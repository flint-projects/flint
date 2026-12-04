/++
One logical thread's park permit: the engine under Java's `LockSupport.park`/`unpark`, and the wait every
Flint synchronizer built on it uses.

A `Parker` holds at most one permit. `unpark` makes it available; `park` consumes it, or suspends the caller until
`unpark`, the timeout, or for no reason at all (a spurious return), so callers always re-check their condition.

A plain thread sleeps on the permit word (`flint.conc.park`, a futex on Linux). A cooperative scheduler, the
reactor, installs a `ParkHook` on each of its worker threads; a park on a task fiber then suspends only the task,
and `unpark` from any thread resumes it through the `WakeTarget` the hook left in the parker. Every operation is
`nothrow @nogc` and allocates nothing.
+/
module flint.conc.parker;

import core.atomic : atomicExchange, atomicLoad, atomicStore, cas;
import flint.conc.park : wait = park, wakeOne;

@safe:

// The clock is imported where it is called: a module-level import of flint.conc.sys.cancellation makes every
// importer of this module (a JDK leaf that parks) compile its core.time and flint.arena templates.
private long monotonicNanoseconds() nothrow @nogc
{
    static import flint.conc.sys.cancellation;

    return flint.conc.sys.cancellation.monotonicNanoseconds();
}

/++
What a cooperative scheduler leaves in a parker while one of its tasks is parked, so `unpark` on any thread can
resume that task. The scheduler owns the meaning of `owner` and `words`; `signal` must be callable from any thread,
must not block or allocate, and must tolerate a target whose wait already ended.
+/
struct WakeTarget
{
    /// A GC object the signal needs, kept reachable while the target is stored.
    Object owner;
    /// Scheduler-defined identity of the parked task and its wait.
    ulong[3] words;
    /// End the wait the target names. Null for an empty target.
    void function(WakeTarget target) @safe nothrow @nogc signal;
}

/++
A scheduler's park for its worker thread: suspend the active task until `parker`'s permit is available, the
monotonic `deadline` passes (`long.max` for none), or the task is cancelled. The hook calls `parker.attach` with
its wake target before it suspends and `parker.detach` after it resumes. Return `Parked.notATask` when the
caller is not a task, so the thread parks natively instead, and `Parked.cancelled` when the task can no longer
suspend (it was cancelled, or the scheduler is stopping): the park then returns after a short native sleep, so a
caller that loops on `park` cannot spin its worker.
+/
alias ParkHook = Parked function(Parker parker, long deadline) @safe nothrow @nogc;

/// How a `ParkHook` ended. A plain enum, so this module imports neither `flint.arena` nor `flint.conc`'s package
/// module, which a JDK leaf that parks would otherwise compile (about 140 template instances).
enum Parked
{
    /// The task was suspended, or did not need to be, and has resumed.
    resumed,
    /// The caller is not a task: park the thread natively.
    notATask,
    /// The task can no longer suspend (cancelled, or the scheduler is stopping).
    cancelled,
}

private ParkHook currentHook;

/// What `Parker.attach` did.
enum Attach
{
    /// The wake is stored: suspend, then `detach`.
    attached,
    /// The permit is already available: return without suspending.
    permitAvailable,
    /// Another task waits on this parker: wait briefly without a wake.
    occupied,
}

/// Install the calling thread's cooperative park and return the previous one. The reactor installs it on each worker.
ParkHook replaceParkHook(ParkHook hook) nothrow @nogc
{
    const previous = currentHook;
    currentHook = hook;
    return previous;
}

/++
A scheduler's park permit for the task its worker thread is running, made once per task slot and reused by the
slot's later tasks: what a task fiber's own `Parker` is. Returns null when the calling thread runs no task (a loop
callback, or a thread with no scheduler). It may allocate the slot's parker the first time; it must not block.
+/
alias TaskParker = Parker function() @safe nothrow;

private TaskParker currentTaskParker;

/// Install the calling thread's task-parker resolver and return the previous one. The reactor installs it on each
/// worker, beside its `ParkHook`.
TaskParker replaceTaskParker(TaskParker resolver) nothrow @nogc
{
    const previous = currentTaskParker;
    currentTaskParker = resolver;
    return previous;
}

/++
The running task's own `Parker`, or null off a task. A logical thread is a task fiber on a reactor worker, so a lock
or monitor that keys its owner by `Parker` (`flint.conc.parklock`, `flint.conc.monitor`) takes this one on a task
fiber: two fibers on one worker are two owners, whatever `Thread` object they share. Off a task the caller uses the
platform thread's own parker.
+/
Parker taskParker() nothrow
{
    const resolver = currentTaskParker;
    return resolver is null ? null : resolver();
}

// The calling OS thread's own parker, once its owner (the Java runtime) has said which one it is.
private Parker threadParker;

/++
The calling logical thread's parker in one thread-local load when it is known: the running task's (`taskParker`),
else the parker `rememberThreadParker` recorded for this OS thread, else null (the caller resolves it once, from its
`Thread`, and records it). A monitor's or lock's uncontended enter pays this instead of a `Thread` lookup.
+/
pragma(inline, true) Parker logicalParker() nothrow
{
    const resolver = currentTaskParker;
    if (resolver !is null)
    {
        if (auto own = resolver())
            return own;
    }
    return threadParker;
}

// The calling OS thread's owner for engine and framework sections (`sectionOwner`), made on its first section.
private Parker sectionParker;

/++
The lock owner for a section of engine or framework code that takes a `flint.conc` lock or monitor directly (a
once-open, a close, a compile, a lazy load): the running task's parker on a reactor fiber, else this OS thread's
section parker, made once. Stable for the logical thread, so a section may re-enter a monitor it holds. It is not
the parker a platform thread's Java `Thread` gets (`rememberThreadParker`): a section's lock is the section's own,
never one Java code takes too. Allocates only a thread's first time.
+/
Parker sectionOwner() nothrow
{
    if (auto own = taskParker())
        return own;
    if (sectionParker is null)
        sectionParker = new Parker;
    return sectionParker;
}

/// Record the calling OS thread's own parker for `logicalParker`; it stays this thread's for the thread's life.
void rememberThreadParker(Parker parker) nothrow @nogc
{
    threadParker = parker;
}

/++
Java's per-thread park permit. Allocate one per logical thread (Java's `Thread` keeps one); any thread may call
`unpark`, while only the owning logical thread parks on it.
+/
final class Parker
{
    // The permit, and the word a native thread sleeps on: 1 when available.
    private shared uint permit;
    // Guards `target`: a parked task's wake, read by `unpark` on another thread.
    private shared uint guard;
    // Set while a cooperative wait is attached, so `unpark` reads `target` only when it may hold a wake.
    private shared uint attached;
    // Set while the owner sleeps natively, so `unpark` makes the wake system call only when it can matter.
    private shared uint sleeping;
    private WakeTarget target;
    // `flint.conc.parklock`'s intrusive queue link and wait state: a logical thread waits in at most one queue at a
    // time, so its parker is the queue node and a wait allocates nothing. Guarded by the monitor's lock.
    package(flint.conc) Parker next;
    package(flint.conc) uint waitState;
    // The owner's note about the current wait (Java's `parkBlocker`), guarded like `target`.
    private Object attachment_;
    private string attachmentType_;

    // Bound one native sleep so a platform timeout that takes a 32-bit millisecond count cannot overflow.
    private enum long maxSleepNanos = 86_400_000_000_000L;

    /// Make the permit available and resume the owner if it is parked. Permits do not accumulate.
    void unpark() nothrow @nogc
    {
        if (atomicExchange(&permit, 1u) == 1u)
            return;
        // Dekker with `sleepNative`: it stores `sleeping` before the futex reads the permit.
        if (atomicLoad(sleeping) != 0)
            wakeOne(permit);
        if (atomicLoad(attached) == 0)
            return;
        lock();
        auto pending = target;
        unlock();
        if (pending.signal !is null)
            pending.signal(pending);
    }

    /++
    An object the owner associates with its current wait, and the owner-defined name of its type: what Java's
    `Thread.parkBlocker` records for `LockSupport.getBlocker`. Any thread may read it; it does not affect parking.
    +/
    Object attachment(out string typeName) nothrow @nogc
    {
        lock();
        scope (exit)
            unlock();
        typeName = attachmentType_;
        return attachment_;
    }

    /// ditto
    void attach(Object value, string typeName) nothrow @nogc
    {
        lock();
        attachment_ = value;
        attachmentType_ = typeName;
        unlock();
    }

    /// Whether a permit is available, without consuming it.
    bool available() nothrow @nogc
    {
        return atomicLoad(permit) != 0;
    }

    /// Consume the permit if it is available; whether it was.
    bool tryConsume() nothrow @nogc
    {
        return atomicLoad(permit) != 0 && atomicExchange(&permit, 0u) == 1u;
    }

    /// Park with no timeout (Java's `park()`). Returns on `unpark`, on cancellation of a parked task, or spuriously.
    void park() nothrow @nogc
    {
        parkUntil(long.max);
    }

    /// Park at most `nanos` nanoseconds (Java's `parkNanos`). A nonpositive timeout consumes any permit and
    /// returns at once.
    void parkNanos(long nanos) nothrow @nogc
    {
        if (nanos <= 0)
        {
            tryConsume();
            return;
        }
        const now = monotonicNanoseconds();
        const limit = long.max - 1 - now;
        parkUntil(nanos >= limit ? long.max - 1 : now + nanos);
    }

    /// Park until `end` on the process monotonic clock (`flint.conc.Deadline.monotonicNanoseconds`); `long.max`
    /// waits without a time limit.
    void parkUntil(long end) nothrow @nogc
    {
        if (tryConsume())
            return;
        if (end != long.max && monotonicNanoseconds() >= end)
            return;
        const hook = currentHook;
        if (hook !is null)
        {
            const outcome = hook(this, end);
            if (outcome == Parked.cancelled)
            {
                const brief = monotonicNanoseconds() + 1_000_000;
                sleepNative(end < brief ? end : brief);
            }
            if (outcome != Parked.notATask)
            {
                tryConsume();
                return;
            }
        }
        sleepNative(end);
        tryConsume();
    }

    /++
    Store a parked task's wake. Called by a `ParkHook` before it suspends; `Attach.attached` is the only outcome
    after which the hook suspends (and then calls `detach`). `Attach.permitAvailable` means the permit came first.
    `Attach.occupied` means another task already waits on this parker: two tasks share one logical thread (fibers
    whose `Thread` identity is their worker's), so the hook waits briefly without a wake instead of replacing the
    other task's.
    +/
    Attach attach(WakeTarget wake) nothrow @nogc
    {
        lock();
        if (atomicLoad(attached) != 0)
        {
            unlock();
            return Attach.occupied;
        }
        target = wake;
        atomicStore(attached, 1u);
        unlock();
        // Dekker with `unpark`: the attach flag is stored before the permit is read, and `unpark` stores the
        // permit before it reads the flag, so at least one of the two sees the other.
        if (atomicLoad(permit) == 0)
            return Attach.attached;
        detach();
        return Attach.permitAvailable;
    }

    /// Clear the stored wake. Called by a `ParkHook` after it resumes from an `Attach.attached` wait.
    void detach() nothrow @nogc
    {
        lock();
        target = WakeTarget.init;
        atomicStore(attached, 0u);
        unlock();
    }

    private void sleepNative(long end) nothrow @nogc
    {
        long nanos = maxSleepNanos;
        if (end != long.max)
        {
            const remaining = end - monotonicNanoseconds();
            if (remaining <= 0)
                return;
            if (remaining < nanos)
                nanos = remaining;
        }
        // One sleep: it ends on unpark, on timeout or spuriously, which `park` allows.
        atomicStore(sleeping, 1u);
        wait(permit, 0u, nanos);
        atomicStore(sleeping, 0u);
    }

    private void lock() nothrow @nogc
    {
        while (!cas(&guard, 0u, 1u))
        {
        }
    }

    private void unlock() nothrow @nogc
    {
        atomicStore(guard, 0u);
    }
}

@("Parker: an unpark before park makes the next park return at once, and permits do not accumulate")
unittest
{
    auto parker = new Parker;
    assert(!parker.available());
    string typeName;
    assert(parker.attachment(typeName) is null && typeName is null);
    parker.attach(parker, "Parker");
    assert(parker.attachment(typeName) is parker && typeName == "Parker");
    parker.unpark();
    parker.unpark();
    assert(parker.available());
    parker.park();
    assert(!parker.available(), "park consumes the single permit");
    const start = monotonicNanoseconds();
    parker.parkNanos(2_000_000);
    assert(monotonicNanoseconds() - start >= 1_000_000 || !parker.available(),
            "a second park must not find a second permit");
}

@("Parker: a nonpositive parkNanos consumes the permit and returns without sleeping")
unittest
{
    auto parker = new Parker;
    parker.parkNanos(0);
    parker.parkNanos(-5);
    parker.unpark();
    parker.parkNanos(-1);
    assert(!parker.available());
}

@("Parker: a timed park returns after its timeout when nobody unparks")
unittest
{
    auto parker = new Parker;
    const start = monotonicNanoseconds();
    // A spurious futex return is allowed, so loop as a Java caller does.
    while (monotonicNanoseconds() - start < 3_000_000)
        parker.parkNanos(3_000_000 - (monotonicNanoseconds() - start));
    assert(monotonicNanoseconds() - start >= 3_000_000);
    parker.parkUntil(monotonicNanoseconds() - 1);
}

/++
A new parker as an `Object`, and the parker an `Object` holds (null for anything else). For a package that keeps
the parker erased, as Java's `Thread` facade does: the class-template instances `new` and a cast instantiate for
`Parker` then stay in this package instead of landing in the caller's package's first object.
+/
Object newParker() nothrow
{
    return new Parker;
}

/// ditto
Parker asParker(Object held) nothrow @nogc
{
    return cast(Parker) held;
}
