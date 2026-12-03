// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Original stress tests of the work-stealing deque under ForkJoinPool.
module flint.java.util.concurrent.workqueue_test;

import core.atomic : atomicLoad, atomicOp, atomicStore;
import flint.java.lang.runnable : Runnable;
import flint.java.lang.thread : Thread;
import flint.java.util.concurrent.forkjointask : ErasedForkJoinTask;
import flint.java.util.concurrent.internal.workqueue : WorkQueue;

@safe:

private final class Token : ErasedForkJoinTask
{
    shared int claims;

    protected override bool exec()
    {
        return true;
    }
}

private final class Thief : Runnable
{
    WorkQueue queue;
    shared(bool)* done;
    shared(long)* taken;

    this(WorkQueue queue, shared(bool)* done, shared(long)* taken)
    {
        this.queue = queue;
        this.done = done;
        this.taken = taken;
    }

    void run()
    {
        for (;;)
        {
            auto t = cast(Token) queue.poll();
            if (t !is null)
            {
                atomicOp!"+="(t.claims, 1);
                atomicOp!"+="(*taken, 1);
            }
            else if (atomicLoad(*done) && queue.isEmpty())
                return;
        }
    }
}

@("WorkQueue: an owner pushing and popping races three thieves, and every task is claimed exactly once")
unittest
{
    enum count = 40_000;
    auto queue = new WorkQueue(null, false);
    auto tokens = new Token[](count);
    foreach (ref t; tokens)
        t = new Token;
    auto done = new shared(bool);
    auto stolen = new shared(long);
    Thread[3] thieves;
    foreach (ref thief; thieves)
    {
        thief = new Thread(new Thief(queue, done, stolen));
        thief.start();
    }
    long popped = 0;
    foreach (i, t; tokens)
    {
        queue.push(t, null, false);
        // Pop every third push back, so the owner and the thieves meet at the last task.
        if (i % 3 == 0)
        {
            if (auto mine = cast(Token) queue.pop())
            {
                atomicOp!"+="(mine.claims, 1);
                ++popped;
            }
        }
    }
    while (auto mine = cast(Token) queue.pop())
    {
        atomicOp!"+="(mine.claims, 1);
        ++popped;
    }
    atomicStore(*done, true);
    foreach (thief; thieves)
        thief.join();
    assert(popped + atomicLoad(*stolen) == count);
    foreach (t; tokens)
        assert(atomicLoad(t.claims) == 1);
    assert(queue.isEmpty() && queue.queueSize() == 0);
}

@("WorkQueue: the array grows past its first capacity, FIFO mode takes the oldest task, and unpush only takes the top")
unittest
{
    auto lifo = new WorkQueue(null, false);
    auto fifo = new WorkQueue(null, true);
    auto tokens = new Token[](200);
    foreach (ref t; tokens)
    {
        t = new Token;
        lifo.push(t, null, false);
        fifo.push(t, null, false);
    }
    assert(lifo.queueSize() == 200 && fifo.queueSize() == 200);
    assert(lifo.peek() is tokens[$ - 1] && fifo.peek() is tokens[0]);
    assert(lifo.nextLocalTask() is tokens[$ - 1] && fifo.nextLocalTask() is tokens[0]);
    assert(!lifo.tryUnpush(tokens[0], false) && lifo.tryUnpush(tokens[$ - 2], false));
    assert(lifo.poll() is tokens[0] && lifo.queueSize() == 197);
    // Removing a task from the middle shifts the ones above it down.
    assert(lifo.tryRemoveAndExec(tokens[100], false) < 0 && tokens[100].isDone());
    int left = 0;
    while (auto t = lifo.pop())
    {
        assert(t !is tokens[100]);
        ++left;
    }
    assert(left == 196);
}
