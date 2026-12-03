module app;

import flint.java.io.file : File;

@safe:

int main(string[] args)
{
    auto file = new File(args.length > 1 ? args[1] : "probe/file.txt");
    return cast(int)(file.getName().length + file.getPath().length) & 127;
}
