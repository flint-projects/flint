/*
 * Copyright (c) 1994, 2022, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: openjdk-21.0.13/src/java.base/share/classes/java/lang/
// Object.java
// Modified by the Flint authors.

/// The Java type `java.lang.Object`.
module flint.java.lang.object;

import flint.java.internal.compiled.snapshot : SnapshotTag;
import flint.java.internal.compiled.names : javaHex;
import flint.java.internal.compiled.names : javaNameOf;

@safe:

// port:generated compile-library/1 openjdk@21.0.13 java.lang.Object sha256:8c941d21585da0db3358dacea4ca9fa712cabd42295316b6d6a4fc40f282b1af
/// Class `Object` is the root of the class hierarchy. Every class has `Object` as a superclass. All objects, including
/// arrays, implement the methods of this class.
class Object_
{
    /// Indicates whether some other object is "equal to" this one. The `equals` method implements an equivalence
    /// relation on non-null object references: It is reflexive: for any non-null reference value `x`, `x.equals(x)`
    /// should return `true`. It is symmetric: for any non-null reference values `x` and `y`, `x.equals(y)` should
    /// return `true` if and only if `y.equals(x)` returns `true`. It is transitive: for any non-null reference values
    /// `x`, `y`, and `z`, if `x.equals(y)` returns `true` and `y.equals(z)` returns `true`, then `x.equals(z)` should
    /// return `true`. It is consistent: for any non-null reference values `x` and `y`, multiple invocations of
    /// `x.equals(y)` consistently return `true` or consistently return `false`, provided no information used in
    /// `equals` comparisons on the objects is modified. For any non-null reference value `x`, `x.equals(null)` should
    /// return `false`. An equivalence relation partitions the elements it operates on into equivalence classes; all the
    /// members of an equivalence class are equal to each other. Members of an equivalence class are substitutable for
    /// each other, at least for some purposes.
    bool equals(Object_ obj)
    {
        // port:translated java.lang.Object#equals(Object): B1 B3 B5
        return (this is obj);
    }

    /// Causes the current thread to wait until it is awakened, typically by being notified or interrupted. In all
    /// respects, this method behaves as if `wait(0L, 0)` had been called. See the specification of the `int)` method
    /// for details.
    final void wait()
    {
        // port:translated java.lang.Object#wait(): B2 B12
        wait(0L);
    }

    /// Causes the current thread to wait until it is awakened, typically by being notified or interrupted, or until a
    /// certain amount of real time has elapsed. In all respects, this method behaves as if `wait(timeoutMillis, 0)` had
    /// been called. See the specification of the `int)` method for details.
    final void wait(long timeoutMillis)
    {
        import flint.java.internal.compiled.compilerstub : compilerStub;
        // compiler:stub java.lang.Object#wait(long)
        throw compilerStub("calls a pending member [facts]: java.lang.Object#wait0(long)");
    }

    /// Causes the current thread to wait until it is awakened, typically by being notified or interrupted, or until a
    /// certain amount of real time has elapsed. The current thread must own this object's monitor lock. See the
    /// `notify` method for a description of the ways in which a thread can become the owner of a monitor lock. This
    /// method causes the current thread (referred to here as <var>T</var>) to place itself in the wait set for this
    /// object and then to relinquish any and all synchronization claims on this object. Note that only the locks on
    /// this object are relinquished; any other objects on which the current thread may be synchronized remain locked
    /// while the thread waits. Thread <var>T</var> then becomes disabled for thread scheduling purposes and lies
    /// dormant until one of the following occurs: Some other thread invokes the `notify` method for this object and
    /// thread <var>T</var> happens to be arbitrarily chosen as the thread to be awakened. Some other thread invokes the
    /// `notifyAll` method for this object. Some other thread `interrupts` thread <var>T</var>. The specified amount of
    /// real time has elapsed, more or less. The amount of real time, in nanoseconds, is given by the expression
    /// `1000000 * timeoutMillis + nanos`. If `timeoutMillis` and `nanos` are both zero, then real time is not taken
    /// into consideration and the thread waits until awakened by one of the other causes. Thread <var>T</var> is
    /// awakened spuriously. (See below.) The thread <var>T</var> is then removed from the wait set for this object and
    /// re-enabled for thread scheduling. It competes in the usual manner with other threads for the right to
    /// synchronize on the object; once it has regained control of the object, all its synchronization claims on the
    /// object are restored to the status quo ante - that is, to the situation as of the time that the `wait` method was
    /// invoked. Thread <var>T</var> then returns from the invocation of the `wait` method. Thus, on return from the
    /// `wait` method, the synchronization state of the object and of thread `T` is exactly as it was when the `wait`
    /// method was invoked. A thread can wake up without being notified, interrupted, or timing out, a so-called
    /// spurious wakeup. While this will rarely occur in practice, applications must guard against it by testing for the
    /// condition that should have caused the thread to be awakened, and continuing to wait if the condition is not
    /// satisfied. See the example below. For more information on this topic, see section 14.2, "Condition Queues," in
    /// Brian Goetz and others' <cite>Java Concurrency in Practice</cite> (Addison-Wesley, 2006) or Item 81 in Joshua
    /// Bloch's <cite>Effective Java, Third Edition</cite> (Addison-Wesley, 2018). If the current thread is
    /// `interrupted` by any thread before or while it is waiting, then an `InterruptedException` is thrown. The
    /// interrupted status of the current thread is cleared when this exception is thrown. This exception is not thrown
    /// until the lock status of this object has been restored as described above.
    final void wait(long timeoutMillis, int nanos)
    {
        import flint.java.lang.illegalargumentexception : IllegalArgumentException;
        // port:translated java.lang.Object#wait(long,int): B2 B3 B5 B7 B9 B11 B12
        if (timeoutMillis < 0)
        {
            throw new IllegalArgumentException("timeoutMillis value is negative");
        }
        if ((nanos < 0) || (nanos > 999_999))
        {
            throw new IllegalArgumentException("nanosecond timeout value out of range");
        }
        if ((nanos > 0) && (timeoutMillis < 9_223_372_036_854_775_807L))
        {
            timeoutMillis++;
        }
        wait(timeoutMillis);
    }

    /// Called by the garbage collector on an object when garbage collection determines that there are no more
    /// references to the object. A subclass overrides the `finalize` method to dispose of system resources or to
    /// perform other cleanup. When running in a Java virtual machine in which finalization has been disabled or
    /// removed, the garbage collector will never call `finalize()`. In a Java virtual machine in which finalization is
    /// enabled, the garbage collector might call `finalize` only after an indefinite delay. The general contract of
    /// `finalize` is that it is invoked if and when the Java virtual machine has determined that there is no longer any
    /// means by which this object can be accessed by any thread that has not yet died, except as a result of an action
    /// taken by the finalization of some other object or class which is ready to be finalized. The `finalize` method
    /// may take any action, including making this object available again to other threads; the usual purpose of
    /// `finalize`, however, is to perform cleanup actions before the object is irrevocably discarded. For example, the
    /// finalize method for an object that represents an input/output connection might perform explicit I/O transactions
    /// to break the connection before the object is permanently discarded. The `finalize` method of class `Object`
    /// performs no special action; it simply returns normally. Subclasses of `Object` may override this definition. The
    /// Java programming language does not guarantee which thread will invoke the `finalize` method for any given
    /// object. It is guaranteed, however, that the thread that invokes finalize will not be holding any user-visible
    /// synchronization locks when finalize is invoked. If an uncaught exception is thrown by the finalize method, the
    /// exception is ignored and finalization of that object terminates. After the `finalize` method has been invoked
    /// for an object, no further action is taken until the Java virtual machine has again determined that there is no
    /// longer any means by which this object can be accessed by any thread that has not yet died, including possible
    /// actions by other objects or classes which are ready to be finalized, at which point the object may be discarded.
    /// The `finalize` method is never invoked more than once by a Java virtual machine for any given object. Any
    /// exception thrown by the `finalize` method causes the finalization of this object to be halted, but is otherwise
    /// ignored.
    protected void finalize()
    {
        // port:translated java.lang.Object#finalize():
    }

    int hashCode()
    {
        // compiler:forward java.lang.Object#hashCode()
        return cast(int) super.toHash();
    }

    override string toString()
    {
        // compiler:forward java.lang.Object#toString()
        return javaNameOf(this) ~ "@" ~ javaHex(hashCode());
    }

    override bool opEquals(Object o)
    {
        // compiler:forward java.lang.Object#opEquals(Object)
        auto other = cast(Object_) o;
        return other is this || other !is null && equals(other);
    }

    override size_t toHash() nothrow
    {
        // compiler:forward java.lang.Object#toHash()
        try
            return cast(size_t) cast(uint) hashCode();
        catch (Exception)
            return 0;
    }

    string javaClassName_() pure nothrow @nogc
    {
        // compiler:forward java.lang.Object#getClass()@name
        if (typeid(this) !is typeid(typeof(this)))
            return null; // a subclass that doesn't override it (a hand one): javaNameOf derives its name (C14)
        return "java.lang.Object"; // Java's getClass().getName()
    }

    this() pure nothrow @nogc
    {
    }

    package(flint) this()(SnapshotTag) pure nothrow @nogc
    {
    }

    // port:pending java.lang.Object#clone(): a native method

    // port:pending java.lang.Object#getClass(): a native method

    // port:pending java.lang.Object#notify(): a native method

    // port:pending java.lang.Object#notifyAll(): a native method

    // port:pending java.lang.Object#wait0(long): a native method
}
// port:end
