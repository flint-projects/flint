module app;

import flint.java.util.list : List;

@safe:

int main(string[] args)
{
    auto list = List!int.of([cast(int) args.length, 2, 3]);
    return list.size() & 127;
}
