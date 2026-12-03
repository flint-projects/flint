module app;

import flint.java.io.randomaccessfile : RandomAccessFile;

@safe:

int main(string[] args)
{
    auto file = new RandomAccessFile(args.length > 1 ? args[1] : "/dev/null", "r");
    scope (exit)
        file.close();
    file.seek(args.length);
    return file.read() & 127;
}
