// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import core.stdc.stdio : fputc, stdout;

@safe:

int main(string[] args)
{
    const runs = args.length > 0 ? 4 : 0;
    fputc(runs == 4 ? '1' : '0', stdout);
    fputc('\n', stdout);
    return runs & 127;
}
