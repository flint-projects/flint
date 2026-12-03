module app;

import flint.java.nio.channels.filelock : FileLock;

@safe:

int main(string[] args)
{
    return cast(int)((typeid(FileLock).name.length + args.length) & 127);
}
