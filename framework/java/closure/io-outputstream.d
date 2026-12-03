module app;

import flint.java.io.outputstream : OutputStream;

@safe:

private final class Sink : OutputStream
{
    int total;

    override void write(int b)
    {
        total += b & 0xff;
    }
}

int main(string[] args)
{
    auto sink = new Sink;
    OutputStream output = sink;
    output.write(cast(const(ubyte)[])(args.length > 1 ? args[1] : "x"));
    return sink.total & 127;
}
