module app;

import flint.java.lang.ref_.softreference : SoftReference;

@safe:

int main(string[] args)
{
    auto referent = new Object;
    auto reference = new SoftReference!Object(args.length > 1 ? referent : null);
    return reference.get() is null ? 0 : 1;
}
