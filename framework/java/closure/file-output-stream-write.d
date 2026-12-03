module app;

import flint.java.io.fileoutputstream : FileOutputStream;

@safe:

int main(string[] args)
{
    auto output = new FileOutputStream(args.length > 1 ? args[1] : "/dev/null", args.length > 2);
    scope (exit)
        output.close();
    output.write(cast(int) args.length);
    return 0;
}
