// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module abstract_selectable_channel_probe;

import flint.java.nio.channels.spi.abstractselectablechannel : AbstractSelectableChannel;

@safe:

// A channel with no descriptor: blocking mode and closing only.
private final class ProbeChannel : AbstractSelectableChannel
{
    this()
    {
        super(null);
    }

    override int validOps()
    {
        return 1;
    }

    protected override void implCloseSelectableChannel()
    {
    }

    protected override void implConfigureBlocking(bool block)
    {
    }
}

int main(string[] args)
{
    auto channel = new ProbeChannel;
    channel.configureBlocking(false);
    const registered = channel.isRegistered();
    channel.close();
    return registered || channel.isBlocking() ? 1 : cast(int) args.length - 1;
}
