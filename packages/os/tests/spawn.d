module flint.os.spawn_test;

version (Posix)  : import core.atomic : atomicLoad, atomicStore;
import core.thread : Thread;
import flint.os.spawn : ChildProcess, ChildStream, errorText, spawnChild, SpawnRequest;

@safe:

// SAFETY: test helper; reads the caller's own descriptor into a local buffer until end of file, then closes it.
private string drain(int fd) @trusted
{
    import core.sys.posix.unistd : close, read;

    char[] text;
    char[256] buffer;
    for (;;)
    {
        const got = read(fd, buffer.ptr, buffer.length);
        if (got <= 0)
            break;
        text ~= buffer[0 .. got];
    }
    close(fd);
    return text.idup;
}

// SAFETY: test helper; writes a literal to the caller's own descriptor, then closes it.
private void feed(int fd, string text) @trusted
{
    import core.sys.posix.unistd : close, write;

    write(fd, text.ptr, text.length);
    close(fd);
}

private ChildProcess start(SpawnRequest request)
{
    ChildProcess child;
    const failure = spawnChild(request, child);
    assert(failure == 0, errorText(failure));
    return child;
}

@("spawnChild: standard output through a pipe, and the exit value once reaped")
unittest
{
    SpawnRequest request;
    request.command = ["echo", "hello", "world"];
    auto child = start(request);
    assert(child.pid > 0);
    assert(drain(child.takeOutput()) == "hello world\n");
    assert(child.takeOutput() == -1);
    assert(child.waitFor(long.max) && child.hasExited && child.exitValue == 0);
}

@("spawnChild: the exit code, and 128 plus the signal that ended the child")
unittest
{
    SpawnRequest request;
    request.command = ["sh", "-c", "exit 3"];
    auto code = start(request);
    assert(code.waitFor(long.max) && code.exitValue == 3);
    request.command = ["sh", "-c", "kill -KILL $$"];
    auto killed = start(request);
    assert(killed.waitFor(long.max) && killed.exitValue == 128 + 9);
}

@("spawnChild: a missing program or directory is the error number; an empty command is EINVAL")
unittest
{
    SpawnRequest request;
    request.command = ["/nonexistent/flint-no-such-program"];
    ChildProcess child;
    assert(spawnChild(request, child) == 2 && child is null);
    assert(errorText(2) == "No such file or directory");
    request.command = ["true"];
    request.directory = "/nonexistent/flint-no-such-directory";
    assert(spawnChild(request, child) == 2);
    request = SpawnRequest.init;
    assert(spawnChild(request, child) == 22);
    request.command = ["tr\0ue"];
    assert(spawnChild(request, child) != 0);
}

@("spawnChild: working directory, a replaced environment, standard input and errors merged into output")
unittest
{
    SpawnRequest request;
    request.command = ["pwd"];
    request.directory = "/";
    auto pwd = start(request);
    assert(drain(pwd.takeOutput()) == "/\n");
    assert(pwd.waitFor(long.max) && pwd.exitValue == 0);

    request = SpawnRequest.init;
    request.command = ["/bin/sh", "-c", "echo \"$FLINT_A:$HOME\""];
    request.inheritEnvironment = false;
    request.environment = ["FLINT_A=b"];
    auto env = start(request);
    assert(drain(env.takeOutput()) == "b:\n");
    assert(env.waitFor(long.max));

    request = SpawnRequest.init;
    request.command = ["cat"];
    auto cat = start(request);
    feed(cat.takeInput(), "piped\n");
    assert(drain(cat.takeOutput()) == "piped\n");
    assert(cat.waitFor(long.max) && cat.exitValue == 0);

    request = SpawnRequest.init;
    request.command = ["sh", "-c", "echo out; echo err 1>&2"];
    request.errorToOutput = true;
    auto merged = start(request);
    assert(merged.takeError() == -1);
    assert(drain(merged.takeOutput()) == "out\nerr\n");
    assert(merged.waitFor(long.max));

    request = SpawnRequest.init;
    request.command = ["sh", "-c", "echo quiet"];
    request.streams = [ChildStream.pipe, ChildStream.inherit, ChildStream.pipe];
    auto inherited = start(request);
    assert(inherited.takeOutput() == -1);
    assert(drain(inherited.takeError()) == "");
    assert(inherited.waitFor(long.max));
}

@("ChildProcess: a timed wait, terminate, and two threads waiting for one exit")
@system unittest
{
    SpawnRequest request;
    request.command = ["sleep", "5"];
    auto sleeper = start(request);
    assert(!sleeper.waitFor(20_000_000) && !sleeper.hasExited);
    shared bool otherSaw;
    auto other = new Thread(() @safe {
        if (sleeper.waitFor(long.max))
            atomicStore(otherSaw, true);
    });
    other.start();
    sleeper.terminate(false);
    assert(sleeper.waitFor(long.max) && sleeper.exitValue == 128 + 15);
    other.join();
    assert(atomicLoad(otherSaw));
    sleeper.terminate(true);
}
