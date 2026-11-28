module app;

import flint.java.util.comparator : Comparator;

@safe:

int main(string[] args)
{
    auto comparator = Comparator!int.naturalOrder();
    const value = cast(int) (args.length % 7);
    return (comparator.compare(value, 3) < 0 ? 0 : 1) & 127;
}
