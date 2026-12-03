module app;

import flint.java.lang.ref_.reference : Reference;

@safe:

// A subclass of the sealed base is only possible inside its package, so the probe names the type and its fence.
int main(string[] args)
{
    auto referent = new Object;
    Reference!Object.reachabilityFence(referent);
    return typeid(Reference!Object).name.length > args.length ? 1 : 0;
}
