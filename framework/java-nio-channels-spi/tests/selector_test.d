// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
`Selector`, `SelectionKey`, `SelectableChannel` and `Pipe` over the default provider, replaying the steps
golden/GoldenSelector.java recorded on Temurin 21.0.13 in golden/selector.tsv.
+/
module selector_test;

import flint.java.nio.bytebuffer : ByteBuffer;
import flint.java.nio.channels.pipe : Pipe;
import flint.java.nio.channels.selectionkey : SelectionKey;
import flint.java.nio.channels.selector : Selector;
import std.conv : to;
import std.string : lineSplitter;

@safe:

private struct Rows
{
    string[] lines;

    void row(T)(string step, scope T delegate() @safe f)
    {
        string result;
        try
        {
            static if (is(T == bool))
                result = f() ? "true" : "false";
            else static if (is(T == string))
                result = f();
            else
                result = f().to!string;
        }
        catch (Exception e)
        {
            string label = typeid(e).name;
            foreach_reverse (i, c; label)
                if (c == '.')
                {
                    label = label[i + 1 .. $];
                    break;
                }
            result = "!" ~ label ~ ": " ~ (e.msg is null ? "null" : e.msg);
        }
        lines ~= step ~ "\t" ~ result;
    }
}

private string b(bool value)
{
    return value ? "true" : "false";
}

private string drained(ByteBuffer buffer)
{
    buffer.flip();
    string text;
    while (buffer.hasRemaining())
        text ~= cast(char) buffer.get();
    return text;
}

private struct Steps
{
    Rows r;
    Selector sel;
    Pipe.SourceChannel src;
    Pipe.SinkChannel snk;
    SelectionKey rk, wk;
    Object att;

    void setup()
    {
        sel = Selector.open();
        auto pipe = Pipe.open();
        src = pipe.source();
        snk = pipe.sink();
        att = new Attachment("attached");
        r.row("open", () => sel.isOpen());
        r.row("validOps", () => src.validOps().to!string ~ " " ~ snk.validOps().to!string);
        r.row("blocking", () => b(src.isBlocking()) ~ " " ~ b(snk.isBlocking()));
        r.row("register blocking", () { src.register(sel, SelectionKey.OP_READ); return "ok"; });
        r.row("configure", () => b(src.configureBlocking(false) is src) ~ " " ~ b(src.isBlocking()));
        snk.configureBlocking(false);
        r.row("register bad ops", () { src.register(sel, SelectionKey.OP_WRITE); return "ok"; });
        r.row("registered before", () => b(src.isRegistered()) ~ " " ~ (src.keyFor(sel) is null ? "null" : "key"));
    }

    void registered()
    {
        rk = src.register(sel, SelectionKey.OP_READ, att);
        wk = snk.register(sel, 0);
        r.row("registered", () => b(src.isRegistered()) ~ " " ~ b(src.keyFor(sel) is rk) ~ " " ~ name(rk));
        r.row("key", () => b(rk.channel() is src) ~ " " ~ b(rk.selector() is sel) ~ " " ~ b(
                rk.isValid()) ~ " " ~ rk.interestOps().to!string);
        r.row("keys", () => sel.keys().size().to!string ~ " " ~ sel.selectedKeys().size().to!string);
        r.row("keys add", () => sel.keys().add(rk));
        r.row("selectNow empty", () => sel.selectNow());
        r.row("select timeout", () => sel.select(10));
        r.row("select negative", () => sel.select(-1));
        r.row("wakeup then select", () { sel.wakeup(); return sel.select(); });
    }

    void ready()
    {
        r.row("write", () => snk.write(ByteBuffer.wrap(cast(byte[]) "hello".dup)));
        r.row("select ready", () => sel.select(1000));
        r.row("selected", () => sel.selectedKeys().size().to!string ~ " " ~ b(sel.selectedKeys()
                .contains(rk)) ~ " " ~ rk.readyOps().to!string ~ " " ~ b(rk.isReadable()) ~ " " ~ b(rk.isWritable()));
        r.row("select again", () => sel.selectNow());
        r.row("interest or", () => wk.interestOpsOr(SelectionKey.OP_WRITE)
                .to!string ~ " " ~ wk.interestOps().to!string);
        r.row("select writable", () => sel.selectNow().to!string ~ " " ~ wk.readyOps()
                .to!string ~ " " ~ b(wk.isWritable()) ~ " " ~ rk.readyOps().to!string);
        r.row("interest and", () => wk.interestOpsAnd(0).to!string ~ " " ~ wk.interestOps().to!string);
        r.row("bad interest", () { wk.interestOps(SelectionKey.OP_READ); return "ok"; });
        r.row("read", () {
            auto buffer = ByteBuffer.allocate(16);
            const n = src.read(buffer);
            return n.to!string ~ " " ~ drained(buffer);
        });
        r.row("read empty", () => src.read(ByteBuffer.allocate(4)));
        r.row("selected remove", () => b(sel.selectedKeys().remove(rk)) ~ " " ~ sel.selectedKeys().size().to!string);
    }

    void keys()
    {
        r.row("attach", () => name(rk.attach(new Attachment("other"))) ~ " " ~ name(rk));
        r.row("register again", () => b(src.register(sel, SelectionKey.OP_READ,
                new Attachment("again")) is rk) ~ " " ~ name(rk));
        r.row("block registered", () { src.configureBlocking(true); return "ok"; });
        r.row("cancel", () { wk.cancel(); return b(wk.isValid()) ~ " " ~ b(snk.isRegistered()); });
        r.row("cancelled interest", () => wk.interestOps());
        r.row("cancelled ready", () => wk.readyOps());
        r.row("after select", () => sel.selectNow().to!string ~ " " ~ sel.keys().size()
                .to!string ~ " " ~ b(snk.isRegistered()) ~ " " ~ (snk.keyFor(sel) is null ? "null" : "key"));
        r.row("block unregistered", () => snk.configureBlocking(true).isBlocking());
    }

    void closing()
    {
        r.row("close sink", () { snk.close(); return snk.isOpen(); });
        r.row("eof select", () => sel.select(1000).to!string ~ " " ~ b(rk.isReadable()));
        r.row("read eof", () => src.read(ByteBuffer.allocate(4)));
        r.row("register closed", () { snk.register(sel, 0); return "ok"; });
        r.row("close selector", () {
            sel.close();
            return b(sel.isOpen()) ~ " " ~ b(rk.isValid()) ~ " " ~ b(src.isRegistered());
        });
        r.row("closed select", () => sel.select());
        r.row("closed keys", () { sel.keys(); return "ok"; });
        r.row("closed wakeup", () => sel.wakeup() is sel);
        r.row("register closed selector", () { src.register(sel, SelectionKey.OP_READ); return "ok"; });
        r.row("close source", () { src.close(); return src.isOpen(); });
        r.row("read closed", () => src.read(ByteBuffer.allocate(4)));
        r.row("configure closed", () { src.configureBlocking(false); return "ok"; });
    }
}

private final class Attachment
{
    string text;

    this(string text)
    {
        this.text = text;
    }
}

private string name(SelectionKey key)
{
    return name(key.attachment());
}

private string name(Object attachment)
{
    auto named = cast(Attachment) attachment;
    return named is null ? "null" : named.text;
}

@("Selector, SelectionKey, SelectableChannel and Pipe match Temurin 21.0.13 step by step")
unittest
{
    Steps s;
    s.setup();
    s.registered();
    s.ready();
    s.keys();
    s.closing();
    string[] expected;
    foreach (line; lineSplitter(import("selector.tsv")))
        expected ~= line;
    assert(s.r.lines.length == expected.length,
            s.r.lines.length.to!string ~ " rows, golden " ~ expected.length.to!string);
    foreach (i, line; s.r.lines)
        assert(line == expected[i], "row " ~ i.to!string ~ ": D `" ~ line ~ "`, Temurin `" ~ expected[i] ~ "`");
}

@("a selection blocked in select() returns at once on wakeup from another thread")
@system unittest
{
    import core.atomic : atomicLoad, atomicStore;
    import core.thread : Thread;
    import core.time : dur;

    auto sel = Selector.open();
    shared int selected = -2;
    auto waiter = new Thread({ atomicStore(selected, sel.select()); });
    waiter.start();
    Thread.sleep(dur!"msecs"(20));
    sel.wakeup();
    waiter.join();
    assert(atomicLoad(selected) == 0);
    sel.close();
}

@("an interrupt of the selecting thread ends select() at once and leaves the interrupt status set")
unittest
{
    import flint.java.lang.thread : Thread;

    auto sel = Selector.open();
    Thread.currentThread().interrupt();
    assert(sel.select() == 0);
    assert(Thread.interrupted());
    sel.wakeup();
    assert(sel.select(1) == 0);
    sel.close();
}

@("close from another thread ends a select() in progress, which returns normally")
@system unittest
{
    import core.atomic : atomicLoad, atomicStore;
    import core.thread : Thread;
    import core.time : dur;

    auto sel = Selector.open();
    shared int selected = -2;
    auto waiter = new Thread({ atomicStore(selected, sel.select()); });
    waiter.start();
    Thread.sleep(dur!"msecs"(20));
    sel.close();
    waiter.join();
    assert(atomicLoad(selected) == 0 && !sel.isOpen());
}

@("a channel registers while another thread is blocked in select(), and the select sees it ready")
@system unittest
{
    import core.atomic : atomicLoad, atomicStore;
    import core.thread : Thread;
    import core.time : dur;

    auto sel = Selector.open();
    auto pipe = Pipe.open();
    pipe.source().configureBlocking(false);
    shared int selected = -2;
    auto waiter = new Thread({ atomicStore(selected, sel.select(5000)); });
    waiter.start();
    Thread.sleep(dur!"msecs"(20));
    auto key = pipe.source().register(sel, SelectionKey.OP_READ);
    pipe.sink().write(ByteBuffer.wrap(cast(byte[]) "x".dup));
    waiter.join();
    assert(atomicLoad(selected) == 1 && key.isReadable());
    pipe.source().close();
    pipe.sink().close();
    sel.close();
}

@("a selector watches 200 pipes and reports exactly the ready ones")
unittest
{
    enum count = 200;
    auto sel = Selector.open();
    Pipe[] pipes;
    SelectionKey[] keys;
    foreach (i; 0 .. count)
    {
        auto pipe = Pipe.open();
        pipe.source().configureBlocking(false);
        keys ~= pipe.source().register(sel, SelectionKey.OP_READ, null);
        pipes ~= pipe;
    }
    foreach (i; 0 .. count)
        if (i % 3 == 0)
            pipes[i].sink().write(ByteBuffer.wrap(cast(byte[]) "y".dup));
    int ready;
    foreach (_; 0 .. 10)
    {
        ready += sel.select(100);
        if (sel.selectedKeys().size() == (count + 2) / 3)
            break;
    }
    assert(sel.selectedKeys().size() == (count + 2) / 3 && ready == (count + 2) / 3);
    foreach (i, key; keys)
        assert(sel.selectedKeys().contains(key) == (i % 3 == 0));
    foreach (pipe; pipes)
    {
        pipe.source().close();
        pipe.sink().close();
    }
    sel.close();
}

@("a pipe gathers writes from several buffers and scatters a read across several, and reads 0 bytes into a full one")
unittest
{
    auto pipe = Pipe.open();
    ByteBuffer[] sources = [
        ByteBuffer.wrap(cast(byte[]) "ab".dup), ByteBuffer.wrap(cast(byte[]) "cde".dup)
    ];
    assert(pipe.sink().write(sources) == 5);
    ByteBuffer[] targets = [ByteBuffer.allocate(2), ByteBuffer.allocate(0), ByteBuffer.allocate(8)];
    assert(pipe.source().read(targets, 0, 3) == 5);
    assert(drained(targets[0]) == "ab" && drained(targets[2]) == "cde");
    assert(pipe.source().read(ByteBuffer.allocate(0)) == 0);
    pipe.sink().close();
    assert(pipe.source().read(targets) == 0, "no room left");
    assert(pipe.source().read([ByteBuffer.allocate(4)]) == -1);
    pipe.source().close();
}

@("a thousand wakeups before a select end one selection only, and the next selectNow finds nothing")
unittest
{
    auto sel = Selector.open();
    foreach (_; 0 .. 1000)
        sel.wakeup();
    assert(sel.select() == 0);
    assert(sel.selectNow() == 0);
    assert(sel.select(10) == 0);
    sel.close();
}
