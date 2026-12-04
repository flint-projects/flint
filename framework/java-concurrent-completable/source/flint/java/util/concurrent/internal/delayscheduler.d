// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
The delay scheduler under `CompletableFuture`'s `orTimeout`, `completeOnTimeout` and `delayedExecutor` (Java's
`CompletableFuture.Delayer`, a one-thread `ScheduledThreadPoolExecutor`).

One daemon thread, started on the first `delay`, runs each command once its delay has passed, in deadline order.
It waits on a park-lock condition with the earliest deadline, so it neither polls nor holds a thread before the
first use; a program that exits leaves it parked, as Java's daemon delay thread is. A cancelled task stays in the
queue until its deadline and is then dropped.
+/
module flint.java.util.concurrent.internal.delayscheduler;

import flint.conc.parker : Parker;
import flint.conc.parklock : monotonicNow, newCondition, newParkLock, ParkCondition, ParkLock;
import flint.conc.slot : ProcessSlot;
import flint.conc.word : ProcessWord;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.runnable : Runnable;
import flint.java.util.concurrent : TimeUnit, toNanos;
import flint.java.util.concurrent.locks.internal.parking : currentParker;

@safe:

/// A scheduled command: pending until it runs or is cancelled.
package(flint.java) final class DelayedTask
{
    private Runnable command;
    private long deadline;
    // 0 pending, 1 started, 2 cancelled.
    private shared ProcessWord state;

    private this(Runnable command, long deadline) nothrow @nogc
    {
        this.command = command;
        this.deadline = deadline;
    }

    /// Whether the command has started or was cancelled.
    bool isDone() nothrow @nogc
    {
        return state.get() != 0;
    }

    /// Cancel the command if it has not started; whether this call cancelled it.
    bool cancel() nothrow @nogc
    {
        return state.compareAndSet(0, 2);
    }
}

private shared ProcessSlot!Scheduler schedulerSlot;

/// Run `command` once `delayTime` of `unit` has passed, on the scheduler thread.
package(flint.java) DelayedTask delay(Runnable command, long delayTime, TimeUnit unit)
{
    if (command is null)
        throw new NullPointerException();
    const nanos = toNanos(unit, delayTime);
    const now = monotonicNow();
    const deadline = nanos <= 0 ? now : nanos > long.max - now ? long.max : now + nanos;
    auto task = new DelayedTask(command, deadline);
    scheduler().schedule(task);
    return task;
}

private Scheduler scheduler()
{
    auto existing = schedulerSlot.get();
    if (existing !is null)
        return existing;
    auto created = new Scheduler;
    auto winner = schedulerSlot.setIfAbsent(created);
    if (winner is created)
        created.start();
    return winner;
}

private final class Scheduler
{
    import flint.conc : Background;

    private ParkLock lock;
    private ParkCondition ready;
    private DelayedTask[] heap;
    private Parker self;
    private Background thread;
    private shared ProcessWord started;

    this() nothrow
    {
        lock = newParkLock();
        ready = newCondition(lock);
    }

    void start()
    {
        import flint.arena : Status;
        import flint.conc : startManagedBackground;
        import flint.conc.parker : asParker, newParker;

        self = asParker(newParker());
        if (startManagedBackground(&loop, thread).code != Status.ok)
            throw new imported!"flint.java.lang.illegalstateexception".IllegalStateException(
                    "unable to create the CompletableFuture delay scheduler thread");
        started.set(1);
    }

    void schedule(DelayedTask task)
    {
        auto caller = currentParker();
        lock.lock(caller, long.max, null);
        push(task);
        if (heap[0] is task)
            ready.signal(caller);
        lock.unlock(caller);
    }

    // The scheduler thread: run due commands, then wait for the earliest deadline or a new head.
    private void loop() nothrow
    {
        lock.lock(self, long.max, null);
        for (;;)
        {
            if (heap.length == 0)
            {
                ready.await(self, long.max, null);
                continue;
            }
            auto head = heap[0];
            if (head.deadline > monotonicNow())
            {
                ready.await(self, head.deadline, null);
                continue;
            }
            pop();
            if (!head.state.compareAndSet(0, 1))
                continue;
            lock.unlock(self);
            try
                head.command.run();
            catch (Exception)
            {
            }
            lock.lock(self, long.max, null);
        }
    }

    private void push(DelayedTask task) nothrow
    {
        size_t i = heap.length;
        heap ~= task;
        while (i > 0)
        {
            const parent = (i - 1) / 2;
            if (heap[parent].deadline <= heap[i].deadline)
                break;
            swap(i, parent);
            i = parent;
        }
    }

    private void pop() nothrow @nogc
    {
        heap[0] = heap[$ - 1];
        heap = heap[0 .. $ - 1];
        size_t i = 0;
        for (;;)
        {
            const left = 2 * i + 1, right = left + 1;
            size_t least = i;
            if (left < heap.length && heap[left].deadline < heap[least].deadline)
                least = left;
            if (right < heap.length && heap[right].deadline < heap[least].deadline)
                least = right;
            if (least == i)
                return;
            swap(i, least);
            i = least;
        }
    }

    private void swap(size_t a, size_t b) nothrow @nogc
    {
        auto t = heap[a];
        heap[a] = heap[b];
        heap[b] = t;
    }
}
