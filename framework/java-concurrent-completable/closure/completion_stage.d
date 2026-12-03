module completion_stage_probe;

import flint.java.util.concurrent.completionstage : CompletionStage;

@safe:

// The future type, named through the stage so the probe imports only its leaf.
private alias Future = typeof(CompletionStage!int.init.toCompletableFuture());

int main(string[] args)
{
    CompletionStage!int stage = Future.completedFuture(cast(int) args.length);
    return stage.thenApply((int n) => n * 2).toCompletableFuture().join() == 2 ? 0 : 1;
}
