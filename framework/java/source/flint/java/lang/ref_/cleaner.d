/*
 * Copyright (c) 2015, 2023, Oracle and/or its affiliates. All rights reserved.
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

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/lang/ref/Cleaner.java,
// src/java.base/share/classes/jdk/internal/ref/CleanerImpl.java and PhantomCleanable.java
// Modified by the Flint authors: the cleaner thread is a Flint daemon Thread; the cleanable list is null-terminated
// instead of a sentinel ring; no ThreadFactory overload, InnocuousThread or SecurityManager.
module flint.java.lang.ref_.cleaner;

import flint.java.lang.ref_.phantomreference : PhantomReference;
import flint.java.lang.ref_.referencequeue : ReferenceQueue;
import flint.java.lang.runnable : Runnable;

@safe:

/++
Java's `Cleaner`: runs a cleaning action once the object it was registered for becomes phantom reachable, on a
daemon thread of the cleaner's own, unless the program ran it first through `Cleanable.clean`. Over the `gc.weak`
engine (`flint.engine.aot.weak`): the collector queues an object's phantom reference during the collection that
finalizes the object, and the cleaner thread takes it off the queue.

The cleaner thread is a Flint daemon `Thread`: it never holds the process open. It waits on the queue as
`ReferenceQueue.remove` does (polling in 1 to 10 ms steps), and ends once the `Cleaner` itself has become phantom
reachable and every registered action has run or been cleaned. `create(ThreadFactory)` is not declared.

`create` and `register` are `()` templates over template internals, so `flint:java` itself instantiates none of
them and only programs that make a cleaner link it, its thread and the daemon-thread engine.
+/
final class Cleaner
{
    // The CleanerState!() its registrations and thread share, erased so this class instantiates no template.
    private Object state_;

    private this() pure nothrow @nogc
    {
    }

    /++
    A new cleaner with its own daemon thread, which runs until the cleaner becomes phantom reachable and its cleaning
    actions have run. Throws `IllegalStateException` when the thread cannot be started.
    +/
    static Cleaner create()()
    {
        import flint.java.lang.thread : Thread;

        auto cleaner = new Cleaner;
        auto state = new CleanerState!();
        cleaner.state_ = state;
        // The cleaner's own entry keeps the list non-empty until the cleaner is unreachable.
        new PhantomCleanableRef!()(cleaner, state, null);
        auto thread = new Thread(new CleanerTask!()(state));
        thread.setDaemon(true);
        thread.start();
        return cleaner;
    }

    /++
    Run `action` once `obj` becomes phantom reachable. The action must not refer to `obj`, or `obj` never becomes
    phantom reachable. Throws `NullPointerException` for a null `obj` ("obj") or `action` ("action").
    +/
    Cleanable register()(Object obj, Runnable action)
    {
        if (obj is null)
            throwNullPointer!()("obj");
        if (action is null)
            throwNullPointer!()("action");
        return new PhantomCleanableRef!()(obj, cast(CleanerState!()) state_, action);
    }

    /// A registration: an object, its cleaning action and its cleaner. Java's `Cleaner.Cleanable`.
    interface Cleanable
    {
        /// Unregister and run the action, at most once over the program and the cleaner thread.
        void clean();
    }
}

// CleanerImpl's state, shared by the cleaner, its registrations and its thread: the queue the collector puts the
// registrations on, and the list that keeps every pending registration reachable.
private final class CleanerState()
{
    ReferenceQueue!Object queue;
    PhantomCleanableRef!() first;

    this()
    {
        queue = new ReferenceQueue!Object;
    }

    void insert(PhantomCleanableRef!() node)
    {
        synchronized (this)
        {
            node.next = first;
            if (first !is null)
                first.prev = node;
            first = node;
            node.listed = true;
        }
    }

    bool remove(PhantomCleanableRef!() node)
    {
        synchronized (this)
        {
            if (!node.listed)
                return false;
            if (node.prev !is null)
                node.prev.next = node.next;
            else
                first = node.next;
            if (node.next !is null)
                node.next.prev = node.prev;
            node.prev = null;
            node.next = null;
            node.listed = false;
            return true;
        }
    }

    bool isListEmpty()
    {
        synchronized (this)
            return first is null;
    }
}

// CleanerImpl.run: clean what the collector queues, until the list is empty.
private final class CleanerTask() : Runnable
{
    private CleanerState!() state_;

    this(CleanerState!() state) pure nothrow @nogc
    {
        state_ = state;
    }

    void run()
    {
        while (!state_.isListEmpty())
        {
            try
            {
                auto reference = state_.queue.remove(60 * 1000L);
                if (auto cleanable = cast(PhantomCleanableRef!()) reference)
                    cleanable.clean();
            }
            catch (Exception)
            {
                // Ignore what a cleaning action throws, and an interrupt of the cleaner thread, as Java does.
            }
        }
    }
}

// CleanerImpl.PhantomCleanableRef over PhantomCleanable: a phantom reference to the object, listed until it is
// cleaned. The cleaner's own entry has no action. Java's PhantomCleanableRef throws UnsupportedOperationException
// from get, clear, isEnqueued and enqueue; here Reference's nothrow members answer, and only `Cleanable` is public.
private final class PhantomCleanableRef() : PhantomReference!Object, Cleaner.Cleanable
{
    private CleanerState!() state_;
    private Runnable action_;
    private PhantomCleanableRef!() prev;
    private PhantomCleanableRef!() next;
    private bool listed;

    this(Object referent, CleanerState!() state, Runnable action)
    {
        super(referent, state.queue);
        state_ = state;
        action_ = action;
        state.insert(this);
        // Keep the referent reachable until it is registered.
        reachabilityFence(referent);
    }

    void clean()
    {
        if (state_.remove(this))
        {
            clear();
            if (action_ !is null)
                action_.run();
        }
    }
}

private noreturn throwNullPointer()(string message)
{
    pragma(inline, false);
    import flint.java.lang.nullpointerexception : NullPointerException;

    throw new NullPointerException(message);
}
