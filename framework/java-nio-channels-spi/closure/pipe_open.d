// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module pipe_open_probe;

import flint.java.nio.channels.pipe : Pipe;

@safe:

int main(string[] args)
{
    auto pipe = Pipe.open();
    pipe.source().configureBlocking(args.length > 1);
    const ops = pipe.source().validOps() + pipe.sink().validOps();
    pipe.source().close();
    pipe.sink().close();
    return ops == 5 ? 0 : 1;
}
