module app;

import flint.java.lang.ref_.referencequeue : ReferenceQueue;

@safe:

int main(string[] args)
{
    auto queue = new ReferenceQueue!Object;
    return (queue.poll() is null ? 0 : 1) + cast(int) args.length;
}
