module app;

import flint.java.util.linkedhashset : LinkedHashSet;

@safe:

int main(string[] args)
{
    auto set = new LinkedHashSet!int([cast(int) args.length]);
    return set.size() & 127;
}
