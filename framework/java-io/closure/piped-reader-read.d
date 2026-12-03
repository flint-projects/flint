module app;

import flint.java.io.pipedreader : PipedReader;

@safe:

int main(string[] args)
{
    auto pipe = new PipedReader(cast(int) args.length);
    try
        return pipe.read();
    catch (Exception)
        return 1;
}
