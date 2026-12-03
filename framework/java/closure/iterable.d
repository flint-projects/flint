module app;

import flint.java.lang.iterable : Iterable;

@safe:

private final class Probe : Iterable!int
{
    // The probe imports only its leaf: Iterator!int comes from the interface's own signature.
    typeof(Iterable!int.init.iterator()) iterator()
    {
        return null;
    }

    int opApply(scope int delegate(int) @safe dg)
    {
        foreach (i; 0 .. 3)
            if (const result = dg(i))
                return result;
        return 0;
    }

    mixin Iterable!int.Defaults;
}

int main(string[] args)
{
    int sum;
    Iterable!int items = new Probe;
    items.forEach((int i) { sum += i + cast(int) args.length; });
    return sum & 127;
}
