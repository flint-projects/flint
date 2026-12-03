// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import core.stdc.stdio : fputc, stdout;
import flint.java.util.concurrent.completablefuture : CompletableFuture;

@safe:

int main(string[] args)
{
    auto source = new CompletableFuture!int();
    auto value = source.thenApply((int n) => n * 5 + 5).thenCombine(
            CompletableFuture!int.completedFuture(5), (int a, int b) => a + b);
    source.complete(cast(int) args.length + 8);
    const result = value.join();
    fputc(result == 55 ? '1' : '0', stdout);
    fputc('\n', stdout);
    return result & 127;
}
