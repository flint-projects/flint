module app;

import flint.java.util.hashset : HashSet;

@safe:

int main(string[] args)
{
    auto set = new HashSet!int([cast(int) args.length]);
    return set.size() & 127;
}
