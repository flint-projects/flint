module app;

import flint.java.nio.channels.filechannel : FileChannel;

@safe:

int main(string[] args)
{
    return cast(int)((typeid(FileChannel).name.length + args.length) & 127);
}
