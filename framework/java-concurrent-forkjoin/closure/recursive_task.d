module recursive_task_probe;

import flint.java.util.concurrent.recursivetask : RecursiveTask;

@safe:

private final class Square : RecursiveTask!int
{
    int n;

    this(int n)
    {
        this.n = n;
    }

    override int compute()
    {
        return n * n;
    }
}

int main(string[] args)
{
    return new Square(cast(int) args.length).invoke() == 1 ? 0 : 1;
}
