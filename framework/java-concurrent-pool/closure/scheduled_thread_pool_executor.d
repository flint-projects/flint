module scheduled_thread_pool_executor_probe;

import flint.java.lang.runnable : Runnable;
import flint.java.util.concurrent : TimeUnit;
import flint.java.util.concurrent.scheduledthreadpoolexecutor : ScheduledThreadPoolExecutor;

@safe:

private final class Nothing : Runnable
{
    override void run()
    {
    }
}

int main(string[] args)
{
    auto pool = new ScheduledThreadPoolExecutor(cast(int) args.length);
    pool.execute(new Nothing);
    pool.shutdown();
    return pool.awaitTermination(5, TimeUnit.SECONDS) ? 0 : 1;
}
