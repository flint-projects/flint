module app;

import flint.java.io.syncfailedexception : SyncFailedException;

@safe:

int main(string[] args)
{
    auto failure = new SyncFailedException(args.length > 1 ? args[1] : "sync failed");
    return cast(int) failure.msg.length & 127;
}
