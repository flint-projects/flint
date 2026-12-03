/++
Weak references over druntime's dispose events, for `flint.engine.aot.weak` (the `gc.weak` engine of
`java.lang.ref`). Private to `flint:engine-aot`; applications never import it.

A weak block lives outside the GC heap (malloc). It holds the referent's address hidden (bitwise complement), so the
collector never sees it, and is shared by three holders, each counted in `refs`:
- the `Reference` object that owns it, released by that object's destructor;
- the dispose event attached to the referent's monitor, released when the collector finalizes the referent;
- membership in a queue's pending list, released when the queue hands the block out or is drained.

The dispose event runs inside the collector's finalization, holding the GC lock. It only clears the referent and
pushes the block onto its queue's lock-free list, with atomics; it never allocates, throws or takes a lock
(framework-core's review of 2026-11-26), and frees a block only through `free`, as druntime's own finalization does.

A reader turns a hidden address back into an object only after a GC call (`GC.addrOf`) that waits for any collection
in progress, and only if the address is still set afterwards: a referent the collector has found unreachable is
finalized, and its address cleared, before that call returns.
+/
module flint.engine.aot.sys.weak;

import core.atomic : atomicExchange, atomicLoad, atomicOp, atomicStore, cas;

@safe:

// The druntime hooks a referent's monitor carries (rt/monitor_.d).
private alias DisposeEvent = void delegate(Object);
private extern (C) void rt_attachDisposeEvent(Object h, DisposeEvent e) nothrow @system;

package(flint.engine.aot):

/// The state of a block towards its queue.
enum QueueState : ubyte
{
    /// Not queued yet.
    active,
    /// On the queue's pending list.
    enqueued,
    /// Handed out by the queue, or never queueable again.
    removed,
}

/// One weak reference's shared state.
struct WeakBlock
{
    private shared size_t referent;
    private shared size_t owner;
    private shared int refs;
    private shared ubyte state;
    private QueueBlock* queue;
    private WeakBlock* next;

    // The referent's dispose event: the collector is finalizing it.
    // SAFETY: called by druntime with this block live (the event holds a count); touches only this block and its
    // queue, which the block's count keeps live.
    private void onDispose(Object) @trusted nothrow @nogc
    {
        atomicStore(referent, 0);
        cast(void) enqueue(&this);
        release(&this);
    }
}

/// A reference queue's shared state: its pending list and the blocks taken from it but not yet handed out.
struct QueueBlock
{
    private shared(WeakBlock*) head;
    private WeakBlock* taken;
    private shared int refs;
    private shared bool closed;
}

/++
A new block for `referent` (or none, for `null`), owned by `owner`, queued on `queue` (or none) once cleared; null
when memory is exhausted. The caller holds the block's owner count.
+/
// SAFETY: malloc'd memory is initialized before use; the dispose delegate's context is the block, which the event's
// count keeps live until the event runs; referent and owner are only stored hidden.
@trusted WeakBlock* createBlock(Object referent, Object owner, QueueBlock* queue) nothrow
{
    return makeBlock(referent, owner, queue, true);
}

// SAFETY: as createBlock; without `attach` (tests only) no event holds the block, and the test plays the event.
private @trusted WeakBlock* makeBlock(Object referent, Object owner, QueueBlock* queue, bool attach) nothrow
{
    import core.stdc.stdlib : calloc;

    auto block = cast(WeakBlock*) calloc(1, WeakBlock.sizeof);
    if (block is null)
        return null;
    block.owner = hide(cast(void*) owner);
    block.queue = queue;
    if (queue !is null)
        atomicOp!"+="(queue.refs, 1);
    if (referent is null)
    {
        block.refs = 1;
        return block;
    }
    block.refs = 2;
    block.referent = hide(cast(void*) referent);
    if (attach)
        rt_attachDisposeEvent(referent, &block.onDispose);
    return block;
}

/// The referent, or null once it is cleared or collected.
// SAFETY: the hidden address is unhidden only after GC.addrOf has waited out any collection and the address is
// still set, so the object is live and now held on this stack.
@trusted Object referentOf(WeakBlock* block) nothrow @nogc
{
    import core.memory : GC;

    const hidden = atomicLoad(block.referent);
    if (hidden == 0)
        return null;
    auto address = unhide(hidden);
    GC.addrOf(address);
    if (atomicLoad(block.referent) != hidden)
        return null;
    return cast(Object) address;
}

/// Whether the referent is `candidate` (`null`: whether it is cleared), without making it reachable.
// SAFETY: compares addresses only; nothing is dereferenced.
@trusted bool refersTo(WeakBlock* block, Object candidate) nothrow @nogc
{
    return atomicLoad(block.referent) == hide(cast(void*) candidate);
}

/// Clear the referent without queueing (Java's `Reference.clear`).
void clearReferent(WeakBlock* block) nothrow @nogc
{
    atomicStore(block.referent, 0);
}

/// Put the block on its queue's pending list once; false without a queue or when it was queued before.
// SAFETY: lock-free push; the block gains the membership count before it becomes visible on the list.
@trusted bool enqueue(WeakBlock* block) nothrow @nogc
{
    auto queue = block.queue;
    if (queue is null || !cas(&block.state, cast(ubyte) QueueState.active, cast(ubyte) QueueState.enqueued))
        return false;
    atomicOp!"+="(block.refs, 1);
    for (;;)
    {
        auto top = atomicLoad(queue.head);
        block.next = cast(WeakBlock*) top;
        if (cas(&queue.head, top, cast(shared(WeakBlock*)) block))
            break;
    }
    if (atomicLoad(queue.closed))
        drain(queue);
    return true;
}

/// Whether the block is on its queue's pending list (Java's `isEnqueued`).
bool isEnqueued(WeakBlock* block) nothrow @nogc
{
    return atomicLoad(block.state) == QueueState.enqueued;
}

/// The owner's destructor: forget the owner and drop its count.
// SAFETY: the owner count is held by the caller, so the block is live here.
@trusted void releaseOwner(WeakBlock* block) nothrow @nogc
{
    atomicStore(block.owner, 0);
    release(block);
}

/// A new queue, holding the queue object's count; null when memory is exhausted.
// SAFETY: calloc'd memory is zero, which is an empty, open queue.
@trusted QueueBlock* createQueue() nothrow @nogc
{
    import core.stdc.stdlib : calloc;

    auto queue = cast(QueueBlock*) calloc(1, QueueBlock.sizeof);
    if (queue !is null)
        queue.refs = 1;
    return queue;
}

/++
The owner of the next queued block, or null when none is pending. Single consumer: the caller serializes calls on
one queue (Java's `ReferenceQueue` holds its lock). An owner already finalized is skipped.
+/
// SAFETY: blocks on the taken list hold their membership count; an owner is unhidden as referents are, after
// GC.addrOf, and only if its destructor has not run.
@trusted Object poll(QueueBlock* queue) nothrow @nogc
{
    import core.memory : GC;

    for (;;)
    {
        if (queue.taken is null)
            queue.taken = cast(WeakBlock*) atomicExchange(&queue.head, cast(shared(WeakBlock*)) null);
        auto block = queue.taken;
        if (block is null)
            return null;
        queue.taken = block.next;
        atomicStore(block.state, cast(ubyte) QueueState.removed);
        Object found;
        const hidden = atomicLoad(block.owner);
        if (hidden != 0)
        {
            auto address = unhide(hidden);
            GC.addrOf(address);
            if (atomicLoad(block.owner) == hidden)
                found = cast(Object) address;
        }
        release(block);
        if (found !is null)
            return found;
    }
}

/// Whether nothing is pending.
bool isEmpty(QueueBlock* queue) nothrow @nogc
{
    return queue.taken is null && atomicLoad(queue.head) is null;
}

/// The queue object's destructor: close the queue, drop every pending block, then the queue's count.
// SAFETY: closed is set first, so a later push drains itself; every block taken holds its membership count.
@trusted void releaseQueue(QueueBlock* queue) nothrow @nogc
{
    atomicStore(queue.closed, true);
    for (auto block = queue.taken; block !is null;)
        block = removeAndRelease(block);
    queue.taken = null;
    drain(queue);
    releaseQueueCount(queue);
}

// Drop every block on a closed queue's pending list.
// SAFETY: atomicExchange hands each pushed block to exactly one drainer, with its membership count.
private @trusted void drain(QueueBlock* queue) nothrow @nogc
{
    for (auto block = cast(WeakBlock*) atomicExchange(&queue.head, cast(shared(WeakBlock*)) null); block !is null;
            )
        block = removeAndRelease(block);
}

// Mark a block taken off a queue's list as removed and drop its membership count; the next block on the list.
// SAFETY: the caller holds the membership count, so the block is live until release; next is read before it.
private @trusted WeakBlock* removeAndRelease(WeakBlock* block) nothrow @nogc
{
    scope (success)
        release(block);
    atomicStore(block.state, cast(ubyte) QueueState.removed);
    return block.next;
}

// Drop one count of a block; the last frees it and its count of the queue.
// SAFETY: the caller holds one of the counts, so the block is live until the decrement; only the last holder frees.
private @trusted void release(WeakBlock* block) nothrow @nogc
{
    import core.stdc.stdlib : free;

    if (atomicOp!"-="(block.refs, 1) != 0)
        return;
    auto queue = block.queue;
    free(block);
    if (queue !is null)
        releaseQueueCount(queue);
}

// SAFETY: the caller holds one of the queue's counts; only the last holder frees it, empty and closed by then.
private @trusted void releaseQueueCount(QueueBlock* queue) nothrow @nogc
{
    import core.stdc.stdlib : free;

    if (atomicOp!"-="(queue.refs, 1) == 0)
        free(queue);
}

// SAFETY: an address converted to an integer, complemented so the collector's conservative scan never matches it.
private @trusted size_t hide(void* address) nothrow @nogc pure
{
    return address is null ? 0 : ~cast(size_t) address;
}

// SAFETY: the inverse of hide; callers dereference the result only once it is proven live.
private @trusted void* unhide(size_t hidden) nothrow @nogc pure
{
    return cast(void*)~hidden;
}

version (unittest)
{
    // SAFETY: test helper; the count is read for assertions only.
    @trusted int countOf(WeakBlock* block) nothrow @nogc
    {
        return atomicLoad(block.refs);
    }

    @("a weak block hides its referent, clears, queues once and frees with its last holder")
    unittest
    {
        auto queue = createQueue();
        auto owner = new Object;
        auto referent = new Object;
        auto block = makeBlock(referent, owner, queue, false);
        assert(referentOf(block) is referent && refersTo(block, referent) && !refersTo(block, null));
        assert(countOf(block) == 2);
        assert(!isEnqueued(block) && isEmpty(queue));

        // Enqueue clears nothing by itself here; the queue hands out the owner once.
        assert(enqueue(block) && !enqueue(block) && isEnqueued(block) && countOf(block) == 3);
        assert(!isEmpty(queue));
        assert(poll(queue) is owner && poll(queue) is null && !isEnqueued(block));
        assert(countOf(block) == 2);

        // The referent's dispose event clears it and drops the event's count; it can't queue a removed block.
        block.onDispose(referent);
        assert(referentOf(block) is null && refersTo(block, null) && countOf(block) == 1);
        releaseOwner(block);
        releaseQueue(queue);
    }

    @("a block without a referent or queue, and a queue closed with pending blocks")
    unittest
    {
        auto none = createBlock(null, null, null);
        assert(referentOf(none) is null && refersTo(none, null) && !enqueue(none));
        releaseOwner(none);

        auto queue = createQueue();
        auto owner = new Object;
        auto block = makeBlock(new Object, owner, queue, false);
        clearReferent(block);
        assert(referentOf(block) is null);
        assert(enqueue(block));
        releaseOwner(block);
        // The owner is gone: polling skips its block. Playing the event then frees it.
        assert(poll(queue) is null);
        block.onDispose(null);

        auto pending = createBlock(null, owner, queue);
        assert(enqueue(pending));
        releaseOwner(pending);
        releaseQueue(queue); // frees the pending block, then the queue
    }

    // Weak blocks over referents nothing else holds, made in a frame that is gone before the collection.
    private WeakBlock*[] unreachable(QueueBlock* queue, Object owner, size_t count) nothrow
    {
        auto blocks = new WeakBlock*[count];
        foreach (ref block; blocks)
            block = createBlock(new Object, owner, queue);
        return blocks;
    }

    @("the collector clears and queues weak blocks whose referents it frees")
    unittest
    {
        import core.memory : GC;

        auto queue = createQueue();
        auto owner = new Object;
        auto kept = new Object;
        auto held = createBlock(kept, owner, queue);
        auto blocks = unreachable(queue, owner, 64);
        GC.collect();
        size_t cleared, queued;
        foreach (block; blocks)
        {
            if (referentOf(block) is null)
                ++cleared;
            if (isEnqueued(block))
                ++queued;
        }
        // The scan is conservative, so a stray stack word may keep a few alive; most must go.
        assert(cleared >= 32 && queued == cleared);
        assert(referentOf(held) is kept && !isEnqueued(held));
        size_t polled;
        while (poll(queue) is owner)
            ++polled;
        assert(polled == queued && isEmpty(queue));
        foreach (block; blocks)
            releaseOwner(block);
        releaseOwner(held);
        releaseQueue(queue);
        GC.collect(); // the survivors' events now drop their blocks' last counts
    }
}
