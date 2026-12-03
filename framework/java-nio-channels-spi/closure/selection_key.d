// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module selection_key_probe;

import flint.java.nio.channels.selectionkey : SelectionKey;

@safe:

// A key with no channel or selector; the types come from SelectionKey's own signatures.
private final class ProbeKey : SelectionKey
{
    private int interest;

    override typeof(SelectionKey.init.channel()) channel()
    {
        return null;
    }

    override typeof(SelectionKey.init.selector()) selector()
    {
        return null;
    }

    override bool isValid()
    {
        return true;
    }

    override void cancel()
    {
    }

    override int interestOps()
    {
        return interest;
    }

    override SelectionKey interestOps(int ops)
    {
        interest = ops;
        return this;
    }

    override int readyOps()
    {
        return interest;
    }
}

int main(string[] args)
{
    auto key = new ProbeKey;
    key.interestOpsOr(SelectionKey.OP_READ);
    key.attach(key);
    return key.isReadable() && key.attachment() is key ? cast(int) args.length - 1 : 1;
}
