module app;

import flint.java.io.pipedinputstream : PipedInputStream;

@safe:

int main(string[] args)
{
    auto pipe = new PipedInputStream(cast(int) args.length * 16);
    return pipe.available() + cast(int) args.length;
}
