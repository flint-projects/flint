// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module abstract_selection_key_probe;

import flint.java.nio.channels.spi.abstractselectionkey : AbstractSelectionKey;

@safe:

// A key with no channel or selector, so cancel only invalidates it.
private final class ProbeKey : AbstractSelectionKey
{
    override typeof(AbstractSelectionKey.init.channel()) channel()
    {
        return null;
    }

    override typeof(AbstractSelectionKey.init.selector()) selector()
    {
        return null;
    }

    override int interestOps()
    {
        return 0;
    }

    override typeof(AbstractSelectionKey.init.interestOps(0)) interestOps(int ops)
    {
        return this;
    }

    override int readyOps()
    {
        return 0;
    }
}

int main(string[] args)
{
    auto key = new ProbeKey;
    key.cancel();
    return key.isValid() ? 1 : cast(int) args.length - 1;
}
