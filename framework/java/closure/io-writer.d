module app;

import flint.java.io.writer : Writer;

@safe:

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
    Writer writer = sink;
    writer.write(args.length > 1 ? args[1] : "x");
    return cast(int) sink.total & 127;
}
