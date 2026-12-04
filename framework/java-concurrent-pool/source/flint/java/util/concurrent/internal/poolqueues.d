// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
The work queues behind `Executors`' factories and `ScheduledThreadPoolExecutor` (package-internal).

Java's factories pass a `LinkedBlockingQueue`, a `SynchronousQueue` or `ScheduledThreadPoolExecutor`'s private
`DelayedWorkQueue` to `ThreadPoolExecutor`. Those public queues are not ported yet (their base, `AbstractQueue`, is
not mapped), so the pools use these `BlockingQueue!Runnable` engines instead: a FIFO with an optional capacity, a
zero-capacity hand-off whose `offer` succeeds only when a taker is waiting, and a deadline-ordered queue. Each one is
guarded by a `ReentrantLock` and waits on its `Condition`s, so a waiting worker can be interrupted the way Java's
`ThreadPoolExecutor` interrupts idle workers. Iterators are snapshots (Java's are weakly consistent).
+/
module flint.java.util.concurrent.internal.poolqueues;

import flint.conc.parklock : monotonicNow;
import flint.engine.aot.any : Any;
import flint.java.lang.interruptedexception : InterruptedException;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.runnable : Runnable;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.illegalstateexception : IllegalStateException;
import flint.java.lang.thread : Thread;
import flint.java.util.abstractcollection : AbstractCollection;
import flint.java.util.collection : Collection;
import flint.java.util.concurrent : TimeUnit, toNanos;
import flint.java.util.concurrent.blockingqueue : BlockingQueue;
import flint.java.util.concurrent.delayed : Delayed;
import flint.java.util.concurrent.locks.contracts : Condition;
import flint.java.util.concurrent.locks.reentrantlock : ReentrantLock;
import flint.java.util.iterator : Iterator;
import flint.java.util.nosuchelementexception : NoSuchElementException;

@safe:

/// The shared part of the pool queues: the lock, Java's derived operations and the snapshot iterator.
package(flint.java.util.concurrent) abstract class LockedTaskQueue : AbstractCollection!Runnable,
    BlockingQueue!Runnable
{
    protected ReentrantLock lock;
    protected Condition notEmpty;
    protected Condition notFull;

    this()
    {
        lock = new ReentrantLock();
        notEmpty = lock.newCondition();
        notFull = lock.newCondition();
    }

    // ---- what each queue supplies, called with the lock held ----

    /// Insert `e` if there is room now.
    protected abstract bool insertLocked(Runnable e);
    /// Remove and return the head if one is available now, else null.
    protected abstract Runnable takeLocked();
    /// The head if one is available now, else null.
    protected abstract Runnable peekLocked();
    /// The elements, head first.
    protected abstract Runnable[] snapshotLocked();
    /// Remove the first element identical to `e`.
    protected abstract bool removeLocked(Runnable e);
    /// Remove every element.
    protected abstract void clearLocked();
    /// The number of elements.
    protected abstract int sizeLocked();
    /// How many more elements fit.
    protected abstract int remainingLocked();
    /// How long a taker must still wait for the head, in nanoseconds; 0 when it is available, long.max when empty.
    protected long headDelayLocked()
    {
        return sizeLocked() == 0 ? long.max : 0;
    }

    /// Hooks around a waiting taker (the hand-off counts its takers).
    protected void takerArrivedLocked()
    {
    }

    protected void takerLeftLocked()
    {
    }

    // ---- BlockingQueue ----

    override bool offer(Runnable e)
    {
        if (e is null)
            throw new NullPointerException;
        lock.lock();
        scope (exit)
            lock.unlock();
        if (!insertLocked(e))
            return false;
        notEmpty.signal();
        return true;
    }

    override bool add(Runnable e)
    {
        if (offer(e))
            return true;
        throw new IllegalStateException("Queue full");
    }

    override void put(Runnable e)
    {
        if (e is null)
            throw new NullPointerException;
        lock.lockInterruptibly();
        scope (exit)
            lock.unlock();
        while (!insertLocked(e))
            notFull.await();
        notEmpty.signal();
    }

    override bool offer(Runnable e, long timeout, TimeUnit unit)
    {
        if (e is null)
            throw new NullPointerException;
        long nanos = toNanos(unit, timeout);
        lock.lockInterruptibly();
        scope (exit)
            lock.unlock();
        while (!insertLocked(e))
        {
            if (nanos <= 0)
                return false;
            nanos = notFull.awaitNanos(nanos);
        }
        notEmpty.signal();
        return true;
    }

    override Runnable take()
    {
        lock.lockInterruptibly();
        scope (exit)
            lock.unlock();
        takerArrivedLocked();
        scope (exit)
            takerLeftLocked();
        for (;;)
        {
            const delay = headDelayLocked();
            if (delay == 0)
                return takenLocked();
            try
            {
                if (delay == long.max)
                    notEmpty.await();
                else
                    notEmpty.awaitNanos(delay);
            }
            catch (InterruptedException interrupted)
                return takenOnInterruptLocked(interrupted);
        }
    }

    override Runnable poll(long timeout, TimeUnit unit)
    {
        long nanos = toNanos(unit, timeout);
        lock.lockInterruptibly();
        scope (exit)
            lock.unlock();
        takerArrivedLocked();
        scope (exit)
            takerLeftLocked();
        for (;;)
        {
            const delay = headDelayLocked();
            if (delay == 0)
                return takenLocked();
            if (nanos <= 0)
                return null;
            const left = nanos;
            try
                nanos = notEmpty.awaitNanos(delay < left ? delay : left);
            catch (InterruptedException interrupted)
                return takenOnInterruptLocked(interrupted);
            if (delay < left)
                nanos = left - (delay - nanos);
        }
    }

    // An interrupted taker rethrows, unless an element was already handed to it: then it takes the element and
    // keeps the interrupt status, so the element is not stranded.
    private Runnable takenOnInterruptLocked(InterruptedException interrupted)
    {
        if (!handedToTakerLocked())
            throw interrupted;
        Thread.currentThread().interrupt();
        return takenLocked();
    }

    /// Whether an element is reserved for the calling taker (the hand-off reserves elements for waiting takers).
    protected bool handedToTakerLocked()
    {
        return false;
    }

    // Take the head, wake a putter and pass the signal on to the next taker while elements remain.
    private Runnable takenLocked()
    {
        auto head = takeLocked();
        notFull.signal();
        if (headDelayLocked() != long.max)
            notEmpty.signal();
        return head;
    }

    override Runnable poll()
    {
        lock.lock();
        scope (exit)
            lock.unlock();
        return headDelayLocked() == 0 ? takenLocked() : null;
    }

    override Runnable peek()
    {
        lock.lock();
        scope (exit)
            lock.unlock();
        return peekLocked();
    }

    override Runnable remove()
    {
        auto head = poll();
        if (head is null)
            throw new NoSuchElementException;
        return head;
    }

    override Runnable element()
    {
        auto head = peek();
        if (head is null)
            throw new NoSuchElementException;
        return head;
    }

    override int remainingCapacity()
    {
        lock.lock();
        scope (exit)
            lock.unlock();
        return remainingLocked();
    }

    override bool remove(Runnable o)
    {
        if (o is null)
            return false;
        lock.lock();
        scope (exit)
            lock.unlock();
        if (!removeLocked(o))
            return false;
        notFull.signal();
        return true;
    }

    override bool remove(Any o)
    {
        Runnable task;
        return o.tryGet(task) && remove(task);
    }

    override bool contains(Runnable o)
    {
        if (o is null)
            return false;
        lock.lock();
        scope (exit)
            lock.unlock();
        foreach (e; snapshotLocked())
            if (e is o)
                return true;
        return false;
    }

    override bool contains(Any o)
    {
        Runnable task;
        return o.tryGet(task) && contains(task);
    }

    override int drainTo(Collection!Runnable c)
    {
        return drainTo(c, int.max);
    }

    override int drainTo(Collection!Runnable c, int maxElements)
    {
        if (c is null)
            throw new NullPointerException;
        if (c is this)
            throw new IllegalArgumentException;
        if (maxElements <= 0)
            return 0;
        lock.lock();
        scope (exit)
            lock.unlock();
        int n;
        while (n < maxElements && headDelayLocked() == 0)
        {
            c.add(takeLocked());
            ++n;
        }
        if (n > 0)
            notFull.signalAll();
        return n;
    }

    // ---- Collection ----

    override int size()
    {
        lock.lock();
        scope (exit)
            lock.unlock();
        return sizeLocked();
    }

    override void clear()
    {
        lock.lock();
        scope (exit)
            lock.unlock();
        clearLocked();
        notFull.signalAll();
    }

    override Runnable[] toArray()
    {
        lock.lock();
        scope (exit)
            lock.unlock();
        return snapshotLocked();
    }

    override Iterator!Runnable iterator()
    {
        return new SnapshotIterator(this, toArray());
    }

    override bool equals(Object o)
    {
        return o is this;
    }

    override int hashCode()
    {
        return cast(int) toHash();
    }
}

private final class SnapshotIterator : Iterator!Runnable
{
    private LockedTaskQueue queue;
    private Runnable[] items;
    private size_t next_;
    private Runnable last;

    this(LockedTaskQueue queue, Runnable[] items) pure nothrow @nogc
    {
        this.queue = queue;
        this.items = items;
    }

    override bool hasNext()
    {
        return next_ < items.length;
    }

    override Runnable next()
    {
        if (next_ >= items.length)
            throw new NoSuchElementException;
        last = items[next_++];
        return last;
    }

    override void remove()
    {
        if (last is null)
            throw new IllegalStateException;
        queue.remove(last);
        last = null;
    }
}

/// A FIFO with an optional capacity: Java's `LinkedBlockingQueue` contract for `newFixedThreadPool` and
/// `newSingleThreadExecutor`. The storage is a growing ring.
package(flint.java.util.concurrent) final class LinkedTaskQueue : LockedTaskQueue
{
    private Runnable[] ring;
    private size_t head;
    private int count;
    private int capacity;

    /// An unbounded queue (capacity `int.max`).
    this()
    {
        this(int.max);
    }

    /// A queue holding at most `capacity` elements; `IllegalArgumentException` when it is not positive.
    this(int capacity)
    {
        if (capacity <= 0)
            throw new IllegalArgumentException;
        this.capacity = capacity;
    }

    protected override bool insertLocked(Runnable e)
    {
        if (count >= capacity)
            return false;
        if (count == ring.length)
            grow();
        ring[(head + count) % ring.length] = e;
        ++count;
        return true;
    }

    protected override Runnable takeLocked()
    {
        if (count == 0)
            return null;
        auto e = ring[head];
        ring[head] = null;
        head = (head + 1) % ring.length;
        --count;
        return e;
    }

    protected override Runnable peekLocked()
    {
        return count == 0 ? null : ring[head];
    }

    protected override Runnable[] snapshotLocked()
    {
        auto result = new Runnable[count];
        foreach (i; 0 .. count)
            result[i] = ring[(head + i) % ring.length];
        return result;
    }

    protected override bool removeLocked(Runnable e)
    {
        foreach (i; 0 .. count)
        {
            if (ring[(head + i) % ring.length]!is e)
                continue;
            foreach (j; i .. count - 1)
                ring[(head + j) % ring.length] = ring[(head + j + 1) % ring.length];
            ring[(head + count - 1) % ring.length] = null;
            --count;
            return true;
        }
        return false;
    }

    protected override void clearLocked()
    {
        ring[] = null;
        head = 0;
        count = 0;
    }

    protected override int sizeLocked()
    {
        return count;
    }

    protected override int remainingLocked()
    {
        return capacity - count;
    }

    private void grow()
    {
        auto larger = new Runnable[ring.length == 0 ? 16 : ring.length * 2];
        foreach (i; 0 .. count)
            larger[i] = ring[(head + i) % ring.length];
        ring = larger;
        head = 0;
    }
}

/// A zero-capacity hand-off: Java's `SynchronousQueue` contract for `newCachedThreadPool`. `offer` succeeds only
/// while more takers wait than elements are in flight to them, so a pool adds a thread instead of queueing.
package(flint.java.util.concurrent) final class HandoffTaskQueue : LockedTaskQueue
{
    // Elements handed to waiting takers and not yet picked up.
    private Runnable[] inFlight;
    private int takers;

    protected override bool insertLocked(Runnable e)
    {
        if (takers <= cast(int) inFlight.length)
            return false;
        inFlight ~= e;
        return true;
    }

    protected override Runnable takeLocked()
    {
        if (inFlight.length == 0)
            return null;
        auto e = inFlight[0];
        inFlight[0] = null;
        inFlight = inFlight[1 .. $];
        return e;
    }

    protected override Runnable peekLocked()
    {
        return null; // Java's SynchronousQueue never shows an element
    }

    protected override Runnable[] snapshotLocked()
    {
        return null;
    }

    protected override bool removeLocked(Runnable e)
    {
        return false;
    }

    protected override void clearLocked()
    {
    }

    protected override int sizeLocked()
    {
        return 0;
    }

    protected override int remainingLocked()
    {
        return 0;
    }

    protected override long headDelayLocked()
    {
        return inFlight.length == 0 ? long.max : 0;
    }

    protected override void takerArrivedLocked()
    {
        ++takers;
        notFull.signal();
    }

    protected override bool handedToTakerLocked()
    {
        // Every waiting taker, the caller included, may claim one element in flight.
        return cast(int) inFlight.length >= takers;
    }

    protected override void takerLeftLocked()
    {
        --takers;
        // A taker that timed out or was interrupted after an element was handed to it passes it on.
        if (inFlight.length != 0)
            notEmpty.signal();
    }

    override bool isEmpty()
    {
        return true;
    }
}

/// One entry of `DelayedTaskQueue`: the command and what the scheduler knows of it.
package(flint.java.util.concurrent) struct DelayedEntry
{
    Runnable command;
    long deadline;
    ulong sequence;
    bool periodic;
    bool delegate() @safe nothrow cancel;
    bool delegate() @safe nothrow cancelled;
}

/// A deadline-ordered queue: Java's `ScheduledThreadPoolExecutor.DelayedWorkQueue`. A taker waits until the head's
/// deadline; ties run in submission order. A plain `offer` of a `Delayed` uses its remaining delay, and any other
/// command is due at once.
package(flint.java.util.concurrent) final class DelayedTaskQueue : LockedTaskQueue
{
    private DelayedEntry[] entries;
    private ulong nextSequence;
    private bool removeCancelled;

    /// Insert a scheduled command (D-only, from the scheduler).
    void schedule(DelayedEntry entry)
    {
        lock.lock();
        scope (exit)
            lock.unlock();
        entry.sequence = nextSequence++;
        if (removeCancelled)
            purgeLocked();
        place(entry);
        notEmpty.signal();
    }

    /// Drop cancelled entries whenever an entry is scheduled (Java's `setRemoveOnCancelPolicy`, applied lazily).
    void setRemoveCancelled(bool value)
    {
        lock.lock();
        scope (exit)
            lock.unlock();
        removeCancelled = value;
    }

    /// Remove and cancel the entries `drop` selects (D-only, for the shutdown policies). Returns how many.
    int cancelWhere(scope bool delegate(ref const DelayedEntry) @safe drop)
    {
        lock.lock();
        scope (exit)
            lock.unlock();
        size_t kept;
        int removed;
        foreach (i; 0 .. entries.length)
        {
            if (drop(entries[i]))
            {
                if (entries[i].cancel !is null)
                    entries[i].cancel();
                ++removed;
                continue;
            }
            entries[kept++] = entries[i];
        }
        foreach (i; kept .. entries.length)
            entries[i] = DelayedEntry.init;
        entries = entries[0 .. kept];
        return removed;
    }

    /// Remove cancelled entries. Returns how many.
    int purge()
    {
        lock.lock();
        scope (exit)
            lock.unlock();
        return purgeLocked();
    }

    private int purgeLocked()
    {
        size_t kept;
        int removed;
        foreach (i; 0 .. entries.length)
        {
            if (entries[i].cancelled !is null && entries[i].cancelled())
            {
                ++removed;
                continue;
            }
            entries[kept++] = entries[i];
        }
        foreach (i; kept .. entries.length)
            entries[i] = DelayedEntry.init;
        entries = entries[0 .. kept];
        return removed;
    }

    private void place(DelayedEntry entry)
    {
        size_t index = entries.length;
        while (index > 0 && entries[index - 1].deadline > entry.deadline)
            --index;
        entries ~= entry;
        foreach_reverse (i; index + 1 .. entries.length)
            entries[i] = entries[i - 1];
        entries[index] = entry;
    }

    protected override bool insertLocked(Runnable e)
    {
        long deadline = monotonicNow();
        if (auto delayed = cast(Delayed) e)
        {
            const delay = delayed.getDelay(TimeUnit.NANOSECONDS);
            deadline = delay > 0 && deadline > long.max - delay ? long.max : deadline + (delay > 0 ? delay : 0);
        }
        DelayedEntry entry;
        entry.command = e;
        entry.deadline = deadline;
        entry.sequence = nextSequence++;
        place(entry);
        return true;
    }

    protected override Runnable takeLocked()
    {
        if (entries.length == 0)
            return null;
        auto e = entries[0].command;
        entries[0] = DelayedEntry.init;
        entries = entries[1 .. $];
        return e;
    }

    protected override Runnable peekLocked()
    {
        return entries.length == 0 ? null : entries[0].command;
    }

    protected override Runnable[] snapshotLocked()
    {
        auto result = new Runnable[entries.length];
        foreach (i, ref entry; entries)
            result[i] = entry.command;
        return result;
    }

    protected override bool removeLocked(Runnable e)
    {
        foreach (i; 0 .. entries.length)
        {
            if (entries[i].command !is e)
                continue;
            foreach (j; i + 1 .. entries.length)
                entries[j - 1] = entries[j];
            entries[$ - 1] = DelayedEntry.init;
            entries = entries[0 .. $ - 1];
            return true;
        }
        return false;
    }

    protected override void clearLocked()
    {
        entries[] = DelayedEntry.init;
        entries = null;
    }

    protected override int sizeLocked()
    {
        return cast(int) entries.length;
    }

    protected override int remainingLocked()
    {
        return int.max;
    }

    protected override long headDelayLocked()
    {
        if (entries.length == 0)
            return long.max;
        const left = entries[0].deadline - monotonicNow();
        return left > 0 ? left : 0;
    }
}
