module app;

import flint.java.io.pipedoutputstream : PipedOutputStream;

@safe:

int main(string[] args)
{
    auto pipe = new PipedOutputStream();
    try
        pipe.write(cast(int) args.length);
    catch (Exception)
        return 1;
    return 0;
}
