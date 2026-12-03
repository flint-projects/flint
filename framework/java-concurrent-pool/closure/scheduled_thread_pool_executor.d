module scheduled_thread_pool_executor_probe;

import flint.java.util.concurrent.scheduledthreadpoolexecutor : ScheduledThreadPoolExecutor;
import std.traits : Parameters;

@safe:

// The probe imports only its own leaf; it names Runnable and TimeUnit through the leaf's API.
private alias Runnable = Parameters!(ScheduledThreadPoolExecutor.remove)[0];
private alias TimeUnit = Parameters!(ScheduledThreadPoolExecutor.getKeepAliveTime)[0];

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
