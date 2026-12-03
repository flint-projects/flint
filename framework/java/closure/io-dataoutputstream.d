module app;

import flint.java.io.dataoutputstream : DataOutputStream;

@safe:

// The probe imports only its leaf: the base types come from the class itself.
static if (is(DataOutputStream Parents1 == super))
    alias FilterOutputStream = Parents1[0];
static if (is(FilterOutputStream Parents2 == super))
    alias OutputStream = Parents2[0];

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
    auto output = new DataOutputStream(sink);
    output.writeInt(cast(int) args.length);
    output.flush();
    return sink.total & 127;
}
