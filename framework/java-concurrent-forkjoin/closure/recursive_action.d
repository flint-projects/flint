module recursive_action_probe;

import flint.java.util.concurrent.recursiveaction : RecursiveAction;

@safe:

private final class Mark : RecursiveAction
{
    int[] cells;

    override void compute()
    {
        cells[0] = 1;
    }
}

int main(string[] args)
{
    auto action = new Mark;
    action.cells = new int[](args.length);
    action.invoke();
    return action.cells[0] == 1 ? 0 : 1;
}
