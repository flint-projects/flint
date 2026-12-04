/*
 * DO NOT ALTER OR REMOVE COPYRIGHT NOTICES OR THIS FILE HEADER.
 *
 * This code is free software; you can redistribute it and/or modify it
 * under the terms of the GNU General Public License version 2 only, as
 * published by the Free Software Foundation.  Oracle designates this
 * particular file as subject to the "Classpath" exception as provided
 * by Oracle in the LICENSE file that accompanied this code.
 *
 * This code is distributed in the hope that it will be useful, but WITHOUT
 * ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
 * FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
 * version 2 for more details (a copy is included in the LICENSE file that
 * accompanied this code).
 *
 * You should have received a copy of the GNU General Public License version
 * 2 along with this work; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301 USA.
 *
 * Please contact Oracle, 500 Oracle Parkway, Redwood Shores, CA 94065 USA
 * or visit www.oracle.com if you need additional information or have any
 * questions.
 */

/*
 * This file is available under and governed by the GNU General Public
 * License version 2 only, as published by the Free Software Foundation.
 * However, the following notice accompanied the original version of this
 * file:
 *
 * Written by Doug Lea with assistance from members of JCP JSR-166
 * Expert Group and released to the public domain, as explained at
 * http://creativecommons.org/publicdomain/zero/1.0/
 */
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/concurrent/
// Executors.java
// Modified by the Flint authors.

/// The Java type `java.util.concurrent.Executors`.
module flint.java.util.concurrent.executors;

import flint.java.util.concurrent.callable : Callable;
import flint.java.util.concurrent.executorservice : ExecutorService;
import flint.java.lang.runnable : Runnable;
import flint.java.util.concurrent.scheduledexecutorservice : ScheduledExecutorService;
import flint.java.util.concurrent.threadfactory : ThreadFactory;
import flint.engine.aot.any : Any;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.util.concurrent.Executors sha256:d74643d022ee594d795c555028be74a7a7051a893fc73bb70f4bd63d2c95c978
/// Factory and utility methods for `Executor`, `ExecutorService`, `ScheduledExecutorService`, `ThreadFactory`, and
/// `Callable` classes defined in this package. This class supports the following kinds of methods: Methods that create
/// and return an `ExecutorService` set up with commonly useful configuration settings. Methods that create and return a
/// `ScheduledExecutorService` set up with commonly useful configuration settings. Methods that create and return a
/// "wrapped" ExecutorService, that disables reconfiguration by making implementation-specific methods inaccessible.
/// Methods that create and return a `ThreadFactory` that sets newly created threads to a known state. Methods that
/// create and return a `Callable` out of other closure-like forms, so they can be used in execution methods requiring
/// `Callable`.
class Executors
{
    /// Creates a thread pool that reuses a fixed number of threads operating off a shared unbounded queue. At any
    /// point, at most `nThreads` threads will be active processing tasks. If additional tasks are submitted when all
    /// threads are active, they will wait in the queue until a thread is available. If any thread terminates due to a
    /// failure during execution prior to shutdown, a new one will take its place if needed to execute subsequent tasks.
    /// The threads in the pool will exist until it is explicitly `shutdown`.
    static ExecutorService newFixedThreadPool(int nThreads)
    {
        // port:body java.util.concurrent.Executors#newFixedThreadPool(int)
        import flint.java.util.concurrent.internal.poolqueues : LinkedTaskQueue;
        import flint.java.util.concurrent.threadpoolexecutor : ThreadPoolExecutor;
        import flint.java.util.concurrent : TimeUnit;

        return new ThreadPoolExecutor(nThreads, nThreads, 0L, TimeUnit.MILLISECONDS, new LinkedTaskQueue());
        // port:end-body
    }

    /// Creates a thread pool that reuses a fixed number of threads operating off a shared unbounded queue, using the
    /// provided ThreadFactory to create new threads when needed. At any point, at most `nThreads` threads will be
    /// active processing tasks. If additional tasks are submitted when all threads are active, they will wait in the
    /// queue until a thread is available. If any thread terminates due to a failure during execution prior to shutdown,
    /// a new one will take its place if needed to execute subsequent tasks. The threads in the pool will exist until it
    /// is explicitly `shutdown`.
    static ExecutorService newFixedThreadPool(int nThreads, ThreadFactory threadFactory)
    {
        // port:body java.util.concurrent.Executors#newFixedThreadPool(int,ThreadFactory)
        import flint.java.util.concurrent.internal.poolqueues : LinkedTaskQueue;
        import flint.java.util.concurrent.threadpoolexecutor : ThreadPoolExecutor;
        import flint.java.util.concurrent : TimeUnit;

        return new ThreadPoolExecutor(nThreads, nThreads, 0L, TimeUnit.MILLISECONDS,
                new LinkedTaskQueue(), threadFactory);
        // port:end-body
    }

    /// Creates an Executor that uses a single worker thread operating off an unbounded queue. (Note however that if
    /// this single thread terminates due to a failure during execution prior to shutdown, a new one will take its place
    /// if needed to execute subsequent tasks.) Tasks are guaranteed to execute sequentially, and no more than one task
    /// will be active at any given time. Unlike the otherwise equivalent `newFixedThreadPool(1)` the returned executor
    /// is guaranteed not to be reconfigurable to use additional threads.
    static ExecutorService newSingleThreadExecutor()
    {
        // port:body java.util.concurrent.Executors#newSingleThreadExecutor()
        return newSingleThreadExecutor(defaultThreadFactory());
        // port:end-body
    }

    /// Creates an Executor that uses a single worker thread operating off an unbounded queue, and uses the provided
    /// ThreadFactory to create a new thread when needed. Unlike the otherwise equivalent `newFixedThreadPool(1,
    /// threadFactory)` the returned executor is guaranteed not to be reconfigurable to use additional threads.
    static ExecutorService newSingleThreadExecutor(ThreadFactory threadFactory)
    {
        // port:body java.util.concurrent.Executors#newSingleThreadExecutor(ThreadFactory)
        import flint.java.util.concurrent.internal.delegatedexecutors : AutoShutdownDelegatedExecutorService;
        import flint.java.util.concurrent.internal.poolqueues : LinkedTaskQueue;
        import flint.java.util.concurrent.threadpoolexecutor : ThreadPoolExecutor;
        import flint.java.util.concurrent : TimeUnit;

        return new AutoShutdownDelegatedExecutorService(new ThreadPoolExecutor(1, 1, 0L,
                TimeUnit.MILLISECONDS, new LinkedTaskQueue(), threadFactory));
        // port:end-body
    }

    /// Creates a thread pool that creates new threads as needed, but will reuse previously constructed threads when
    /// they are available. These pools will typically improve the performance of programs that execute many short-lived
    /// asynchronous tasks. Calls to `execute` will reuse previously constructed threads if available. If no existing
    /// thread is available, a new thread will be created and added to the pool. Threads that have not been used for
    /// sixty seconds are terminated and removed from the cache. Thus, a pool that remains idle for long enough will not
    /// consume any resources. Note that pools with similar properties but different details (for example, timeout
    /// parameters) may be created using `ThreadPoolExecutor` constructors.
    static ExecutorService newCachedThreadPool()
    {
        // port:body java.util.concurrent.Executors#newCachedThreadPool()
        import flint.java.util.concurrent.internal.poolqueues : HandoffTaskQueue;
        import flint.java.util.concurrent.threadpoolexecutor : ThreadPoolExecutor;
        import flint.java.util.concurrent : TimeUnit;

        return new ThreadPoolExecutor(0, int.max, 60L, TimeUnit.SECONDS, new HandoffTaskQueue());
        // port:end-body
    }

    /// Creates a thread pool that creates new threads as needed, but will reuse previously constructed threads when
    /// they are available, and uses the provided ThreadFactory to create new threads when needed.
    static ExecutorService newCachedThreadPool(ThreadFactory threadFactory)
    {
        // port:body java.util.concurrent.Executors#newCachedThreadPool(ThreadFactory)
        import flint.java.util.concurrent.internal.poolqueues : HandoffTaskQueue;
        import flint.java.util.concurrent.threadpoolexecutor : ThreadPoolExecutor;
        import flint.java.util.concurrent : TimeUnit;

        return new ThreadPoolExecutor(0, int.max, 60L, TimeUnit.SECONDS, new HandoffTaskQueue(), threadFactory);
        // port:end-body
    }

    /// Creates a single-threaded executor that can schedule commands to run after a given delay, or to execute
    /// periodically. (Note however that if this single thread terminates due to a failure during execution prior to
    /// shutdown, a new one will take its place if needed to execute subsequent tasks.) Tasks are guaranteed to execute
    /// sequentially, and no more than one task will be active at any given time. Unlike the otherwise equivalent
    /// `newScheduledThreadPool(1)` the returned executor is guaranteed not to be reconfigurable to use additional
    /// threads.
    static ScheduledExecutorService newSingleThreadScheduledExecutor()
    {
        // port:body java.util.concurrent.Executors#newSingleThreadScheduledExecutor()
        import flint.java.util.concurrent.internal.delegatedexecutors : DelegatedScheduledExecutorService;
        import flint.java.util.concurrent.scheduledthreadpoolexecutor : ScheduledThreadPoolExecutor;

        return new DelegatedScheduledExecutorService(new ScheduledThreadPoolExecutor(1));
        // port:end-body
    }

    /// Creates a single-threaded executor that can schedule commands to run after a given delay, or to execute
    /// periodically. (Note however that if this single thread terminates due to a failure during execution prior to
    /// shutdown, a new one will take its place if needed to execute subsequent tasks.) Tasks are guaranteed to execute
    /// sequentially, and no more than one task will be active at any given time. Unlike the otherwise equivalent
    /// `newScheduledThreadPool(1, threadFactory)` the returned executor is guaranteed not to be reconfigurable to use
    /// additional threads.
    static ScheduledExecutorService newSingleThreadScheduledExecutor(ThreadFactory threadFactory)
    {
        // port:body java.util.concurrent.Executors#newSingleThreadScheduledExecutor(ThreadFactory)
        import flint.java.util.concurrent.internal.delegatedexecutors : DelegatedScheduledExecutorService;
        import flint.java.util.concurrent.scheduledthreadpoolexecutor : ScheduledThreadPoolExecutor;

        return new DelegatedScheduledExecutorService(new ScheduledThreadPoolExecutor(1, threadFactory));
        // port:end-body
    }

    /// Creates a thread pool that can schedule commands to run after a given delay, or to execute periodically.
    static ScheduledExecutorService newScheduledThreadPool(int corePoolSize)
    {
        // port:body java.util.concurrent.Executors#newScheduledThreadPool(int)
        import flint.java.util.concurrent.scheduledthreadpoolexecutor : ScheduledThreadPoolExecutor;

        return new ScheduledThreadPoolExecutor(corePoolSize);
        // port:end-body
    }

    /// Creates a thread pool that can schedule commands to run after a given delay, or to execute periodically.
    static ScheduledExecutorService newScheduledThreadPool(int corePoolSize, ThreadFactory threadFactory)
    {
        // port:body java.util.concurrent.Executors#newScheduledThreadPool(int,ThreadFactory)
        import flint.java.util.concurrent.scheduledthreadpoolexecutor : ScheduledThreadPoolExecutor;

        return new ScheduledThreadPoolExecutor(corePoolSize, threadFactory);
        // port:end-body
    }

    /// Returns an object that delegates all defined `ExecutorService` methods to the given executor, but not any other
    /// methods that might otherwise be accessible using casts. This provides a way to safely "freeze" configuration and
    /// disallow tuning of a given concrete implementation.
    static ExecutorService unconfigurableExecutorService(ExecutorService executor)
    {
        // port:body java.util.concurrent.Executors#unconfigurableExecutorService(ExecutorService)
        import flint.java.util.concurrent.internal.delegatedexecutors : DelegatedExecutorService;

        return new DelegatedExecutorService(executor);
        // port:end-body
    }

    /// Returns an object that delegates all defined `ScheduledExecutorService` methods to the given executor, but not
    /// any other methods that might otherwise be accessible using casts. This provides a way to safely "freeze"
    /// configuration and disallow tuning of a given concrete implementation.
    static ScheduledExecutorService unconfigurableScheduledExecutorService(ScheduledExecutorService executor)
    {
        // port:body java.util.concurrent.Executors#unconfigurableScheduledExecutorService(ScheduledExecutorService)
        import flint.java.util.concurrent.internal.delegatedexecutors : DelegatedScheduledExecutorService;

        return new DelegatedScheduledExecutorService(executor);
        // port:end-body
    }

    /// Returns a default thread factory used to create new threads. This factory creates all new threads used by an
    /// Executor in the same `ThreadGroup`. If there is a `java.lang.SecurityManager`, it uses the group of
    /// `System.getSecurityManager`, else the group of the thread invoking this `defaultThreadFactory` method. Each new
    /// thread is created as a non-daemon thread with priority set to the smaller of `Thread.NORM_PRIORITY` and the
    /// maximum priority permitted in the thread group. New threads have names accessible via `Thread.getName` of
    /// pool-N-thread-M, where N is the sequence number of this factory, and M is the sequence number of the thread
    /// created by this factory.
    static ThreadFactory defaultThreadFactory()
    {
        // port:body java.util.concurrent.Executors#defaultThreadFactory()
        import flint.java.util.concurrent.internal.delegatedexecutors : DefaultThreadFactory;

        return new DefaultThreadFactory();
        // port:end-body
    }

    /// Returns a thread factory used to create new threads that have the same permissions as the current thread. This
    /// factory creates threads with the same settings as `Executors.defaultThreadFactory`, additionally setting the
    /// AccessControlContext and contextClassLoader of new threads to be the same as the thread invoking this
    /// `privilegedThreadFactory` method. A new `privilegedThreadFactory` can be created within an
    /// `AccessController.doPrivileged` action setting the current thread's access control context to create threads
    /// with the selected permission settings holding within that action. Note that while tasks running within such
    /// threads will have the same access control and class loader settings as the current thread, they need not have
    /// the same `java.lang.ThreadLocal` or `java.lang.InheritableThreadLocal` values. If necessary, particular values
    /// of thread locals can be set or reset before any task runs in `ThreadPoolExecutor` subclasses using `Runnable)`.
    /// Also, if it is necessary to initialize worker threads to have the same InheritableThreadLocal settings as some
    /// other designated thread, you can create a custom ThreadFactory in which that thread waits for and services
    /// requests to create others that will inherit its values.
    deprecated("since 17") static ThreadFactory privilegedThreadFactory()
    {
        // port:body java.util.concurrent.Executors#privilegedThreadFactory()
        import flint.java.util.concurrent.internal.delegatedexecutors : DefaultThreadFactory;

        // Without a SecurityManager or class loaders there is no access-control context or context class loader to
        // capture: Java's PrivilegedThreadFactory then makes the same threads as the default factory.
        return new DefaultThreadFactory();
        // port:end-body
    }

    /// Returns a `Callable` object that, when called, runs the given task and returns the given result. This can be
    /// useful when applying methods requiring a `Callable` to an otherwise resultless action.
    static Callable!T callable(T)(Runnable task, T result)
    {
        // port:body java.util.concurrent.Executors#callable(Runnable,T)
        import flint.java.util.concurrent.internal.delegatedexecutors : RunnableAdapter;

        return new RunnableAdapter!T(task, result);
        // port:end-body
    }

    /// Returns a `Callable` object that, when called, runs the given task and returns `null`.
    static Callable!Any callable(Runnable task)
    {
        // port:body java.util.concurrent.Executors#callable(Runnable)
        import flint.java.util.concurrent.internal.delegatedexecutors : RunnableAdapter;

        return new RunnableAdapter!Any(task, Any.init);
        // port:end-body
    }

    /// Returns a `Callable` object that will, when called, execute the given `callable` under the current access
    /// control context. This method should normally be invoked within an `AccessController.doPrivileged` action to
    /// create callables that will, if possible, execute under the selected permission settings holding within that
    /// action; or if not possible, throw an associated `AccessControlException`.
    deprecated("since 17") static Callable!T privilegedCallable(T)(Callable!T callable)
    {
        // port:body java.util.concurrent.Executors#privilegedCallable(Callable)
        import flint.java.lang.nullpointerexception : NullPointerException;

        // Without a SecurityManager the access-control context Java captures grants everything, so the call runs as is.
        if (callable is null)
            throw new NullPointerException;
        return callable;
        // port:end-body
    }

    /// Returns a `Callable` object that will, when called, execute the given `callable` under the current access
    /// control context, with the current context class loader as the context class loader. This method should normally
    /// be invoked within an `AccessController.doPrivileged` action to create callables that will, if possible, execute
    /// under the selected permission settings holding within that action; or if not possible, throw an associated
    /// `AccessControlException`.
    deprecated("since 17") static Callable!T privilegedCallableUsingCurrentClassLoader(T)(Callable!T callable)
    {
        // port:body java.util.concurrent.Executors#privilegedCallableUsingCurrentClassLoader(Callable)
        import flint.java.lang.nullpointerexception : NullPointerException;

        // Without a SecurityManager the access-control context Java captures grants everything, so the call runs as is.
        if (callable is null)
            throw new NullPointerException;
        return callable;
        // port:end-body
    }

    /// Cannot instantiate.
    private this()
    {
    }

    // port:pending java.util.concurrent.Executors#callable(PrivilegedAction): type java.security.PrivilegedAction is excluded (jvm-platform)

    // port:pending java.util.concurrent.Executors#callable(PrivilegedExceptionAction): type java.security.PrivilegedExceptionAction is excluded (jvm-platform)

    // port:pending java.util.concurrent.Executors#newThreadPerTaskExecutor(ThreadFactory): the body is not written yet (--strip-pending)

    // port:pending java.util.concurrent.Executors#newVirtualThreadPerTaskExecutor(): the body is not written yet (--strip-pending)

    // port:pending java.util.concurrent.Executors#newWorkStealingPool(): the body is not written yet (--strip-pending)

    // port:pending java.util.concurrent.Executors#newWorkStealingPool(int): the body is not written yet (--strip-pending)

    // port:pending java.util.concurrent.Executors.AutoShutdownDelegatedExecutorService: a nested class (R13)

    // port:pending java.util.concurrent.Executors.DefaultThreadFactory: a nested class (R13)

    // port:pending java.util.concurrent.Executors.DelegatedExecutorService: a nested class (R13)

    // port:pending java.util.concurrent.Executors.DelegatedScheduledExecutorService: a nested class (R13)

    // port:pending java.util.concurrent.Executors.PrivilegedCallable: a nested class (R13)

    // port:pending java.util.concurrent.Executors.PrivilegedCallableUsingCurrentClassLoader: a nested class (R13)

    // port:pending java.util.concurrent.Executors.PrivilegedThreadFactory: a nested class (R13)

    // port:pending java.util.concurrent.Executors.RunnableAdapter: a nested class (R13)
}

@("port:oracle java.util.concurrent.Executors#newCachedThreadPool(ThreadFactory)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!NullPointerException(collectException(Executors.newCachedThreadPool(cast(ThreadFactory) null))));
}

@("port:oracle java.util.concurrent.Executors#newFixedThreadPool(int,ThreadFactory)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(Executors.newFixedThreadPool(0, cast(ThreadFactory) null))));
    assert(threw!NullPointerException(collectException(Executors.newFixedThreadPool(1, cast(ThreadFactory) null))));
    {
        auto thrown = collectException(Executors.newFixedThreadPool((-1), cast(ThreadFactory) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!NullPointerException(collectException(Executors.newFixedThreadPool(2, cast(ThreadFactory) null))));
    assert(threw!NullPointerException(collectException(Executors.newFixedThreadPool(3, cast(ThreadFactory) null))));
    assert(threw!NullPointerException(collectException(Executors.newFixedThreadPool(7, cast(ThreadFactory) null))));
    assert(threw!NullPointerException(collectException(Executors.newFixedThreadPool(10, cast(ThreadFactory) null))));
    assert(threw!NullPointerException(collectException(Executors.newFixedThreadPool(31, cast(ThreadFactory) null))));
    assert(threw!NullPointerException(collectException(Executors.newFixedThreadPool(32, cast(ThreadFactory) null))));
    assert(threw!NullPointerException(collectException(Executors.newFixedThreadPool(63, cast(ThreadFactory) null))));
    assert(threw!NullPointerException(collectException(Executors.newFixedThreadPool(64, cast(ThreadFactory) null))));
    assert(threw!NullPointerException(collectException(Executors.newFixedThreadPool(100, cast(ThreadFactory) null))));
    {
        auto thrown = collectException(Executors.newFixedThreadPool((-100), cast(ThreadFactory) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!NullPointerException(collectException(Executors.newFixedThreadPool(255, cast(ThreadFactory) null))));
    assert(threw!NullPointerException(collectException(Executors.newFixedThreadPool(256, cast(ThreadFactory) null))));
    assert(threw!NullPointerException(collectException(Executors.newFixedThreadPool(1000, cast(ThreadFactory) null))));
    {
        auto thrown = collectException(Executors.newFixedThreadPool(65_535, cast(ThreadFactory) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(Executors.newFixedThreadPool(65_536, cast(ThreadFactory) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(Executors.newFixedThreadPool(2_147_483_647, cast(ThreadFactory) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(Executors.newFixedThreadPool(int.min, cast(ThreadFactory) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(Executors.newFixedThreadPool(2_147_483_646, cast(ThreadFactory) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(Executors.newFixedThreadPool((-2_147_483_647), cast(ThreadFactory) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(Executors.newFixedThreadPool(305_419_896, cast(ThreadFactory) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(Executors.newFixedThreadPool((-305_419_896), cast(ThreadFactory) null));
        assert(threw!IllegalArgumentException(thrown));
    }
}

@("port:oracle java.util.concurrent.Executors#newScheduledThreadPool(int,ThreadFactory)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!NullPointerException(collectException(Executors.newScheduledThreadPool(0, cast(ThreadFactory) null))));
    assert(threw!NullPointerException(collectException(Executors.newScheduledThreadPool(1, cast(ThreadFactory) null))));
    {
        auto thrown = collectException(Executors.newScheduledThreadPool((-1), cast(ThreadFactory) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!NullPointerException(collectException(Executors.newScheduledThreadPool(2, cast(ThreadFactory) null))));
    assert(threw!NullPointerException(collectException(Executors.newScheduledThreadPool(3, cast(ThreadFactory) null))));
    assert(threw!NullPointerException(collectException(Executors.newScheduledThreadPool(7, cast(ThreadFactory) null))));
    {
        auto thrown = collectException(Executors.newScheduledThreadPool(10, cast(ThreadFactory) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(Executors.newScheduledThreadPool(31, cast(ThreadFactory) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(Executors.newScheduledThreadPool(32, cast(ThreadFactory) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(Executors.newScheduledThreadPool(63, cast(ThreadFactory) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(Executors.newScheduledThreadPool(64, cast(ThreadFactory) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(Executors.newScheduledThreadPool(100, cast(ThreadFactory) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(Executors.newScheduledThreadPool((-100), cast(ThreadFactory) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(Executors.newScheduledThreadPool(255, cast(ThreadFactory) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(Executors.newScheduledThreadPool(256, cast(ThreadFactory) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(Executors.newScheduledThreadPool(1000, cast(ThreadFactory) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(Executors.newScheduledThreadPool(65_535, cast(ThreadFactory) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(Executors.newScheduledThreadPool(65_536, cast(ThreadFactory) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(Executors.newScheduledThreadPool(2_147_483_647, cast(ThreadFactory) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(Executors.newScheduledThreadPool(int.min, cast(ThreadFactory) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(Executors.newScheduledThreadPool(2_147_483_646, cast(ThreadFactory) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(Executors.newScheduledThreadPool((-2_147_483_647), cast(ThreadFactory) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException(Executors.newScheduledThreadPool(305_419_896, cast(ThreadFactory) null));
        assert(threw!NullPointerException(thrown));
    }
    {
        auto thrown = collectException(Executors.newScheduledThreadPool((-305_419_896), cast(ThreadFactory) null));
        assert(threw!IllegalArgumentException(thrown));
    }
}

@("port:oracle java.util.concurrent.Executors#newSingleThreadExecutor(ThreadFactory)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!NullPointerException(collectException(Executors.newSingleThreadExecutor(cast(ThreadFactory) null))));
}

@("port:oracle java.util.concurrent.Executors#newSingleThreadScheduledExecutor(ThreadFactory)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(Executors.newSingleThreadScheduledExecutor(cast(ThreadFactory) null));
        assert(threw!NullPointerException(thrown));
    }
}

@("port:oracle java.util.concurrent.Executors#unconfigurableExecutorService(ExecutorService)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(Executors.unconfigurableExecutorService(cast(ExecutorService) null));
        assert(threw!NullPointerException(thrown));
    }
}

@("port:oracle java.util.concurrent.Executors#unconfigurableScheduledExecutorService(ScheduledExecutorService)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(
                Executors.unconfigurableScheduledExecutorService(cast(ScheduledExecutorService) null));
        assert(threw!NullPointerException(thrown));
    }
}
// port:end
