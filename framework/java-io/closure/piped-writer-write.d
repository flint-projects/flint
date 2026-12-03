module app;

import flint.java.io.pipedwriter : PipedWriter;

@safe:

int main(string[] args)
{
    auto pipe = new PipedWriter();
    try
        pipe.write(args[0]);
    catch (Exception)
        return 1;
    return 0;
}
