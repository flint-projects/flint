module forkjoin_worker_thread_probe;

import flint.java.util.concurrent.forkjoinpool : ForkJoinPool;
import flint.java.util.concurrent.forkjoinworkerthread : ForkJoinWorkerThread;

@safe:

private final class Worker : ForkJoinWorkerThread
{
    this(ForkJoinPool pool)
    {
        super(pool);
    }

    override void onStart()
    {
    }
}

private final class Factory : ForkJoinPool.ForkJoinWorkerThreadFactory
{
    ForkJoinWorkerThread newThread(ForkJoinPool pool)
    {
        return new Worker(pool);
    }
}

int main(string[] args)
{
    auto pool = new ForkJoinPool(1, new Factory, null, args.length > 1);
    pool.execute(() {});
    pool.close();
    return pool.isTerminated() ? 0 : 1;
}
