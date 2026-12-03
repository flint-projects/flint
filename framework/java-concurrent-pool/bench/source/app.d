// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import core.stdc.stdio : fputc, stdout;
import flint.java.lang.runnable : Runnable;
import flint.java.util.concurrent : TimeUnit;
import flint.java.util.concurrent.executors : Executors;

@safe:

private final class Count : Runnable
{
    shared int runs;

    override void run()
    {
        import core.atomic : atomicOp;

        atomicOp!"+="(runs, 1);
    }
}

int main(string[] args)
{
    import core.atomic : atomicLoad;

    auto pool = Executors.newFixedThreadPool(cast(int) args.length);
    auto task = new Count;
    foreach (_; 0 .. 4)
        pool.execute(task);
    pool.shutdown();
    const done = pool.awaitTermination(5, TimeUnit.SECONDS);
    const runs = atomicLoad(task.runs);
    fputc(done && runs == 4 ? '1' : '0', stdout);
    fputc('\n', stdout);
    return runs & 127;
}
