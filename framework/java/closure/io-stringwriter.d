module app;

import flint.java.io.stringwriter : StringWriter;

@safe:

int main(string[] args)
{
    auto writer = new StringWriter;
    writer.write(args.length > 1 ? args[1] : "x");
    return cast(int) writer.toString().length & 127;
}
