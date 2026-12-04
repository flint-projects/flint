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
// AbstractExecutorService.java
// Modified by the Flint authors.

/// The Java type `java.util.concurrent.AbstractExecutorService`.
module flint.java.util.concurrent.abstractexecutorservice;

import flint.java.util.arraylist : ArrayList;
import flint.jdk.java.util.concurrent.callable : Callable;
import flint.java.util.concurrent.executorservice : ExecutorService;
import flint.java.util.concurrent.future : Future;
import flint.java.lang.runnable : Runnable;
import flint.java.util.collection : Collection;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.util.concurrent.AbstractExecutorService sha256:d8d791cd0e297fc9e1caa952f0e4b74396f3aa81b6be322dc2bed75cbd7989dd
/// Provides default implementations of `ExecutorService` execution methods. This class implements the `submit`,
/// `invokeAny` and `invokeAll` methods using a `RunnableFuture` returned by `newTaskFor`, which defaults to the
/// `FutureTask` class provided in this package. For example, the implementation of `submit(Runnable)` creates an
/// associated `RunnableFuture` that is executed and returned. Subclasses may override the `newTaskFor` methods to
/// return `RunnableFuture` implementations other than `FutureTask`. Extension example. Here is a sketch of a class that
/// customizes `ThreadPoolExecutor` to use a `CustomTask` class instead of the default `FutureTask`: `public class
/// CustomThreadPoolExecutor extends ThreadPoolExecutor { static class CustomTask<V> implements RunnableFuture<V> { ...`
/// protected <V> RunnableFuture<V> newTaskFor(Callable<V> c) { return new CustomTask<V>(c); } protected <V>
/// RunnableFuture<V> newTaskFor(Runnable r, V v) { return new CustomTask<V>(r, v); } // ... add constructors, etc. }}
abstract class AbstractExecutorService : ExecutorService
{
    Future!Object submit(Runnable task)
    {
        // port:body java.util.concurrent.AbstractExecutorService#submit(Runnable)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.util.concurrent.futuretask : FutureTask;

        if (task is null)
            throw new NullPointerException;
        auto ftask = new FutureTask!Object(task, null);
        execute(ftask);
        return ftask;
        // port:end-body
    }

    /// the main mechanics of invokeAny.
    private T doInvokeAny(T)(Collection!(Callable!T) tasks, bool timed, long nanos)
    {
        // port:body java.util.concurrent.AbstractExecutorService#doInvokeAny(Collection,boolean,long)
        import flint.java.util.concurrent.executorservice : invokeAnyImpl;

        return invokeAnyImpl(this, tasks, timed, nanos);
        // port:end-body
    }

    private static void cancelAll(T)(ArrayList!(Future!T) futures)
    {
        // port:body java.util.concurrent.AbstractExecutorService#cancelAll(ArrayList)
        cancelAll(futures, 0);
        // port:end-body
    }

    /// Cancels all futures with index at least j.
    private static void cancelAll(T)(ArrayList!(Future!T) futures, int j)
    {
        // port:body java.util.concurrent.AbstractExecutorService#cancelAll(ArrayList,int)
        for (const size = futures.size(); j < size; j++)
            futures.get(j).cancel(true);
        // port:end-body
    }

    // port:pending java.util.concurrent.AbstractExecutorService#invokeAll(Collection): a generic virtual method (R27: D templates are not virtual)

    // port:pending java.util.concurrent.AbstractExecutorService#invokeAll(Collection,long,TimeUnit): a generic virtual method (R27: D templates are not virtual)

    // port:pending java.util.concurrent.AbstractExecutorService#invokeAny(Collection): a generic virtual method (R27: D templates are not virtual)

    // port:pending java.util.concurrent.AbstractExecutorService#invokeAny(Collection,long,TimeUnit): a generic virtual method (R27: D templates are not virtual)

    // port:pending java.util.concurrent.AbstractExecutorService#newTaskFor(Callable): a generic virtual method (R27: D templates are not virtual)

    // port:pending java.util.concurrent.AbstractExecutorService#newTaskFor(Runnable,T): a generic virtual method (R27: D templates are not virtual)

    // port:pending java.util.concurrent.AbstractExecutorService#submit(Callable): a generic virtual method (R27: D templates are not virtual)

    // port:pending java.util.concurrent.AbstractExecutorService#submit(Runnable,T): a generic virtual method (R27: D templates are not virtual)
}
// port:end
