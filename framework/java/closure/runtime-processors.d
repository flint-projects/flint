module app;

import flint.java.lang.runtime : Runtime;

@safe:

int main(string[] args)
{
    auto runtime = Runtime.getRuntime();
    return (runtime.availableProcessors() + cast(int)(runtime.totalMemory() >> 20) + cast(int) args.length) & 127;
}
