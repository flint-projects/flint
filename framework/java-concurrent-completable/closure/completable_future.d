module completable_future_probe;

import flint.java.util.concurrent.completablefuture : CompletableFuture;

@safe:

int main(string[] args)
{
    auto source = new CompletableFuture!int();
    auto next = source.thenApply((int n) => n + 1);
    source.complete(cast(int) args.length);
    return next.join() == 2 ? 0 : 1;
}
