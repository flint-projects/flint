module app;

import flint.java.io.fileinputstream : FileInputStream;

@safe:

// The probe imports only its leaf: the parameter type comes from the constructor.
static if (is(typeof(__traits(getOverloads, FileInputStream, "__ctor")[0]) Parameters == __parameters))
    alias File = Parameters[0];

int main(string[] args)
{
    try
        return new FileInputStream(new File(args.length > 1 ? args[1] : "/nonexistent/flint-probe")).read() & 127;
    catch (Exception failure)
        return 1;
}
