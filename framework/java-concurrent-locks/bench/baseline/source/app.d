// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import core.stdc.stdio : fputc, stdout;

@safe:

int main(string[] args)
{
    const held = args.length > 0 ? 2 : 1;
    fputc(held == 2 ? '1' : '0', stdout);
    fputc('\n', stdout);
    return held & 127;
}
