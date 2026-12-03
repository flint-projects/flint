/++
A reentrant lock with condition queues for logical threads (reactor task fibers and native threads): the engine
under Java's `ReentrantLock`, its `Condition`s, and object monitors.

A logical thread is identified by its `flint.conc.parker.Parker`, which is also its queue node, so no operation
allocates. Ownership passes from `unlock` straight to the first queued waiter (first in, first out), so a waiter
cannot be overtaken once queued; `tryLock` only takes a lock nobody holds or waits for. Waiting parks the caller's
parker, so a task fiber suspends without blocking its worker. A wait ends early when its `abandon` callback says so
(Java's interrupt: the caller unparks the parker and the callback reads the interrupt flag).
+/
module flint.conc.parklock;

import core.atomic : atomicStore, cas;
import flint.conc.parker : Parker;

@safe:

/// How a wait for a lock or a condition ended.
enum Waited
{
    /// The lock is held (for a condition: the caller was signalled and holds the lock again).
    acquired,
    /// The deadline passed (for a condition: the lock is held again).
    timedOut,
    /// `abandon` returned true (for a condition: the lock is held again).
    abandoned,
    /// The caller does not hold the lock (conditions only); nothing changed.
    notOwner,
}

/// The callback a wait polls after each wake-up; true ends the wait.
alias Abandon = bool delegate() @safe nothrow @nogc;

private enum uint idle = 0, lockQueued = 1, conditionQueued = 2, signalled = 3;

/// A reentrant lock owned by one logical thread at a time.
final class ParkLock
{
    private shared uint guard;
    private Parker owner;
    private uint holds;
    private Parker head, tail;
    private uint queued;

    /// Take the lock if nobody holds or waits for it, or if `self` already holds it. Never waits.
    bool tryLock(Parker self) nothrow @nogc
    {
        lockGuard();
        scope (exit)
            unlockGuard();
        return enterNow(self);
    }

    /++
    Take the lock, waiting until it is handed over, `deadline` (monotonic nanoseconds; `long.max` for none) passes,
    or `abandon` (may be null) returns true. Returns `Waited.acquired`, `timedOut` or `abandoned`.
    +/
    Waited lock(Parker self, long deadline, scope Abandon abandon) nothrow @nogc
    {
        lockGuard();
        if (enterNow(self))
        {
            unlockGuard();
            return Waited.acquired;
        }
        enqueue(self, lockQueued);
        unlockGuard();
        for (;;)
        {
            self.parkUntil(deadline);
            lockGuard();
            if (owner is self)
            {
                unlockGuard();
                return Waited.acquired;
            }
            const expired = deadline != long.max && monotonicNow() >= deadline;
            if (expired || (abandon !is null && abandon()))
            {
                remove(self);
                unlockGuard();
                return expired ? Waited.timedOut : Waited.abandoned;
            }
            unlockGuard();
        }
    }

    /// Release one hold; the last one hands the lock to the first waiter. False, changing nothing, when `self`
    /// does not hold the lock.
    bool unlock(Parker self) nothrow @nogc
    {
        lockGuard();
        if (owner !is self)
        {
            unlockGuard();
            return false;
        }
        if (--holds > 0)
        {
            unlockGuard();
            return true;
        }
        auto next = handOff();
        unlockGuard();
        if (next !is null)
            next.unpark();
        return true;
    }

    /// Whether `self` holds the lock.
    bool heldBy(Parker self) nothrow @nogc
    {
        lockGuard();
        scope (exit)
            unlockGuard();
        return owner is self;
    }

    /// How many holds `self` has: zero when it does not hold the lock.
    uint holdCount(Parker self) nothrow @nogc
    {
        lockGuard();
        scope (exit)
            unlockGuard();
        return owner is self ? holds : 0;
    }

    /// Whether any logical thread holds the lock.
    bool locked() nothrow @nogc
    {
        lockGuard();
        scope (exit)
            unlockGuard();
        return owner !is null;
    }

    /// How many logical threads wait for the lock.
    uint queueLength() nothrow @nogc
    {
        lockGuard();
        scope (exit)
            unlockGuard();
        return queued;
    }

    /// Whether `waiter` waits for the lock.
    bool queues(Parker waiter) nothrow @nogc
    {
        lockGuard();
        scope (exit)
            unlockGuard();
        for (auto p = head; p !is null; p = p.next)
            if (p is waiter)
                return true;
        return false;
    }

    // Under the guard: take a free, unqueued lock or re-enter.
    private bool enterNow(Parker self) nothrow @nogc
    {
        if (owner is self)
        {
            ++holds;
            return true;
        }
        if (owner !is null || head !is null)
            return false;
        owner = self;
        holds = 1;
        return true;
    }

    // Under the guard: give the lock to the first waiter, or free it. Returns the waiter to unpark.
    private Parker handOff() nothrow @nogc
    {
        auto next = head;
        if (next is null)
        {
            owner = null;
            holds = 0;
            return null;
        }
        head = next.next;
        if (head is null)
            tail = null;
        --queued;
        next.next = null;
        next.waitState = idle;
        owner = next;
        holds = 1;
        return next;
    }

    private void enqueue(Parker self, uint state) nothrow @nogc
    {
        self.next = null;
        self.waitState = state;
        if (tail is null)
            head = self;
        else
            tail.next = self;
        tail = self;
        ++queued;
    }

    private void remove(Parker self) nothrow @nogc
    {
        Parker previous;
        for (auto p = head; p !is null; previous = p, p = p.next)
            if (p is self)
            {
                if (previous is null)
                    head = p.next;
                else
                    previous.next = p.next;
                if (tail is p)
                    tail = previous;
                p.next = null;
                p.waitState = idle;
                --queued;
                return;
            }
    }

    private void lockGuard() nothrow @nogc
    {
        while (!cas(&guard, 0u, 1u))
        {
        }
    }

    private void unlockGuard() nothrow @nogc
    {
        atomicStore(guard, 0u);
    }
}

/// A condition queue bound to one `ParkLock`: Java's `Condition` and an object's wait set.
final class ParkCondition
{
    private ParkLock monitor;
    private Parker head, tail;
    private uint waiting;

    /// A condition of `monitor`.
    this(ParkLock monitor) nothrow @nogc
    {
        this.monitor = monitor;
    }

    /// The monitor this condition belongs to.
    ParkLock owner() nothrow @nogc
    {
        return monitor;
    }

    /++
    Release every hold `self` has on the monitor, wait until signalled, `deadline` passes or `abandon` returns
    true, then take the monitor again (without a deadline) with the same hold count. Returns `Waited.acquired`
    when signalled, `timedOut`, `abandoned`, or `notOwner` without waiting when `self` does not hold the monitor.
    A signal that races a timeout or abandonment counts as a signal, as Java's does.
    +/
    Waited await(Parker self, long deadline, scope Abandon abandon) nothrow @nogc
    {
        auto m = monitor;
        m.lockGuard();
        if (m.owner !is self)
        {
            m.unlockGuard();
            return Waited.notOwner;
        }
        const saved = m.holds;
        self.next = null;
        self.waitState = conditionQueued;
        if (tail is null)
            head = self;
        else
            tail.next = self;
        tail = self;
        ++waiting;
        auto next = m.handOff();
        m.unlockGuard();
        if (next !is null)
            next.unpark();

        Waited outcome;
        for (;;)
        {
            self.parkUntil(deadline);
            m.lockGuard();
            if (self.waitState == signalled)
            {
                self.waitState = idle;
                m.unlockGuard();
                outcome = Waited.acquired;
                break;
            }
            const expired = deadline != long.max && monotonicNow() >= deadline;
            if (expired || (abandon !is null && abandon()))
            {
                removeWaiter(self);
                m.unlockGuard();
                outcome = expired ? Waited.timedOut : Waited.abandoned;
                break;
            }
            m.unlockGuard();
        }
        m.lock(self, long.max, null);
        m.lockGuard();
        m.holds = saved;
        m.unlockGuard();
        return outcome;
    }

    /// Wake the longest waiter. False, changing nothing, when `self` does not hold the monitor.
    bool signal(Parker self) nothrow @nogc
    {
        auto m = monitor;
        m.lockGuard();
        if (m.owner !is self)
        {
            m.unlockGuard();
            return false;
        }
        auto first = head;
        if (first !is null)
            take(first);
        m.unlockGuard();
        if (first !is null)
            first.unpark();
        return true;
    }

    /// Wake every waiter. False, changing nothing, when `self` does not hold the monitor.
    bool signalAll(Parker self) nothrow @nogc
    {
        auto m = monitor;
        m.lockGuard();
        if (m.owner !is self)
        {
            m.unlockGuard();
            return false;
        }
        // Unpark under the guard: a woken waiter takes the guard before it reuses its queue link.
        while (head !is null)
        {
            auto p = head;
            take(p);
            p.unpark();
        }
        m.unlockGuard();
        return true;
    }

    /// How many logical threads wait on this condition; -1 when `self` does not hold the monitor.
    long waiters(Parker self) nothrow @nogc
    {
        auto m = monitor;
        m.lockGuard();
        scope (exit)
            m.unlockGuard();
        return m.owner is self ? cast(long) waiting : -1L;
    }

    // Under the monitor's guard: unlink the first waiter and mark it signalled.
    private void take(Parker first) nothrow @nogc
    {
        head = first.next;
        if (head is null)
            tail = null;
        --waiting;
        first.next = null;
        first.waitState = signalled;
    }

    private void removeWaiter(Parker self) nothrow @nogc
    {
        Parker previous;
        for (auto p = head; p !is null; previous = p, p = p.next)
            if (p is self)
            {
                if (previous is null)
                    head = p.next;
                else
                    previous.next = p.next;
                if (tail is p)
                    tail = previous;
                p.next = null;
                p.waitState = idle;
                --waiting;
                return;
            }
    }
}

/// The process monotonic clock in nanoseconds (`flint.conc.Deadline`'s), without compiling flint.conc's package
/// module into the caller.
long monotonicNow() nothrow @nogc
{
    static import flint.conc.sys.cancellation;

    return flint.conc.sys.cancellation.monotonicNanoseconds();
}

/++
A new monitor and condition as `Object`s, and back: for a package that must not instantiate druntime's class
templates for these types itself (see `flint.conc.parker.newParker`).
+/
ParkLock newParkLock() nothrow
{
    return new ParkLock;
}

/// ditto
ParkCondition newCondition(ParkLock monitor) nothrow
{
    return new ParkCondition(monitor);
}
