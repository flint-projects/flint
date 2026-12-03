# flint:java-concurrent-locks probe

The fixture creates a `ReentrantLock` (fair when an argument is given), takes it twice, signals a condition nobody
waits on, reads the hold count and releases both holds. The baseline computes the same result from the argument
count with no Java dependency. The fixture measures the lock's and the park-lock engine's linked code.
