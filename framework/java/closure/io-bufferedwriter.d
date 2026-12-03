module app;

import flint.java.io.bufferedwriter : BufferedWriter;

@safe:

// The probe imports only its leaf: the base types come from the class itself.
static if (is(BufferedWriter Parents1 == super))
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
    auto writer = new BufferedWriter(sink);
    writer.write(args.length > 1 ? args[1] : "x");
    writer.flush();
    return cast(int) sink.total & 127;
}
