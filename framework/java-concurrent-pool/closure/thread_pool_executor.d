module thread_pool_executor_probe;

import flint.java.lang.runnable : Runnable;
import flint.java.util.concurrent : TimeUnit;
import flint.java.util.concurrent.threadpoolexecutor : ThreadPoolExecutor;

@safe:

private final class Nothing : Runnable
{
    override void run()
    {
    }
}

int main(string[] args)
{
    import flint.java.util.concurrent.internal.poolqueues : LinkedTaskQueue;

    auto pool = new ThreadPoolExecutor(1, cast(int) args.length, 0, TimeUnit.MILLISECONDS, new LinkedTaskQueue());
    pool.execute(new Nothing);
    pool.shutdown();
    return pool.awaitTermination(5, TimeUnit.SECONDS) ? 0 : 1;
}
