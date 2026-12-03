module app;

import flint.java.io.filteroutputstream : FilterOutputStream;

@safe:

// The probe imports only its leaf: the base types come from the class itself.
static if (is(FilterOutputStream Parents1 == super))
    alias OutputStream = Parents1[0];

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
    auto output = new FilterOutputStream(sink);
    output.write(cast(int) args.length);
    output.flush();
    return sink.total & 127;
}
