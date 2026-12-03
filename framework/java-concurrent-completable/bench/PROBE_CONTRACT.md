# flint:java-concurrent-completable probe

The fixture builds an incomplete `CompletableFuture`, chains `thenApply` and `thenCombine` onto it, completes it on
the calling thread and joins the result (55). The baseline prints the same value from the argument count with no
Java dependency. The fixture measures the completion engine's linked code; no executor thread is started.
