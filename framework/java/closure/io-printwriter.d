module app;

import flint.java.io.printwriter : PrintWriter;

@safe:

// The probe imports only its leaf: the base types come from the class itself.
static if (is(PrintWriter Parents1 == super))
    alias Writer = Parents1[0];

private final class Sink : Writer
{
    size_t total;

    override void write(scope const(char)[] text)
    {
        total += text.length;
    }
}

int main(string[] args)
{
    auto sink = new Sink;
    auto writer = new PrintWriter(sink);
    writer.print(args.length > 1 ? args[1] : "x");
    writer.flush();
    return cast(int) sink.total & 127;
}
