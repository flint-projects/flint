// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import flint.java.nio.file.linkoption : LinkOption;

@safe:

int main(string[] args)
{
    auto option = args.length > 1 ? LinkOption.NOFOLLOW_LINKS : LinkOption.init;
    return cast(int) option + 1;
}
