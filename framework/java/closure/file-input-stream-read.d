module app;

import flint.java.io.fileinputstream : FileInputStream;

@safe:

int main(string[] args)
{
    auto input = new FileInputStream(args.length > 1 ? args[1] : "/dev/null");
    scope (exit)
        input.close();
    return input.read() & 127;
}
