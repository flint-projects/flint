module app;

import flint.java.util.set : Set;

@safe:

int main(string[] args)
{
    auto set = Set!string.of([args.length > 1 ? args[1] : "someValue", "other"]);
    return set.size() & 127;
}
