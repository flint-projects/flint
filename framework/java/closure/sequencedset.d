module app;

import flint.java.util.sequencedset : SequencedSet;

@safe:

int main(string[] args)
{
    auto set = cast(SequencedSet!int) SequencedSet!int.of([cast(int) args.length]);
    return set.size() & 127;
}
