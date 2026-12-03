module forkjoin_task_probe;

import flint.java.util.concurrent.forkjointask : ErasedForkJoinTask;
import flint.java.lang.runnable : Runnable;

@safe:

private final class Noop : Runnable
{
    void run()
    {
    }
}

int main(string[] args)
{
    auto task = ErasedForkJoinTask.adapt(new Noop);
    if (args.length > 1)
        task.cancel(false);
    return task.isCancelled() ? 1 : 0;
}
