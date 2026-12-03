# flint:java-concurrent-pool probe

The fixture creates `Executors.newFixedThreadPool` with one thread per argument (at least one), runs one counting
task four times, shuts the pool down and waits for termination, which joins its worker threads. The baseline computes
the same result with no Java dependency. The fixture measures the pool, its work queue, the default thread factory
and the `Thread` start and join path.
