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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/util/concurrent/locks/
// LockSupport.java
// Modified by the Flint authors.

/// The Java type `java.util.concurrent.locks.LockSupport`.
module flint.java.util.concurrent.locks.locksupport;

import flint.java.lang.thread : Thread;
import flint.java.internal.nullcheck : throwNullPointerException;
import flint.engine.aot.any : Any;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.util.concurrent.locks.LockSupport sha256:de77de877489081e8c9d154257e3b4e81bdce2834d1cb3a0e1199e4acca35d2e
/// Basic thread blocking primitives for creating locks and other synchronization classes. This class associates, with
/// each thread that uses it, a permit (in the sense of the `Semaphore` class). A call to `park` will return immediately
/// if the permit is available, consuming it in the process; otherwise it may block. A call to `unpark` makes the permit
/// available, if it was not already available. (Unlike with Semaphores though, permits do not accumulate. There is at
/// most one.) Reliable usage requires the use of volatile (or atomic) variables to control when to park or unpark.
/// Orderings of calls to these methods are maintained with respect to volatile variable accesses, but not necessarily
/// non-volatile variable accesses. Methods `park` and `unpark` provide efficient means of blocking and unblocking
/// threads that do not encounter the problems that cause the deprecated methods `Thread.suspend` and `Thread.resume` to
/// be unusable for such purposes: Races between one thread invoking `park` and another thread trying to `unpark` it
/// will preserve liveness, due to the permit. Additionally, `park` will return if the caller's thread was interrupted,
/// and timeout versions are supported. The `park` method may also return at any other time, for "no reason", so in
/// general must be invoked within a loop that rechecks conditions upon return. In this sense `park` serves as an
/// optimization of a "busy wait" that does not waste as much time spinning, but must be paired with an `unpark` to be
/// effective. The three forms of `park` each also support a `blocker` object parameter. This object is recorded while
/// the thread is blocked to permit monitoring and diagnostic tools to identify the reasons that threads are blocked.
/// (Such tools may access blockers using method `getBlocker(Thread)`.) The use of these forms rather than the original
/// forms without this parameter is strongly encouraged. The normal argument to supply as a `blocker` within a lock
/// implementation is `this`. These methods are designed to be used as tools for creating higher-level synchronization
/// utilities, and are not in themselves useful for most concurrency control applications. The `park` method is designed
/// for use only in constructions of the form: `while (!canProceed()) { // ensure request to unpark is visible to other
/// threads ... LockSupport.park(this);`} where no actions by the thread publishing a request to unpark, prior to the
/// call to `park`, entail locking or blocking. Because only one permit is associated with each thread, any intermediary
/// uses of `park`, including implicitly via class loading, could lead to an unresponsive thread (a "lost unpark").
/// Sample Usage. Here is a sketch of a first-in-first-out non-reentrant lock class: `class FIFOMutex { private final
/// AtomicBoolean locked = new AtomicBoolean(false); private final Queue<Thread> waiters = new
/// ConcurrentLinkedQueue<>(); public void lock() { boolean wasInterrupted = false; // publish current thread for
/// unparkers waiters.add(Thread.currentThread()); // Block while not first in queue or cannot acquire lock while
/// (waiters.peek() != Thread.currentThread() || !locked.compareAndSet(false, true)) { LockSupport.park(this); // ignore
/// interrupts while waiting if (Thread.interrupted()) wasInterrupted = true;` waiters.remove(); // ensure correct
/// interrupt status on return if (wasInterrupted) Thread.currentThread().interrupt(); } public void unlock() {
/// locked.set(false); LockSupport.unpark(waiters.peek()); } static { // Reduce the risk of "lost unpark" due to
/// classloading Class<?> ensureLoaded = LockSupport.class; } }}
class LockSupport
{
    private this()
    {
    }

    private static void setBlocker(Thread t, Any arg)
    {
        // port:body java.util.concurrent.locks.LockSupport#setBlocker(Thread,Object)
        import flint.java.util.concurrent.locks.internal.parking : setBlockerOf;

        setBlockerOf(t, arg);
        // port:end-body
    }

    /// Sets the object to be returned by invocations of `getBlocker` for the current thread. This method may be used
    /// before invoking the no-argument version of `park()` from non-public objects, allowing more helpful diagnostics,
    /// or retaining compatibility with previous implementations of blocking methods. Previous values of the blocker are
    /// not automatically restored after blocking. To obtain the effects of `park(b`}, use `setCurrentBlocker(b);
    /// park(); setCurrentBlocker(null);`
    static void setCurrentBlocker(Any blocker)
    {
        // port:body java.util.concurrent.locks.LockSupport#setCurrentBlocker(Object)
        import flint.java.util.concurrent.locks.internal.parking : setBlockerOf;

        setBlockerOf(Thread.currentThread(), blocker);
        // port:end-body
    }

    /// Makes available the permit for the given thread, if it was not already available. If the thread was blocked on
    /// `park` then it will unblock. Otherwise, its next call to `park` is guaranteed not to block. This operation is
    /// not guaranteed to have any effect at all if the given thread has not been started.
    static void unpark(Thread thread)
    {
        // port:body java.util.concurrent.locks.LockSupport#unpark(Thread)
        import flint.java.util.concurrent.locks.internal.parking : unparkThread;

        // A task fiber (Java's virtual thread) and a native thread share one permit engine.
        if (thread !is null)
            unparkThread(thread);
        // port:end-body
    }

    /// Disables the current thread for thread scheduling purposes unless the permit is available. If the permit is
    /// available then it is consumed and the call returns immediately; otherwise the current thread becomes disabled
    /// for thread scheduling purposes and lies dormant until one of three things happens: Some other thread invokes
    /// `unpark` with the current thread as the target; or Some other thread `interrupts` the current thread; or The
    /// call spuriously (that is, for no reason) returns. This method does not report which of these caused the method
    /// to return. Callers should re-check the conditions which caused the thread to park in the first place. Callers
    /// may also determine, for example, the interrupt status of the thread upon return.
    static void park(Any blocker)
    {
        // port:body java.util.concurrent.locks.LockSupport#park(Object)
        import flint.java.util.concurrent.locks.internal.parking : parkCurrent;

        auto t = Thread.currentThread();
        setBlocker(t, blocker);
        scope (exit)
            setBlocker(t, Any.init);
        parkCurrent(false, 0L);
        // port:end-body
    }

    /// Disables the current thread for thread scheduling purposes, for up to the specified waiting time, unless the
    /// permit is available. If the specified waiting time is zero or negative, the method does nothing. Otherwise, if
    /// the permit is available then it is consumed and the call returns immediately; otherwise the current thread
    /// becomes disabled for thread scheduling purposes and lies dormant until one of four things happens: Some other
    /// thread invokes `unpark` with the current thread as the target; or Some other thread `interrupts` the current
    /// thread; or The specified waiting time elapses; or The call spuriously (that is, for no reason) returns. This
    /// method does not report which of these caused the method to return. Callers should re-check the conditions which
    /// caused the thread to park in the first place. Callers may also determine, for example, the interrupt status of
    /// the thread, or the elapsed time upon return.
    static void parkNanos(Any blocker, long nanos)
    {
        // port:body java.util.concurrent.locks.LockSupport#parkNanos(Object,long)
        import flint.java.util.concurrent.locks.internal.parking : parkCurrent;

        if (nanos > 0)
        {
            auto t = Thread.currentThread();
            setBlocker(t, blocker);
            scope (exit)
                setBlocker(t, Any.init);
            parkCurrent(false, nanos);
        }
        // port:end-body
    }

    /// Disables the current thread for thread scheduling purposes, until the specified deadline, unless the permit is
    /// available. If the permit is available then it is consumed and the call returns immediately; otherwise the
    /// current thread becomes disabled for thread scheduling purposes and lies dormant until one of four things
    /// happens: Some other thread invokes `unpark` with the current thread as the target; or Some other thread
    /// `interrupts` the current thread; or The specified deadline passes; or The call spuriously (that is, for no
    /// reason) returns. This method does not report which of these caused the method to return. Callers should re-check
    /// the conditions which caused the thread to park in the first place. Callers may also determine, for example, the
    /// interrupt status of the thread, or the current time upon return.
    static void parkUntil(Any blocker, long deadline)
    {
        // port:body java.util.concurrent.locks.LockSupport#parkUntil(Object,long)
        import flint.java.util.concurrent.locks.internal.parking : parkCurrent;

        auto t = Thread.currentThread();
        setBlocker(t, blocker);
        scope (exit)
            setBlocker(t, Any.init);
        parkCurrent(true, deadline);
        // port:end-body
    }

    /// Returns the blocker object supplied to the most recent invocation of a park method that has not yet unblocked,
    /// or null if not blocked. The value returned is just a momentary snapshot -- the thread may have since unblocked
    /// or blocked on a different blocker object.
    static Any getBlocker(Thread t)
    {
        // port:body java.util.concurrent.locks.LockSupport#getBlocker(Thread)
        import flint.java.util.concurrent.locks.internal.parking : blockerOf;

        if (t is null)
            throwNullPointerException();
        return blockerOf(t);
        // port:end-body
    }

    /// Disables the current thread for thread scheduling purposes unless the permit is available. If the permit is
    /// available then it is consumed and the call returns immediately; otherwise the current thread becomes disabled
    /// for thread scheduling purposes and lies dormant until one of three things happens: Some other thread invokes
    /// `unpark` with the current thread as the target; or Some other thread `interrupts` the current thread; or The
    /// call spuriously (that is, for no reason) returns. This method does not report which of these caused the method
    /// to return. Callers should re-check the conditions which caused the thread to park in the first place. Callers
    /// may also determine, for example, the interrupt status of the thread upon return.
    static void park()
    {
        // port:body java.util.concurrent.locks.LockSupport#park()
        import flint.java.util.concurrent.locks.internal.parking : parkCurrent;

        parkCurrent(false, 0L);
        // port:end-body
    }

    /// Disables the current thread for thread scheduling purposes, for up to the specified waiting time, unless the
    /// permit is available. If the specified waiting time is zero or negative, the method does nothing. Otherwise, if
    /// the permit is available then it is consumed and the call returns immediately; otherwise the current thread
    /// becomes disabled for thread scheduling purposes and lies dormant until one of four things happens: Some other
    /// thread invokes `unpark` with the current thread as the target; or Some other thread `interrupts` the current
    /// thread; or The specified waiting time elapses; or The call spuriously (that is, for no reason) returns. This
    /// method does not report which of these caused the method to return. Callers should re-check the conditions which
    /// caused the thread to park in the first place. Callers may also determine, for example, the interrupt status of
    /// the thread, or the elapsed time upon return.
    static void parkNanos(long nanos)
    {
        // port:body java.util.concurrent.locks.LockSupport#parkNanos(long)
        import flint.java.util.concurrent.locks.internal.parking : parkCurrent;

        if (nanos > 0)
            parkCurrent(false, nanos);
        // port:end-body
    }

    /// Disables the current thread for thread scheduling purposes, until the specified deadline, unless the permit is
    /// available. If the permit is available then it is consumed and the call returns immediately; otherwise the
    /// current thread becomes disabled for thread scheduling purposes and lies dormant until one of four things
    /// happens: Some other thread invokes `unpark` with the current thread as the target; or Some other thread
    /// `interrupts` the current thread; or The specified deadline passes; or The call spuriously (that is, for no
    /// reason) returns. This method does not report which of these caused the method to return. Callers should re-check
    /// the conditions which caused the thread to park in the first place. Callers may also determine, for example, the
    /// interrupt status of the thread, or the current time upon return.
    static void parkUntil(long deadline)
    {
        // port:body java.util.concurrent.locks.LockSupport#parkUntil(long)
        import flint.java.util.concurrent.locks.internal.parking : parkCurrent;

        parkCurrent(true, deadline);
        // port:end-body
    }

    /// Returns the thread id for the given thread.
    package static long getThreadId(Thread thread)
    {
        // port:translated java.util.concurrent.locks.LockSupport#getThreadId(Thread): B1 B3 B12 B22
        if (thread is null)
            throwNullPointerException();
        return thread.threadId();
    }

    // port:pending java.util.concurrent.locks.LockSupport#PARKBLOCKER: a constant whose initializer is not a literal

    // port:pending java.util.concurrent.locks.LockSupport#U: a constant whose initializer is not a literal
}

@("port:oracle java.util.concurrent.locks.LockSupport#getThreadId(Thread)")
unittest
{
    import std.exception : collectException;

    assert(typeid(collectException(LockSupport.getThreadId(null))) is typeid(NullPointerException));
}

@("port:oracle java.util.concurrent.locks.LockSupport#unpark(Thread)")
unittest
{
    LockSupport.unpark(null);
}
// port:end
