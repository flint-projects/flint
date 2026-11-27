module app;

import flint.java.lang.throwable : addSuppressed, getSuppressed;

@safe:

int main(string[] args)
{
    auto primary = new Exception(args[0]);
    if (args.length > 1)
        primary.addSuppressed(new Exception(args[1]));

    auto suppressed = primary.getSuppressed();
    if (args.length == 1)
        return suppressed.length == 0 ? 0 : 1;
    return suppressed.length == 1 && suppressed[0] is primary.next ? 0 : 1;
}
