// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import core.stdc.stdio : fputc, stdout;

@safe:

private int fibonacci(int n)
{
    return n <= 1 ? n : fibonacci(n - 1) + fibonacci(n - 2);
}

int main(string[] args)
{
    const value = fibonacci(cast(int) args.length + 9);
    fputc(value == 55 ? '1' : '0', stdout);
    fputc('\n', stdout);
    return value & 127;
}
