module app;

import flint.java.lang.ref_.cleaner : Cleaner;

@safe:

// Runnable, named through register's parameter so the probe imports only the Cleaner leaf.
static if (is(typeof(Cleaner.init.register!()) Parameters == __parameters))
    private alias Action = Parameters[1];

private final class Count : Action
{
    int runs;

    void run()
    {
        ++runs;
    }
}

int main(string[] args)
{
    auto cleaner = Cleaner.create();
    auto action = new Count;
    auto held = new Object;
    cleaner.register(held, action).clean();
    return action.runs == 1 ? cast(int) args.length - 1 : 2;
}
