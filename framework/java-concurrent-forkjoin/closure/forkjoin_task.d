module forkjoin_task_probe;

import flint.java.util.concurrent.forkjointask : ForkJoinTask;

@safe:

private final class Constant : ForkJoinTask!int
{
    private int value;

    override int getRawResult()
    {
        return value;
    }

    override void setRawResult(int v)
    {
        value = v;
    }

    override bool exec()
    {
        value = 1;
        return true;
    }
}

int main(string[] args)
{
    auto task = new Constant;
    if (args.length > 1)
        task.cancel(false);
    return task.isCancelled() ? 1 : task.invoke() - 1;
}
