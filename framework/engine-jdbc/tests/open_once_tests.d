/++
`FlintDataSource` opens its pool exactly once when two fibers of one reactor worker reach the first `getConnection`
together (engines-4). The open section was D's `synchronized`, druntime's monitor, recursive per OS thread: a fiber
suspended inside it let the other fiber of the same worker in, and both opened a pool. It is Flint's park lock now.

The test seam `openingHook` suspends the first fiber inside the open section for 10 ms, the window a suspending open
would leave. Reactor tasks are `nothrow @nogc` by type; `task` bridges the throwing, allocating JDBC calls.
+/
module flint.engine.jdbc.open_once_tests;

import flint.arena : Status;
import flint.conc : Deadline;
import flint.engine.jdbc;
import flint.engine.reactor : Reactor, ReactorOptions, TaskContext, TaskDelegate;
import flint.java.sql;

@safe:

// SAFETY: test-only bridge from a throwing, allocating test body to the reactor's `nothrow @nogc` task type. The
// body's exceptions are caught here (an escaping one fails the test), and GC allocation on a task fiber is sound at
// run time: the pool fibers' stacks are registered with the collector; `@nogc` is the reactor's static budget only.
private TaskDelegate task(void delegate() @safe run) @trusted
{
    void delegate() @safe nothrow guarded = () nothrow {
        try
            run();
        catch (Exception e)
            assert(false, e.msg);
    };
    return cast(TaskDelegate) guarded;
}

@("two fibers of one worker at the first getConnection: one open, the other fiber waits for it, not beside it")
unittest
{
    auto source = new FlintDataSource("jdbc:sqlite:file:flint-jdbc-open-once?mode=memory&cache=shared");
    uint entries, inside, maxInside;
    source.openingHook = () {
        ++entries;
        if (++inside > maxInside)
            maxInside = inside;
        // Suspend inside the open section, as an open that waits on the network would.
        Reactor.current().yieldUntil(Deadline.afterMillis(10));
        --inside;
    };
    Connection[2] connections;
    string[2] failures;
    uint finished;
    TaskDelegate caller(size_t index)
    {
        return task(() {
            try
                connections[index] = source.getConnection();
            catch (SQLException e)
                failures[index] = e.msg; // no SQLite in this build: the open itself fails, each caller in turn
            if (++finished == 2)
                Reactor.current().stop();
        });
    }

    ReactorOptions options;
    options.cores = 1;
    options.fiberPoolSize = 4;
    auto reactor = Reactor.create(options);
    assert(reactor.ok);
    assert(reactor.value.postStartup(0, caller(0), TaskContext(1)).code == Status.ok);
    assert(reactor.value.postStartup(0, caller(1), TaskContext(2)).code == Status.ok);
    assert(reactor.value.run().code == Status.ok);
    assert(finished == 2);
    assert(maxInside == 1, "two fibers were inside the open section at once");
    version (FlintNativeSqlite)
    {
        assert(entries == 1, "the pool opened more than once");
        assert(connections[0]!is null && connections[1]!is null, failures[0] ~ failures[1]);
        connections[0].close();
        connections[1].close();
    }
    else
    {
        // Without the SQLite provider the open fails, and the second caller, having waited, tries once more.
        assert(entries == 2 && failures[0].length && failures[1].length);
    }
    source.close();
}

@("close waits for an open in progress on another fiber, and a later getConnection fails as closed")
unittest
{
    auto source = new FlintDataSource("jdbc:sqlite:file:flint-jdbc-open-close?mode=memory&cache=shared");
    bool closedDuringOpen;
    bool closeReturned;
    string afterClose;
    source.openingHook = () {
        Reactor.current().yieldUntil(Deadline.afterMillis(10));
        closedDuringOpen = source.isClosed();
    };
    auto opener = task(() {
        try
            source.getConnection().close();
        catch (SQLException)
        {
        }
    });
    auto closer = task(() {
        source.close(); // waits for the opener's section, then closes
        closeReturned = true;
        try
            source.getConnection();
        catch (SQLException e)
            afterClose = e.msg;
        Reactor.current().stop();
    });
    ReactorOptions options;
    options.cores = 1;
    options.fiberPoolSize = 4;
    auto reactor = Reactor.create(options);
    assert(reactor.ok);
    assert(reactor.value.postStartup(0, opener, TaskContext(1)).code == Status.ok);
    assert(reactor.value.postStartup(0, closer, TaskContext(2)).code == Status.ok);
    assert(reactor.value.run().code == Status.ok);
    assert(!closedDuringOpen, "close ran while another fiber was opening the pool");
    assert(closeReturned && afterClose == "The data source is closed");
}
