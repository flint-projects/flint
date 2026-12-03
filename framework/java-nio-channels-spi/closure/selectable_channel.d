// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module selectable_channel_probe;

import flint.java.nio.channels.selectablechannel : SelectableChannel;

@safe:

static if (is(typeof(SelectableChannel.init.keyFor) Parameters == __parameters))
    private alias Selector = Parameters[0];
private alias Key = typeof(SelectableChannel.init.keyFor(null));

// A channel nothing can register.
private final class ProbeChannel : SelectableChannel
{
    alias register = SelectableChannel.register;

    override typeof(SelectableChannel.init.provider()) provider()
    {
        return null;
    }

    override int validOps()
    {
        return 1;
    }

    override bool isRegistered()
    {
        return false;
    }

    override Key keyFor(Selector sel)
    {
        return null;
    }

    override Key register(Selector sel, int ops, Object att)
    {
        return null;
    }

    override SelectableChannel configureBlocking(bool block)
    {
        return this;
    }

    override bool isBlocking()
    {
        return true;
    }

    override Object blockingLock()
    {
        return this;
    }

    protected override void implCloseChannel()
    {
    }
}

int main(string[] args)
{
    auto channel = new ProbeChannel;
    const registered = channel.register(null, 1) !is null;
    channel.close();
    return registered || channel.isOpen() ? 1 : cast(int) args.length - 1;
}
