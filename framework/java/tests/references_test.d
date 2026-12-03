// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
`java.lang.ref` over the `gc.weak` engine. The deterministic behaviour (every referent strongly held) replays the
steps golden/GoldenReferences.java recorded on Temurin 21.0.13 in golden/references.tsv; the collector's clearing and
queueing, which no golden can fix in time, are original tests.
+/
module references_test;

import flint.java.lang.ref_ : PhantomReference, Reference, ReferenceQueue, SoftReference, WeakReference;
import std.conv : to;
import std.string : lineSplitter;

@safe:

private struct Recorder
{
    string[] lines;
    string[Object] names;

    T name(T)(T value, string label)
    {
        names[cast(Object) value] = label;
        return value;
    }

    string label(Object object)
    {
        return object is null ? "null" : names.get(object, "unnamed");
    }

    void row(T)(string step, scope T delegate() @safe f)
    {
        string out_;
        try
        {
            static if (is(T == bool))
                out_ = f() ? "true" : "false";
            else static if (is(T == string))
                out_ = f();
            else
                out_ = label(cast(Object) f());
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
            out_ = "!" ~ label ~ ": " ~ (e.msg is null ? "null" : e.msg);
        }
        lines ~= step ~ "\t" ~ out_;
    }
}

private struct Steps
{
    Recorder r;
    Object o;
    Object p;
    ReferenceQueue!Object q;
    WeakReference!Object w;
    WeakReference!Object w2;
    WeakReference!Object w3;
    PhantomReference!Object ph;
    PhantomReference!Object ph0;
    SoftReference!Object s;
    SoftReference!Object s0;
    WeakReference!Object n;
    WeakReference!Object a1;
    WeakReference!Object a2;
    WeakReference!Object a3;

    void part0()
    {
        o = r.name(new Object, "o");
        p = r.name(new Object, "p");
        q = new ReferenceQueue!Object;

        w = r.name(new WeakReference!Object(o), "w");
        r.row!Object("w.get", () => w.get());
        r.row!bool("w.refersTo(o)", () => w.refersTo(o));
        r.row!bool("w.refersTo(p)", () => w.refersTo(p));
        r.row!bool("w.refersTo(null)", () => w.refersTo(null));
        r.row!bool("w.isEnqueued", () => w.isEnqueued());
        r.row!bool("w.enqueue no queue", () => w.enqueue());
        r.row!Object("w.get after enqueue", () => w.get());
        r.row!bool("w.refersTo(null) after enqueue", () => w.refersTo(null));

        w2 = r.name(new WeakReference!Object(o, q), "w2");
        r.row!(Reference!Object)("q.poll empty", () => q.poll());
    }

    void part1()
    {
        r.row!bool("w2.enqueue", () => w2.enqueue());
        r.row!bool("w2.enqueue again", () => w2.enqueue());
        r.row!bool("w2.isEnqueued", () => w2.isEnqueued());
        r.row!Object("w2.get", () => w2.get());
        r.row!(Reference!Object)("q.poll", () => q.poll());
        r.row!bool("w2.isEnqueued after poll", () => w2.isEnqueued());
        r.row!(Reference!Object)("q.poll again", () => q.poll());
        r.row!bool("w2.enqueue after poll", () => w2.enqueue());

        w3 = r.name(new WeakReference!Object(o, q), "w3");
        r.row!string("w3.clear", () { w3.clear(); return "ok"; });
    }

    void part2()
    {
        r.row!Object("w3.get after clear", () => w3.get());
        r.row!bool("w3.isEnqueued after clear", () => w3.isEnqueued());
        r.row!bool("w3.enqueue after clear", () => w3.enqueue());
        r.row!(Reference!Object)("q.poll w3", () => q.poll());

        ph = r.name(new PhantomReference!Object(o, q), "ph");
        r.row!Object("ph.get", () => ph.get());
        r.row!bool("ph.refersTo(o)", () => ph.refersTo(o));
        r.row!bool("ph.refersTo(null)", () => ph.refersTo(null));
        r.row!bool("ph.enqueue", () => ph.enqueue());
        r.row!bool("ph.refersTo(o) after enqueue", () => ph.refersTo(o));
    }

    void part3()
    {
        r.row!(Reference!Object)("q.remove(10)", () => q.remove(10));
        ph0 = r.name(new PhantomReference!Object(o, null), "ph0");
        r.row!bool("ph0.enqueue null queue", () => ph0.enqueue());
        r.row!bool("ph0.isEnqueued", () => ph0.isEnqueued());

        s = r.name(new SoftReference!Object(p, q), "s");
        r.row!Object("s.get", () => s.get());
        r.row!bool("s.refersTo(p)", () => s.refersTo(p));
        r.row!bool("s.isEnqueued", () => s.isEnqueued());
        s0 = r.name(new SoftReference!Object(p), "s0");
        r.row!Object("s0.get", () => s0.get());
        r.row!bool("s0.enqueue", () => s0.enqueue());

        n = r.name(new WeakReference!Object(null, q), "n");
        r.row!Object("n.get", () => n.get());
    }

    void part4()
    {
        r.row!bool("n.refersTo(null)", () => n.refersTo(null));
        r.row!bool("n.refersTo(o)", () => n.refersTo(o));
        r.row!bool("n.enqueue", () => n.enqueue());
        r.row!(Reference!Object)("q.poll n", () => q.poll());

        a1 = r.name(new WeakReference!Object(o, q), "a1");
        a2 = r.name(new WeakReference!Object(o, q), "a2");
        a3 = r.name(new WeakReference!Object(p, q), "a3");
        r.row!bool("a1.enqueue", () => a1.enqueue());
        r.row!bool("a2.enqueue", () => a2.enqueue());
        r.row!bool("a3.enqueue", () => a3.enqueue());
        r.row!(Reference!Object)("q.poll 1", () => q.poll());
        r.row!(Reference!Object)("q.remove() 2", () => q.remove());
    }

    void part5()
    {
        r.row!(Reference!Object)("q.remove(5) 3", () => q.remove(5));
        r.row!(Reference!Object)("q.poll 4", () => q.poll());
        r.row!(Reference!Object)("q.remove(-1)", () => q.remove(-1));
        r.row!(Reference!Object)("q.remove(1) empty", () => q.remove(1));
        r.row!bool("a1.isEnqueued", () => a1.isEnqueued());
        r.row!string("reachabilityFence", () {
            Reference!Object.reachabilityFence(o);
            Reference!Object.reachabilityFence(null);
            return "ok";
        });

    }
}

@("java.lang.ref matches Temurin 21.0.13 step by step while every referent is held")
unittest
{
    Steps s;
    s.part0();
    s.part1();
    s.part2();
    s.part3();
    s.part4();
    s.part5();
    auto r = s.r;
    string[] expected;
    foreach (line; lineSplitter(import("references.tsv")))
        expected ~= line;
    assert(r.lines.length == expected.length, r.lines.length.to!string ~ " rows, golden " ~ expected.length.to!string);
    foreach (i, line; r.lines)
        assert(line == expected[i], "row " ~ i.to!string ~ ": D `" ~ line ~ "`, Temurin `" ~ expected[i] ~ "`");
}

private final class Payload
{
    int value;

    this(int value) pure nothrow @nogc
    {
        this.value = value;
    }
}

// References to payloads nothing else holds, made in a frame that is gone before the collection.
private WeakReference!Payload[] dropped(ReferenceQueue!Payload queue, size_t count)
{
    auto refs = new WeakReference!Payload[count];
    foreach (i, ref reference; refs)
        reference = new WeakReference!Payload(new Payload(cast(int) i), queue);
    return refs;
}

@("the collector clears weak references to unreachable referents and queues each once, keeping held ones")
unittest
{
    import core.memory : GC;

    auto queue = new ReferenceQueue!Payload;
    auto kept = new Payload(-1);
    auto held = new WeakReference!Payload(kept, queue);
    auto phantom = new PhantomReference!Payload(kept, queue);
    auto refs = dropped(queue, 64);
    GC.collect();
    size_t cleared;
    foreach (reference; refs)
        if (reference.refersTo(null))
        {
            assert(reference.get() is null);
            ++cleared;
        }
    // The scan is conservative, so a stray stack word may keep a few payloads; most must go.
    assert(cleared >= 32);
    assert(held.get() is kept && phantom.refersTo(kept) && !held.isEnqueued && !phantom.isEnqueued);
    size_t polled;
    for (auto reference = queue.poll(); reference !is null; reference = queue.poll())
    {
        assert(reference !is held && reference !is phantom && reference.refersTo(null));
        ++polled;
    }
    assert(polled == cleared);
    assert(queue.remove(1) is null);
}

@("SoftReference keeps a referent only while something else holds it")
unittest
{
    import core.memory : GC;

    static SoftReference!Payload[] soft(size_t count)
    {
        auto refs = new SoftReference!Payload[count];
        foreach (i, ref reference; refs)
            reference = new SoftReference!Payload(new Payload(cast(int) i));
        return refs;
    }

    auto refs = soft(64);
    GC.collect();
    size_t cleared;
    foreach (reference; refs)
        if (reference.get() is null)
            ++cleared;
    assert(cleared >= 32);
}

@("references and queues the collector frees release their bookkeeping without touching freed memory")
unittest
{
    import core.memory : GC;

    static void churn()
    {
        auto queue = new ReferenceQueue!Payload;
        auto payload = new Payload(1);
        foreach (i; 0 .. 256)
        {
            auto reference = new WeakReference!Payload(payload, queue);
            if (i % 2 == 0)
                reference.enqueue();
        }
    }

    foreach (round; 0 .. 4)
    {
        churn();
        GC.collect();
    }
}
