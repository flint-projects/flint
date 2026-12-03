// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// The package's size probe: names every public type.
module app;

import flint.java.nio.channels.channels : Channels;
import flint.java.nio.channels.filechannel : FileChannel;
import flint.java.nio.channels.filelock : FileLock;

@safe:

int main(string[] args)
{
    size_t named = args.length;
    named += typeid(Channels).toString().length;
    named += typeid(FileChannel).toString().length;
    named += typeid(FileLock).toString().length;
    return cast(int)(named & 127);
}
