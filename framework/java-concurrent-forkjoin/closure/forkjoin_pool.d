module forkjoin_pool_probe;

import flint.java.util.concurrent.forkjoinpool : ForkJoinPool;

@safe:

int main()
{
    auto pool = new ForkJoinPool(1);
    pool.execute(() {});
    pool.close();
    return pool.isTerminated() ? 0 : 1;
}
