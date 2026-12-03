// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module selector_provider_probe;

import flint.java.nio.channels.spi.selectorprovider : SelectorProvider;

@safe:

int main(string[] args)
{
    auto selector = SelectorProvider.provider().openSelector();
    selector.wakeup();
    const ready = selector.select(cast(long) args.length);
    selector.close();
    return ready;
}
