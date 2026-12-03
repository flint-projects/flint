// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import core.stdc.stdio : printf;

@safe:

int main(string[] args) @system
{
    const text = args.length > 1 ? args[1] : "abc";
    printf("%d\n", cast(int) text.length);
    return 0;
}
