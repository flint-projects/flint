module app;

import flint.java.io.chararraywriter : CharArrayWriter;

@safe:

int main(string[] args)
{
    auto writer = new CharArrayWriter;
    writer.write(args.length > 1 ? args[1] : "x");
    return writer.size() & 127;
}
