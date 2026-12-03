module forkjoin_pool_probe;

import flint.java.util.concurrent.forkjoinpool : ForkJoinPool;
import flint.java.util.concurrent.forkjointask : ErasedForkJoinTask;
import flint.java.lang.runnable : Runnable;

@safe:

private final class Noop : Runnable
{
    void run()
    {
    }
}

int main()
{
    auto pool = new ForkJoinPool(1);
    pool.invoke(ErasedForkJoinTask.adapt(new Noop));
    pool.close();
    return pool.isTerminated() ? 0 : 1;
}
