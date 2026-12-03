module app;

import flint.java.lang.ref_.weakreference : WeakReference;

@safe:

int main(string[] args)
{
    auto referent = new Object;
    auto reference = new WeakReference!Object(args.length > 1 ? referent : null);
    return reference.get() is null ? 0 : 1;
}
