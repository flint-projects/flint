module app;

import flint.java.io.outputstreamwriter : OutputStreamWriter;

@safe:

// The probe imports only its leaf: the parameter type comes from the constructor.
static if (is(typeof(__traits(getOverloads, OutputStreamWriter, "__ctor")[0]) Parameters == __parameters))
    alias OutputStream = Parameters[0];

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
    auto writer = new OutputStreamWriter(sink);
    writer.write(args.length > 1 ? args[1] : "x");
    writer.flush();
    return sink.total & 127;
}
