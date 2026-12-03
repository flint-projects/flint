// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
`System.arraycopy` and `System.getProperty` against the pinned Temurin 21.0.13: golden/GoldenSystem.java runs these
steps and records golden/system.tsv.
+/
module system_test;

import flint.java.lang.system : System;
import std.conv : to;
import std.string : lineSplitter, replace;

@safe:

private struct Recorder
{
    string[] lines;

    void row(string step, scope string delegate() @safe f)
    {
        string out_;
        try
            out_ = f();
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
        lines ~= step ~ "\t" ~ out_.replace("\n", "\\n");
    }
}

// Java's Arrays.toString.
private string show(T)(scope const(T)[] values)
{
    string text = "[";
    foreach (i, v; values)
    {
        static if (is(T == double))
            text ~= (i ? ", " : "") ~ (v == cast(long) v ? (cast(long) v).to!string ~ ".0" : v.to!string);
        else
            text ~= (i ? ", " : "") ~ v.to!string;
    }
    return text ~ "]";
}

private void copySteps(ref Recorder r)
{
    r.row("int copy", () {
        int[] s = [1, 2, 3, 4, 5], d = new int[5];
        System.arraycopy(s, 1, d, 2, 3);
        return show(d);
    });
    r.row("int overlap right", () {
        int[] s = [1, 2, 3, 4, 5];
        System.arraycopy(s, 0, s, 1, 4);
        return show(s);
    });
    r.row("int overlap left", () {
        int[] s = [1, 2, 3, 4, 5];
        System.arraycopy(s, 1, s, 0, 4);
        return show(s);
    });
    r.row("int zero length at end", () {
        int[] s = [1, 2, 3];
        System.arraycopy(s, 3, s, 3, 0);
        return show(s);
    });
}

private void boundsSteps(ref Recorder r)
{
    r.row("int source index", () { System.arraycopy(new int[3], -1, new int[3], 0, 1); return "ok"; });
    r.row("int destination index", () {
        System.arraycopy(new int[3], 0, new int[4], -2, 1);
        return "ok";
    });
    r.row("int negative length", () { System.arraycopy(new int[3], 0, new int[3], 0, -1); return "ok"; });
    r.row("int all negative", () {
        System.arraycopy(new int[3], -1, new int[3], -1, -1);
        return "ok";
    });
    r.row("int last source", () { System.arraycopy(new int[3], 2, new int[9], 0, 2); return "ok"; });
    r.row("int last destination", () { System.arraycopy(new int[9], 0, new int[3], 2, 2); return "ok"; });
    r.row("int both past", () { System.arraycopy(new int[3], 2, new int[3], 2, 5); return "ok"; });
    r.row("int huge", () { System.arraycopy(new int[3], int.max, new int[3], 0, int.max); return "ok"; });
}

private void typedSteps(ref Recorder r)
{
    r.row("char copy", () {
        wchar[] s = "hello"w.dup, d = new wchar[5];
        System.arraycopy(s, 0, d, 0, 5);
        return d.to!string;
    });
    r.row("char last", () { System.arraycopy(new wchar[2], 0, new wchar[4], 3, 2); return "ok"; });
    r.row("byte last", () { System.arraycopy(new byte[2], 1, new byte[4], 0, 2); return "ok"; });
    r.row("long dest", () { System.arraycopy(new long[2], 0, new long[1], -1, 1); return "ok"; });
    r.row("boolean source", () { System.arraycopy(new bool[2], -3, new bool[1], 0, 1); return "ok"; });
    r.row("short last", () { System.arraycopy(new short[5], 0, new short[1], 0, 2); return "ok"; });
    r.row("double copy", () {
        double[] s = [1.5, 2.5], d = [0.0, 0.0, 0.0]; // Java zero-fills; D fills NaN
        System.arraycopy(s, 0, d, 1, 2);
        return show(d);
    });
    r.row("float source", () { System.arraycopy(new float[2], 5, new float[9], 0, 0); return "ok"; });
}

private final class Name
{
    string text;

    this(string text) pure nothrow @nogc
    {
        this.text = text;
    }

    override string toString() const pure nothrow @nogc
    {
        return text;
    }
}

private void objectSteps(ref Recorder r)
{
    r.row("object copy", () {
        Name[] s = [new Name("a"), new Name("b"), new Name("c")], d = new Name[3];
        System.arraycopy(s, 0, d, 0, 3);
        return "[" ~ d[0].text ~ ", " ~ d[1].text ~ ", " ~ d[2].text ~ "]";
    });
    r.row("object last", () { System.arraycopy(new Object[1], 0, new Object[3], 2, 2); return "ok"; });
    r.row("object source", () { System.arraycopy(new Object[1], -1, new Object[3], 0, 0); return "ok"; });
}

private void propertySteps(ref Recorder r)
{
    foreach (key; [
        "line.separator", "file.separator", "path.separator", "os.name", "os.arch",
        "java.io.tmpdir", "file.encoding", "java.specification.version", "flint.no.such.property"
    ])
        r.row("getProperty " ~ key, () {
            const value = System.getProperty(key);
            return value is null ? "null" : value;
        });
    r.row("getProperty default", () => System.getProperty("flint.no.such.property", "fallback"));
    r.row("getProperty default present", () => System.getProperty("file.separator", "fallback"));
    r.row("getProperty empty", () => System.getProperty(""));
    r.row("getProperty empty default", () => System.getProperty("", "x"));
}

@("System.arraycopy and System.getProperty match Temurin 21.0.13 step by step")
unittest
{
    Recorder r;
    copySteps(r);
    boundsSteps(r);
    typedSteps(r);
    objectSteps(r);
    propertySteps(r);
    string[] expected;
    foreach (line; lineSplitter(import("system.tsv")))
        expected ~= line;
    assert(r.lines.length == expected.length, r.lines.length.to!string ~ " rows, golden " ~ expected.length.to!string);
    foreach (i, line; r.lines)
        assert(line == expected[i], "row " ~ i.to!string ~ ": D `" ~ line ~ "`, Temurin `" ~ expected[i] ~ "`");
}

@("System.getProperty answers the working directory and home of this process")
unittest
{
    import std.file : getcwd;
    import std.process : environment;

    assert(System.getProperty("user.dir") == getcwd());
    assert(System.getProperty("user.home") == environment.get("HOME", "?"));
    assert(System.getProperty("java.version") == "21.0.13");
}
