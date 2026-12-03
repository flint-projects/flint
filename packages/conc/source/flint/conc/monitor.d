/++
Per-object monitors for logical threads (reactor task fibers and native threads): the engine under Java's
`synchronized` and `Object.wait`/`notify`/`notifyAll`, on `flint.conc.parklock`.

An object carries nothing for this: a monitor exists only while some logical thread holds it, waits to enter it
or waits on it. A process-wide table, split into stripes by the object's address, maps each such object to a
`ParkLock` and its `ParkCondition` (the object's wait set). When the last of those threads leaves, the entry goes
back to its stripe's spare list for the next object, so a program that never synchronizes pays nothing and one that
does allocates only when more monitors are in use at once than before.

Every operation is `nothrow @nogc`. `monitorEnter` returns `Entered.needsEntry`, without waiting, when its stripe
has no spare entry; the caller then calls `reserveMonitor` (which allocates) and enters again. A logical thread is
identified by its `flint.conc.parker.Parker`, as in `flint.conc.parklock`. The key is the object's address, which
the D garbage collector never moves; a holder or waiter keeps the object reachable, and an idle entry forgets it.
+/
module flint.conc.monitor;

import core.atomic : atomicStore, cas;
import flint.conc.parker : Parker;
import flint.conc.parklock : Abandon, ParkCondition, ParkLock, Waited;
import flint.conc.slot : ProcessSlot;

@safe:

/// What `monitorEnter` did.
enum Entered
{
    /// The calling logical thread holds the monitor (once more, if it already held it).
    acquired,
    /// The object's stripe has no spare entry: call `reserveMonitor` and enter again. Nothing changed.
    needsEntry,
    /// Another logical thread holds the monitor or waits to enter it (`monitorTryEnter` only). Nothing changed.
    busy,
}

/++
Enter `obj`'s monitor, waiting without a time limit until it is free; a thread that holds it enters again. The wait
cannot be abandoned, as Java's `monitorenter` cannot be interrupted. `obj` must not be null.
+/
Entered monitorEnter(Object obj, Parker self) nothrow @nogc
{
    auto entry = join(obj);
    if (entry is null)
        return Entered.needsEntry;
    const outcome = entry.lock.lock(self, long.max, null);
    assert(outcome == Waited.acquired);
    return Entered.acquired;
}

/// Enter `obj`'s monitor if nobody holds or waits to enter it, or `self` already holds it; never waits. Returns
/// `Entered.acquired`, `busy`, or `needsEntry` as `monitorEnter` does.
Entered monitorTryEnter(Object obj, Parker self) nothrow @nogc
{
    auto entry = join(obj);
    if (entry is null)
        return Entered.needsEntry;
    if (entry.lock.tryLock(self))
        return Entered.acquired;
    leave(obj, entry);
    return Entered.busy;
}

/// Leave `obj`'s monitor once. False, changing nothing, when `self` does not hold it.
bool monitorExit(Object obj, Parker self) nothrow @nogc
{
    auto stripe = stripeOf(obj);
    if (stripe is null)
        return false;
    const key = keyOf(obj);
    stripe.acquire();
    scope (exit)
        stripe.release();
    auto entry = stripe.find(key);
    if (entry is null || !entry.lock.unlock(self))
        return false;
    stripe.drop(entry);
    return true;
}

/++
Java's `Object.wait`: release every hold `self` has on `obj`'s monitor, wait until notified, `deadline` (monotonic
nanoseconds, `flint.conc.parklock.monotonicNow`; `long.max` for none) passes, or `abandon` (may be null) returns
true, then hold the monitor again as many times as before. Returns `Waited.acquired` when notified, `timedOut`,
`abandoned`, or `notOwner` without waiting when `self` does not hold the monitor. A notification that races a
timeout or abandonment counts as a notification.
+/
Waited monitorWait(Object obj, Parker self, long deadline, scope Abandon abandon) nothrow @nogc
{
    auto entry = owned(obj, self);
    if (entry is null)
        return Waited.notOwner;
    // `self` holds the monitor, so its entry stays in the table until `self` leaves it.
    return entry.waitSet.await(self, deadline, abandon);
}

/// Java's `Object.notify`: wake the longest waiter on `obj`. False, changing nothing, when `self` does not hold
/// `obj`'s monitor.
bool monitorNotify(Object obj, Parker self) nothrow @nogc
{
    auto entry = owned(obj, self);
    return entry !is null && entry.waitSet.signal(self);
}

/// Java's `Object.notifyAll`: wake every waiter on `obj`. False, changing nothing, when `self` does not hold
/// `obj`'s monitor.
bool monitorNotifyAll(Object obj, Parker self) nothrow @nogc
{
    auto entry = owned(obj, self);
    return entry !is null && entry.waitSet.signalAll(self);
}

/// Whether `self` holds `obj`'s monitor (Java's `Thread.holdsLock`).
bool monitorHeldBy(Object obj, Parker self) nothrow @nogc
{
    return owned(obj, self) !is null;
}

/++
Give `obj`'s stripe one more spare entry, creating the table on first use: what `monitorEnter` asks for with
`Entered.needsEntry`. Allocates; another thread may use the entry first, so the caller enters again in a loop.
+/
void reserveMonitor(Object obj) nothrow
{
    auto table = tables.get();
    if (table is null)
        table = tables.setIfAbsent(new MonitorTable);
    auto entry = new MonitorEntry;
    auto stripe = &table.stripes[stripeIndex(keyOf(obj))];
    stripe.acquire();
    entry.next = stripe.spare;
    stripe.spare = entry;
    stripe.release();
}

/// How many objects have a monitor entry now: those held, entered or waited on. For tests and diagnostics.
size_t monitorsInUse() nothrow @nogc
{
    auto table = tables.get();
    if (table is null)
        return 0;
    size_t count;
    foreach (ref stripe; table.stripes)
    {
        stripe.acquire();
        for (auto e = stripe.active; e !is null; e = e.next)
            ++count;
        stripe.release();
    }
    return count;
}

private enum stripeBits = 6;

// One monitor: the object it serves while in use, how many logical-thread entries it has (holds, enter waits and
// object waits, counted per `monitorEnter`), and the lock and wait set. Guarded by its stripe.
private final class MonitorEntry
{
    size_t key;
    size_t users;
    MonitorEntry next;
    ParkLock lock;
    ParkCondition waitSet;

    this() nothrow
    {
        lock = new ParkLock;
        waitSet = new ParkCondition(lock);
    }
}

private struct Stripe
{
    shared uint guard;
    // Entries in use, and idle entries ready for the next object.
    MonitorEntry active;
    MonitorEntry spare;

    void acquire() nothrow @nogc
    {
        while (!cas(&guard, 0u, 1u))
        {
        }
    }

    void release() nothrow @nogc
    {
        atomicStore(guard, 0u);
    }

    MonitorEntry find(size_t key) nothrow @nogc
    {
        for (auto e = active; e !is null; e = e.next)
            if (e.key == key)
                return e;
        return null;
    }

    // Under the guard: count one fewer entry of `entry`'s object; the last one returns it to the spares.
    void drop(MonitorEntry entry) nothrow @nogc
    {
        assert(entry.users > 0);
        if (--entry.users != 0)
            return;
        MonitorEntry previous;
        for (auto e = active; e !is null; previous = e, e = e.next)
            if (e is entry)
            {
                if (previous is null)
                    active = e.next;
                else
                    previous.next = e.next;
                break;
            }
        entry.key = 0;
        entry.next = spare;
        spare = entry;
    }
}

private final class MonitorTable
{
    Stripe[1 << stripeBits] stripes;
}

private shared ProcessSlot!MonitorTable tables;

private size_t keyOf(Object obj) nothrow @nogc
{
    assert(obj !is null, "a monitor needs an object");
    return cast(size_t) cast(void*) obj;
}

private size_t stripeIndex(size_t key) nothrow @nogc
{
    // Fibonacci hashing of the address without its alignment bits.
    return cast(size_t)(((cast(ulong) key >> 4) * 0x9E37_79B9_7F4A_7C15UL) >> (64 - stripeBits));
}

private Stripe* stripeOf(Object obj) nothrow @nogc
{
    auto table = tables.get();
    return table is null ? null : &table.stripes[stripeIndex(keyOf(obj))];
}

// The entry of `obj`, counted for one more `monitorEnter`; null when the stripe has no spare entry.
private MonitorEntry join(Object obj) nothrow @nogc
{
    auto stripe = stripeOf(obj);
    if (stripe is null)
        return null;
    const key = keyOf(obj);
    stripe.acquire();
    scope (exit)
        stripe.release();
    auto entry = stripe.find(key);
    if (entry is null)
    {
        entry = stripe.spare;
        if (entry is null)
            return null;
        stripe.spare = entry.next;
        entry.key = key;
        entry.next = stripe.active;
        stripe.active = entry;
    }
    ++entry.users;
    return entry;
}

// Undo `join` for an enter that did not take the monitor.
private void leave(Object obj, MonitorEntry entry) nothrow @nogc
{
    auto stripe = stripeOf(obj);
    stripe.acquire();
    stripe.drop(entry);
    stripe.release();
}

// The entry of `obj` when `self` holds its monitor, else null. Checked under the stripe guard, so the entry cannot
// be recycled for another object meanwhile; once `self` is known to hold it, it stays until `self` leaves.
private MonitorEntry owned(Object obj, Parker self) nothrow @nogc
{
    auto stripe = stripeOf(obj);
    if (stripe is null)
        return null;
    const key = keyOf(obj);
    stripe.acquire();
    scope (exit)
        stripe.release();
    auto entry = stripe.find(key);
    return entry !is null && entry.lock.heldBy(self) ? entry : null;
}
