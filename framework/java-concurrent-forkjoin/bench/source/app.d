// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import core.stdc.stdio : fputc, stdout;
import flint.java.util.concurrent.forkjoinpool : ForkJoinPool;
import flint.java.util.concurrent.recursivetask : RecursiveTask;

@safe:

private final class Fibonacci : RecursiveTask!int
{
    private int n;

    this(int n)
    {
        this.n = n;
    }

    override int compute()
    {
        if (n <= 1)
            return n;
        auto f1 = new Fibonacci(n - 1);
        f1.fork();
        return new Fibonacci(n - 2).compute() + f1.join();
    }
}

int main(string[] args)
{
    auto pool = new ForkJoinPool(2);
    const value = pool.invoke(new Fibonacci(cast(int) args.length + 9));
    pool.close();
    fputc(value == 55 ? '1' : '0', stdout);
    fputc('\n', stdout);
    return value & 127;
}
