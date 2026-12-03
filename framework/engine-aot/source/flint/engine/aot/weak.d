/++
The `gc.weak` engine (docs/spring/phase2/jdk-engines.md): weak references to class objects and the queues the
collector puts them on, over druntime's dispose events, for `java.lang.ref`'s `WeakReference`, `SoftReference`,
`PhantomReference` and `ReferenceQueue`. Works with druntime's collector and Flint's (a port of it), which both
finalize, and so clear, an unreachable referent during the collection that finds it.

A `WeakHandle` belongs to one owner object (the Java `Reference`), which must release it from its destructor; a
`QueueHandle` belongs to the `ReferenceQueue` object the same way. Every call is `nothrow @nogc` except creation,
which attaches a dispose event to the referent's monitor (druntime may allocate the monitor).

`get` waits out a collection in progress (it takes the GC lock briefly), so it must not run inside a destructor.
A referent keeps the small bookkeeping record of every handle ever made for it until it is collected, even after
those handles are released. The referent must use druntime's own monitor: an object whose monitor was replaced by a
`core.sync.Mutex` (`new Mutex(obj)`) gets no dispose event, so its handles would never clear.
+/
module flint.engine.aot.weak;

import flint.engine.aot.sys.weak : QueueBlock, WeakBlock;

@safe:

/// A queue the collector puts cleared handles' owners on.
struct QueueHandle
{
    private QueueBlock* block_;

    @disable this(this);

    /// A new, empty queue; `isNull` when memory is exhausted.
    static QueueHandle create() nothrow @nogc
    {
        import flint.engine.aot.sys.weak : createQueue;

        QueueHandle handle;
        handle.block_ = createQueue();
        return handle;
    }

    /// Whether creation failed.
    bool isNull() const pure nothrow @nogc
    {
        return block_ is null;
    }

    /++
    The owner of the next cleared handle, or null when none is pending. Calls on one queue must not overlap; an owner
    already finalized is skipped.
    +/
    Object poll() nothrow @nogc
    {
        import flint.engine.aot.sys.weak : poll;

        return block_ is null ? null : poll(block_);
    }

    /// Whether no owner is pending.
    bool isEmpty() nothrow @nogc
    {
        import flint.engine.aot.sys.weak : isEmpty;

        return block_ is null || isEmpty(block_);
    }

    /// Drop the queue and every pending owner (the owning object's destructor).
    void release() nothrow @nogc
    {
        import flint.engine.aot.sys.weak : releaseQueue;

        if (block_ !is null)
            releaseQueue(block_);
        block_ = null;
    }
}

/// A weak reference from `owner` to a referent, cleared when the collector frees the referent.
struct WeakHandle
{
    private WeakBlock* block_;

    @disable this(this);

    /++
    Track `referent` (null: nothing) for `owner`, which `QueueHandle.poll` returns once the collector clears the
    referent (or `enqueue` is called), when `queue` is given. `isNull` when memory is exhausted.
    +/
    static WeakHandle create(Object referent, Object owner, ref QueueHandle queue) nothrow
    {
        import flint.engine.aot.sys.weak : createBlock;

        WeakHandle handle;
        handle.block_ = createBlock(referent, owner, queue.block_);
        return handle;
    }

    /// As `create`, without a queue.
    static WeakHandle create(Object referent, Object owner) nothrow
    {
        import flint.engine.aot.sys.weak : createBlock;

        WeakHandle handle;
        handle.block_ = createBlock(referent, owner, null);
        return handle;
    }

    /// Whether creation failed.
    bool isNull() const pure nothrow @nogc
    {
        return block_ is null;
    }

    /// The referent, or null once it is cleared or collected.
    Object get() nothrow @nogc
    {
        import flint.engine.aot.sys.weak : referentOf;

        return block_ is null ? null : referentOf(block_);
    }

    /// Whether the referent is `candidate`; with `null`, whether it is cleared. Never makes the referent reachable.
    bool refersTo(Object candidate) nothrow @nogc
    {
        import flint.engine.aot.sys.weak : refersTo;

        return block_ is null ? candidate is null : refersTo(block_, candidate);
    }

    /// Clear the referent without queueing.
    void clear() nothrow @nogc
    {
        import flint.engine.aot.sys.weak : clearReferent;

        if (block_ !is null)
            clearReferent(block_);
    }

    /// Clear the referent and queue the owner, once; false without a queue or when it was queued before.
    bool enqueue() nothrow @nogc
    {
        import flint.engine.aot.sys.weak : clearReferent, enqueue;

        if (block_ is null)
            return false;
        clearReferent(block_);
        return enqueue(block_);
    }

    /// Whether the owner is pending on its queue.
    bool isEnqueued() nothrow @nogc
    {
        import flint.engine.aot.sys.weak : isEnqueued;

        return block_ !is null && isEnqueued(block_);
    }

    /// Drop the owner's hold (the owning object's destructor).
    void release() nothrow @nogc
    {
        import flint.engine.aot.sys.weak : releaseOwner;

        if (block_ !is null)
            releaseOwner(block_);
        block_ = null;
    }
}

@("weak handles report their referent, clear, queue their owner once and release")
unittest
{
    auto queue = QueueHandle.create();
    auto owner = new Object;
    auto referent = new Object;
    auto handle = WeakHandle.create(referent, owner, queue);
    assert(!handle.isNull && handle.get() is referent && handle.refersTo(referent) && !handle.refersTo(null));
    assert(queue.isEmpty && !handle.isEnqueued);
    assert(handle.enqueue() && !handle.enqueue());
    assert(handle.get() is null && handle.refersTo(null) && handle.isEnqueued && !queue.isEmpty);
    assert(queue.poll() is owner && queue.poll() is null && !handle.isEnqueued);
    handle.release();
    handle.release();

    auto plain = WeakHandle.create(referent, owner);
    assert(plain.get() is referent && !plain.enqueue() && plain.get() is null);
    plain.release();
    auto empty = WeakHandle.create(null, owner);
    assert(empty.get() is null && empty.refersTo(null));
    empty.clear();
    empty.release();
    queue.release();
    WeakHandle unset;
    assert(unset.get() is null && unset.refersTo(null) && !unset.enqueue() && !unset.isEnqueued);
}
