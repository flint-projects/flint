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
// BlockingQueue.java
// Modified by the Flint authors.

/// The Java type `java.util.concurrent.BlockingQueue`.
module flint.java.util.concurrent.blockingqueue;

import flint.java.util.queue : Queue;
import flint.java.util.collection : Collection;
import flint.engine.aot.any : Any;
import flint.java.util.concurrent : TimeUnit;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.util.concurrent.BlockingQueue sha256:5e8e5171a16120b65913e419de9b92574be110f1feb95d754ec6f6b0b798963f
/// A `Queue` that additionally supports operations that wait for the queue to become non-empty when retrieving an
/// element, and wait for space to become available in the queue when storing an element. `BlockingQueue` methods come
/// in four forms, with different ways of handling operations that cannot be satisfied immediately, but may be satisfied
/// at some point in the future: one throws an exception, the second returns a special value (either `null` or `false`,
/// depending on the operation), the third blocks the current thread indefinitely until the operation can succeed, and
/// the fourth blocks for only a given maximum time limit before giving up. These methods are summarized in the
/// following table: <table class="plain"> <caption>Summary of BlockingQueue methods</caption> <tr> <td></td> <th
/// scope="col" style="font-weight:normal; font-style:italic">Throws exception</th> <th scope="col"
/// style="font-weight:normal; font-style:italic">Special value</th> <th scope="col" style="font-weight:normal;
/// font-style:italic">Blocks</th> <th scope="col" style="font-weight:normal; font-style:italic">Times out</th> </tr>
/// <tr> <th scope="row" style="text-align:left">Insert</th> <td>`add(e)`</td> <td>`offer(e)`</td> <td>`put(e)`</td>
/// <td>`long, TimeUnit) offer(e, time, unit)`</td> </tr> <tr> <th scope="row" style="text-align:left">Remove</th>
/// <td>`remove()`</td> <td>`poll()`</td> <td>`take()`</td> <td>`TimeUnit) poll(time, unit)`</td> </tr> <tr> <th
/// scope="row" style="text-align:left">Examine</th> <td>`element()`</td> <td>`peek()`</td> <td style="font-style:
/// italic">not applicable</td> <td style="font-style: italic">not applicable</td> </tr> </table> A `BlockingQueue` does
/// not accept `null` elements. Implementations throw `NullPointerException` on attempts to `add`, `put` or `offer` a
/// `null`. A `null` is used as a sentinel value to indicate failure of `poll` operations. A `BlockingQueue` may be
/// capacity bounded. At any given time it may have a `remainingCapacity` beyond which no additional elements can be
/// `put` without blocking. A `BlockingQueue` without any intrinsic capacity constraints always reports a remaining
/// capacity of `Integer.MAX_VALUE`. `BlockingQueue` implementations are designed to be used primarily for
/// producer-consumer queues, but additionally support the `Collection` interface. So, for example, it is possible to
/// remove an arbitrary element from a queue using `remove(x)`. However, such operations are in general not performed
/// very efficiently, and are intended for only occasional use, such as when a queued message is cancelled.
/// `BlockingQueue` implementations are thread-safe. All queuing methods achieve their effects atomically using internal
/// locks or other forms of concurrency control. However, the bulk Collection operations `addAll`, `containsAll`,
/// `retainAll` and `removeAll` are not necessarily performed atomically unless specified otherwise in an
/// implementation. So it is possible, for example, for `addAll(c)` to fail (throwing an exception) after adding only
/// some of the elements in `c`. A `BlockingQueue` does not intrinsically support any kind of &quot;close&quot; or
/// &quot;shutdown&quot; operation to indicate that no more items will be added. The needs and usage of such features
/// tend to be implementation-dependent. For example, a common tactic is for producers to insert special end-of-stream
/// or poison objects, that are interpreted accordingly when taken by consumers. Usage example, based on a typical
/// producer-consumer scenario. Note that a `BlockingQueue` can safely be used with multiple producers and multiple
/// consumers. `class Producer implements Runnable { private final BlockingQueue queue; Producer(BlockingQueue q) {
/// queue = q;` public void run() { try { while (true) { queue.put(produce()); } } catch (InterruptedException ex) { ...
/// handle ...} } Object produce() { ... } } class Consumer implements Runnable { private final BlockingQueue queue;
/// Consumer(BlockingQueue q) { queue = q; } public void run() { try { while (true) { consume(queue.take()); } } catch
/// (InterruptedException ex) { ... handle ...} } void consume(Object x) { ... } } class Setup { void main() {
/// BlockingQueue q = new SomeQueueImplementation(); Producer p = new Producer(q); Consumer c1 = new Consumer(q);
/// Consumer c2 = new Consumer(q); new Thread(p).start(); new Thread(c1).start(); new Thread(c2).start(); } }} Memory
/// consistency effects: As with other concurrent collections, actions in a thread prior to placing an object into a
/// `BlockingQueue` <a href="package-summary.html#MemoryVisibility">happen-before</a> actions subsequent to the access
/// or removal of that element from the `BlockingQueue` in another thread. This interface is a member of the <a
/// href="{@docRoot}/java.base/java/util/package-summary.html#CollectionsFramework"> Java Collections Framework</a>.
interface BlockingQueue(E) : Queue!E
{
    alias poll = Queue!E.poll;
    alias remove = Queue!E.remove;

    /// Inserts the specified element into this queue if it is possible to do so immediately without violating capacity
    /// restrictions, returning `true` upon success and throwing an `IllegalStateException` if no space is currently
    /// available. When using a capacity-restricted queue, it is generally preferable to use `offer`.
    bool add(E e);

    /// Inserts the specified element into this queue if it is possible to do so immediately without violating capacity
    /// restrictions, returning `true` upon success and `false` if no space is currently available. When using a
    /// capacity-restricted queue, this method is generally preferable to `add`, which can fail to insert an element
    /// only by throwing an exception.
    bool offer(E e);

    /// Inserts the specified element into this queue, waiting if necessary for space to become available.
    void put(E e);

    /// Inserts the specified element into this queue, waiting up to the specified wait time if necessary for space to
    /// become available.
    bool offer(E e, long timeout, TimeUnit unit);

    /// Retrieves and removes the head of this queue, waiting if necessary until an element becomes available.
    E take();

    /// Retrieves and removes the head of this queue, waiting up to the specified wait time if necessary for an element
    /// to become available.
    E poll(long timeout, TimeUnit unit);

    /// Returns the number of additional elements that this queue can ideally (in the absence of memory or resource
    /// constraints) accept without blocking, or `Integer.MAX_VALUE` if there is no intrinsic limit. Note that you
    /// cannot always tell if an attempt to insert an element will succeed by inspecting `remainingCapacity` because it
    /// may be the case that another thread is about to insert or remove an element.
    int remainingCapacity();

    /// Removes a single instance of the specified element from this queue, if it is present. More formally, removes an
    /// element `e` such that `o.equals(e)`, if this queue contains one or more such elements. Returns `true` if this
    /// queue contained the specified element (or equivalently, if this queue changed as a result of the call).
    bool remove(Any o);

    /// Returns `true` if this queue contains the specified element. More formally, returns `true` if and only if this
    /// queue contains at least one element `e` such that `o.equals(e)`.
    bool contains(Any o);

    /// Removes all available elements from this queue and adds them to the given collection. This operation may be more
    /// efficient than repeatedly polling this queue. A failure encountered while attempting to add elements to
    /// collection `c` may result in elements being in neither, either or both collections when the associated exception
    /// is thrown. Attempts to drain a queue to itself result in `IllegalArgumentException`. Further, the behavior of
    /// this operation is undefined if the specified collection is modified while the operation is in progress.
    int drainTo(Collection!(E) c);

    /// Removes at most the given number of available elements from this queue and adds them to the given collection. A
    /// failure encountered while attempting to add elements to collection `c` may result in elements being in neither,
    /// either or both collections when the associated exception is thrown. Attempts to drain a queue to itself result
    /// in `IllegalArgumentException`. Further, the behavior of this operation is undefined if the specified collection
    /// is modified while the operation is in progress.
    int drainTo(Collection!(E) c, int maxElements);
}
// port:end
