module app;

import flint.java.util.arrays : Arrays;

@safe:

int main(string[] args)
{
    auto list = Arrays.asList(cast(int) args.length, 2, 3);
    return list.size() & 127;
}
