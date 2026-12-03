module thread_pool_executor_probe;

import flint.java.util.concurrent.threadpoolexecutor : ThreadPoolExecutor;
import std.traits : Parameters;

@safe:

// The probe imports only its own leaf; it names TimeUnit through the leaf's API. The worker engine is measured by
// the ScheduledThreadPoolExecutor probe, which needs no caller-supplied queue.
private alias TimeUnit = Parameters!(ThreadPoolExecutor.getKeepAliveTime)[0];

int main(string[] args)
{
    try
    {
        new ThreadPoolExecutor(1, cast(int) args.length, 0, TimeUnit.MILLISECONDS, null);
        return 1;
    }
    catch (Exception)
    {
        auto policy = new ThreadPoolExecutor.AbortPolicy();
        return policy is null ? 1 : 0;
    }
}
