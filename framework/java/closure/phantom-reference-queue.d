module app;

import flint.java.lang.ref_.phantomreference : PhantomReference;

@safe:

int main(string[] args)
{
    auto referent = new Object;
    auto reference = new PhantomReference!Object(referent, null);
    return reference.refersTo(args.length > 1 ? referent : null) ? 1 : reference.enqueue() ? 2 : 0;
}
