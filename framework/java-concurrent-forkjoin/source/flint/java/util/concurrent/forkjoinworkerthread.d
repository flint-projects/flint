// Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/concurrent/ForkJoinWorkerThread.java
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
// Modified by the Flint authors: a worker is started by its pool as a daemon native thread that runs under the
// worker's `Thread` identity (D-JDK-18); there are no thread groups, context class loaders or innocuous workers.
/++
Java's `ForkJoinWorkerThread`: a thread managed by a `ForkJoinPool`, which runs the tasks of its own work queue and
steals from the others.
+/
module flint.java.util.concurrent.forkjoinworkerthread;

import flint.java.lang.thread : Thread;
import flint.java.util.concurrent.forkjoinpool : ForkJoinPool;
import flint.java.util.concurrent.internal.workqueue : WorkQueue;

@safe:

/// A thread of a `ForkJoinPool`; subclass it, with a `ForkJoinWorkerThreadFactory`, to add start-up and
/// termination hooks.
class ForkJoinWorkerThread : Thread
{
    package(flint.java) ForkJoinPool pool;
    package(flint.java) WorkQueue workQueue;

    /// A worker of `pool`.
    protected this(ForkJoinPool pool)
    {
        super();
        if (pool is null)
            throw new imported!"flint.java.lang.nullpointerexception".NullPointerException();
        this.pool = pool;
        setName(pool.nextWorkerThreadName());
        auto handler = pool.getUncaughtExceptionHandler();
        if (handler !is null)
            setUncaughtExceptionHandler(handler);
        workQueue = new WorkQueue(this, pool.getAsyncMode());
    }

    /// The pool this thread works in.
    ForkJoinPool getPool() nothrow @nogc
    {
        return pool;
    }

    /// This worker's index in its pool, from 0 up to the number of workers the pool has had.
    int getPoolIndex() nothrow @nogc
    {
        return workQueue.poolIndex;
    }

    /// An estimate of the number of tasks in this worker's queue.
    int getQueuedTaskCount() nothrow @nogc
    {
        return workQueue.queueSize();
    }

    /// Called once the worker is registered, before it runs any task. Does nothing by default.
    protected void onStart()
    {
    }

    /// Called as the worker stops, with the exception that ended it (or null). Does nothing by default.
    protected void onTermination(Throwable exception)
    {
    }

    /// Run the worker's loop: register, `onStart`, run tasks until the pool stops, `onTermination`, deregister.
    override void run()
    {
        Throwable exception = null;
        auto p = pool;
        auto w = workQueue;
        if (p is null || w is null)
            return;
        try
        {
            p.registerWorker(w);
            onStart();
            p.runWorker(w);
        }
        catch (Exception ex)
            exception = ex;
        try
            onTermination(exception);
        catch (Exception ex)
        {
            if (exception is null)
                exception = ex;
        }
        p.deregisterWorker(this, exception);
    }
}

// Java's `DefaultForkJoinWorkerThreadFactory`: a plain worker.
package(flint.java) final class DefaultForkJoinWorkerThreadFactory : ForkJoinPool.ForkJoinWorkerThreadFactory
{
    ForkJoinWorkerThread newThread(ForkJoinPool pool)
    {
        return new ForkJoinWorkerThread(pool);
    }
}
