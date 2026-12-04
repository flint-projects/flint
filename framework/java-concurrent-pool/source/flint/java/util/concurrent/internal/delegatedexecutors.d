// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
`Executors`' private nested classes (package-internal): `DefaultThreadFactory`, `RunnableAdapter` and the
`Delegated*` wrappers that expose only an executor's `ExecutorService` or `ScheduledExecutorService` methods.

The porter leaves Java's nested classes pending (R13), so `Executors`' bodies construct these. The wrappers forward
every abstract method; `submit`, `invokeAll`, `invokeAny` and the `schedule` forms are the interfaces' own templates,
which reach the wrapped executor through `execute` and the scheduling hooks.
+/
module flint.java.util.concurrent.internal.delegatedexecutors;

import flint.conc.word : ProcessWord;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.runnable : Runnable;
import flint.java.lang.thread : Thread;
import flint.java.util.list : List;
import flint.java.util.concurrent : TimeUnit;
import flint.jdk.java.util.concurrent.callable : Callable;
import flint.java.util.concurrent.executorservice : ExecutorService;
import flint.java.util.concurrent.internal.periodictask : PeriodicControl;
import flint.java.util.concurrent.scheduledexecutorservice : ScheduledExecutorService;
import flint.java.util.concurrent.threadfactory : ThreadFactory;

@safe:

// Java's DefaultThreadFactory.poolNumber: the process-wide count of default factories.
private shared ProcessWord poolNumber;

/// Java's `Executors.DefaultThreadFactory`: non-daemon threads named `pool-N-thread-M`.
package(flint.java.util.concurrent) final class DefaultThreadFactory : ThreadFactory
{
    private string namePrefix;
    private shared ProcessWord threadNumber;

    this()
    {
        namePrefix = "pool-" ~ decimal(getAndIncrement(poolNumber) + 1) ~ "-thread-";
        threadNumber.set(1);
    }

    override Thread newThread(Runnable r)
    {
        return new Thread(r, namePrefix ~ decimal(getAndIncrement(threadNumber)));
    }
}

/// Java's `Executors.RunnableAdapter`: a `Callable` that runs `task` and returns `result`.
package(flint.java.util.concurrent) final class RunnableAdapter(T) : Callable!T
{
    private Runnable task;
    private T result;

    this(Runnable task, T result)
    {
        if (task is null)
            throw new NullPointerException;
        this.task = task;
        this.result = result;
    }

    override T call()
    {
        task.run();
        return result;
    }
}

/// Java's `Executors.DelegatedExecutorService`: only the `ExecutorService` methods of `e`.
package(flint.java.util.concurrent) class DelegatedExecutorService : ExecutorService
{
    private ExecutorService e;

    this(ExecutorService executor)
    {
        if (executor is null)
            throw new NullPointerException;
        e = executor;
    }

    override void execute(Runnable command)
    {
        e.execute(command);
    }

    override void shutdown()
    {
        e.shutdown();
    }

    override List!Runnable shutdownNow()
    {
        return e.shutdownNow();
    }

    override void close()
    {
        e.close();
    }

    override bool isShutdown()
    {
        return e.isShutdown();
    }

    override bool isTerminated()
    {
        return e.isTerminated();
    }

    override bool awaitTermination(long timeout, TimeUnit unit)
    {
        return e.awaitTermination(timeout, unit);
    }
}

/// Java's `Executors.AutoShutdownDelegatedExecutorService`. Java registers a `Cleaner` that shuts the executor
/// down once the wrapper is unreachable; a D GC finalizer may not lock or allocate, so this port does not, and the
/// owner shuts the executor down (or closes it) as Java's documentation asks.
package(flint.java.util.concurrent) final class AutoShutdownDelegatedExecutorService : DelegatedExecutorService
{
    this(ExecutorService executor)
    {
        super(executor);
    }
}

/// Java's `Executors.DelegatedScheduledExecutorService`: only the `ScheduledExecutorService` methods of `e`.
package(flint.java.util.concurrent) final class DelegatedScheduledExecutorService : DelegatedExecutorService,
    ScheduledExecutorService
{
    private ScheduledExecutorService e;

    this(ScheduledExecutorService executor)
    {
        super(executor);
        e = executor;
    }

    override void enqueueScheduled(Runnable command, long deadlineNanos,
            bool delegate() @safe nothrow cancel, bool delegate() @safe nothrow cancelled)
    {
        e.enqueueScheduled(command, deadlineNanos, cancel, cancelled);
    }

    override void enqueuePeriodic(PeriodicControl task, long initialNanos, long periodNanos,
            bool fixedRate, bool delegate() @safe nothrow cancel, bool delegate() @safe nothrow stopped)
    {
        e.enqueuePeriodic(task, initialNanos, periodNanos, fixedRate, cancel, stopped);
    }
}

private long getAndIncrement(ref shared ProcessWord word) nothrow @nogc
{
    for (;;)
    {
        const current = word.get();
        if (word.compareAndSet(current, current + 1))
            return current;
    }
}

private string decimal(long value) pure nothrow
{
    char[20] digits;
    size_t start = digits.length;
    ulong rest = value < 0 ? 0 : cast(ulong) value;
    do
    {
        digits[--start] = cast(char)('0' + rest % 10);
        rest /= 10;
    }
    while (rest);
    return digits[start .. $].idup;
}
