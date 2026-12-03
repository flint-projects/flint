module counted_completer_probe;

import flint.java.util.concurrent.countedcompleter : CountedCompleter;

@safe:

private final class Leaf : CountedCompleter!int
{
    override void compute()
    {
        tryComplete();
    }
}

int main(string[] args)
{
    auto leaf = new Leaf;
    leaf.setPendingCount(cast(int) args.length - 1);
    leaf.invoke();
    return leaf.isDone() ? 0 : 1;
}
