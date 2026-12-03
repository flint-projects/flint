# flint:java-concurrent-forkjoin probe

The fixture starts a two-worker `ForkJoinPool`, computes Fibonacci(10) as a forking `RecursiveTask`, and closes the
pool, joining its workers. The baseline computes the same value recursively with no Java dependency. The fixture
measures the pool's, the tasks' and the work queue's linked code.
