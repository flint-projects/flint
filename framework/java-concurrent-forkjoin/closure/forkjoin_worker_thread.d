module forkjoin_worker_thread_probe;

import flint.java.util.concurrent.forkjoinworkerthread : ForkJoinWorkerThread;

@safe:

// The pool type, named through the worker so the probe imports only its leaf.
private alias Pool = typeof(ForkJoinWorkerThread.init.getPool());

private final class Worker : ForkJoinWorkerThread
{
    this(Pool pool)
    {
        super(pool);
    }

    override void onStart()
    {
    }
}

private final class Factory : Pool.ForkJoinWorkerThreadFactory
{
    ForkJoinWorkerThread newThread(Pool pool)
    {
        return new Worker(pool);
    }
}

int main(string[] args)
{
    auto pool = new Pool(1, new Factory, null, args.length > 1);
    pool.execute(() {});
    pool.close();
    return pool.isTerminated() ? 0 : 1;
}
