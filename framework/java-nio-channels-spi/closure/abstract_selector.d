// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module abstract_selector_probe;

import flint.java.nio.channels.spi.abstractselector : AbstractSelector;

@safe:

private alias KeySet = typeof(AbstractSelector.init.keys());
private alias ReturnKey = typeof(AbstractSelector.init.keys().toArray()[0]);

// A selector with no keys: closing once and the cancelled-key set.
private final class ProbeSelector : AbstractSelector
{
    int closed;

    this()
    {
        super(null);
    }

    override KeySet keys()
    {
        return cancelledKeys();
    }

    override KeySet selectedKeys()
    {
        return cancelledKeys();
    }

    override int selectNow()
    {
        return 0;
    }

    override int select(long timeout)
    {
        return 0;
    }

    override int select()
    {
        return 0;
    }

    override typeof(AbstractSelector.init.wakeup()) wakeup()
    {
        return this;
    }

    protected override void implCloseSelector()
    {
        closed++;
    }

    private alias Register = __traits(getOverloads, AbstractSelector, "register")[0];

    static if (is(typeof(Register) Parameters == __parameters))
        protected override ReturnKey register(Parameters[0] ch, int ops, Object att)
        {
            return null;
        }

    protected override void wakeOnInterrupt() nothrow @nogc
    {
    }
}

int main(string[] args)
{
    auto selector = new ProbeSelector;
    selector.close();
    selector.close();
    return selector.closed == 1 && !selector.isOpen() ? cast(int) args.length - 1 : 1;
}
