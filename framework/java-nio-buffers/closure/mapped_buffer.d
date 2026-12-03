// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import flint.java.nio.mappedbytebuffer : newMappedByteBuffer;

@safe:

int main(string[] args)
{
    auto buffer = newMappedByteBuffer(null, 0, 0, args.length > 5, null);
    auto view = buffer.force().load().slice();
    return (buffer.isLoaded() ? 1 : 0) + view.capacity() + (view.isDirect() ? 2 : 0);
}
