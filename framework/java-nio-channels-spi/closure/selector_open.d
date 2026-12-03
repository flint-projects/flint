// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module selector_open_probe;

import flint.java.nio.channels.selector : Selector;

@safe:

int main(string[] args)
{
    auto selector = Selector.open();
    const ready = selector.selectNow();
    selector.close();
    return ready + (selector.isOpen() ? 1 : 0) + cast(int) args.length - 1;
}
