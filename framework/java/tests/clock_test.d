// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/++
`java.time.Clock` against the pinned Temurin 21.0.13: golden/GoldenClock.java runs these steps and records
golden/clock.tsv; the system clock's reading, which no golden can fix, is checked against the wall clock instead.
+/
module clock_test;

import flint.engine.aot.objects : objectToString;
import flint.java.time : Clock, Duration, Instant, ZoneId, ZoneOffset;
import std.conv : to;
import std.string : lineSplitter;

@safe:

private string describe(Object value)
{
    return value is null ? "null" : objectToString(value);
}

private struct Recorder
{
    string[] lines;

    void row(T)(string step, scope T delegate() @safe f)
    {
        string out_;
        try
        {
            static if (is(T == bool))
                out_ = f() ? "true" : "false";
            else static if (is(T : Object))
                out_ = describe(f());
            else static if (is(T == long) || is(T == int))
                out_ = f().to!string;
            else
                out_ = f().toString();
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
    Instant at;
    ZoneId utc;
    ZoneId plus2;
    Clock fixed;
    Clock before;
    Clock offset;
    Clock tick;
    Clock tick100ns;
    Clock tickMinutes;

    void part0()
    {
        at = Instant.parse("2007-12-03T10:15:30.123456789Z");
        utc = ZoneOffset.UTC.toZoneId();
        plus2 = ZoneId.of("+02:00");
        fixed = Clock.fixed(at, utc);
        r.row!Instant("fixed.instant", () => fixed.instant());
        r.row!long("fixed.millis", () => fixed.millis());
        r.row!ZoneId("fixed.getZone", () => fixed.getZone());
        r.row!Clock("fixed.toString", () => fixed);
        r.row!int("fixed.hashCode", () => fixed.hashCode());
        r.row!bool("fixed.equals same", () => fixed.equals(Clock.fixed(at, utc)));
        r.row!bool("fixed.equals other zone", () => fixed.equals(Clock.fixed(at, plus2)));
        r.row!bool("fixed.withZone same", () => fixed.withZone(utc) is fixed);
        r.row!Clock("fixed.withZone +02", () => fixed.withZone(plus2));
        before = Clock.fixed(Instant.parse("1969-12-31T23:59:59.999Z"), plus2);
    }

    void part1()
    {
        r.row!long("fixed pre-epoch millis", () => before.millis());
        r.row!Clock("fixed pre-epoch toString", () => before);

        offset = Clock.offset(fixed, Duration.ofSeconds(-3600, 500));
        r.row!Instant("offset.instant", () => offset.instant());
        r.row!long("offset.millis", () => offset.millis());
        r.row!ZoneId("offset.getZone", () => offset.getZone());
        r.row!Clock("offset.toString", () => offset);
        r.row!int("offset.hashCode", () => offset.hashCode());
        r.row!bool("offset.equals", () => offset.equals(Clock.offset(Clock.fixed(at, utc),
                Duration.ofSeconds(-3600, 500))));
        r.row!Clock("offset.withZone", () => offset.withZone(plus2));
    }

    void part2()
    {
        r.row!bool("offset zero is base", () => Clock.offset(fixed, Duration.ofSeconds(0)) is fixed);
        r.row!Clock("offset null", () => Clock.offset(null, Duration.ofSeconds(1)));
        const nearEnd = Instant.ofEpochMilli(long.max - 5);
        r.row!long("offset overflow millis", () => Clock.offset(Clock.fixed(nearEnd, utc),
                Duration.ofMillis(10)).millis());

        tick = Clock.tick(fixed, Duration.ofMillis(250));
        r.row!Instant("tick250.instant", () => tick.instant());
        r.row!long("tick250.millis", () => tick.millis());
        r.row!Clock("tick250.toString", () => tick);
        r.row!int("tick250.hashCode", () => tick.hashCode());
        r.row!bool("tick250.equals", () => tick.equals(Clock.tick(Clock.fixed(at, utc), Duration.ofMillis(250))));
        r.row!Clock("tick250.withZone", () => tick.withZone(plus2));
        tick100ns = Clock.tick(fixed, Duration.ofNanos(100));
    }

    void part3()
    {
        r.row!Instant("tick100ns.instant", () => tick100ns.instant());
        r.row!long("tick100ns.millis", () => tick100ns.millis());
        r.row!Clock("tick100ns.toString", () => tick100ns);
        tickMinutes = Clock.tick(fixed, Duration.ofMinutes(1));
        r.row!Instant("tickMinute.instant", () => tickMinutes.instant());
        r.row!Instant("tickMinute pre-epoch", () => Clock.tick(before, Duration.ofSeconds(1)).instant());
        r.row!bool("tick 1ns is base", () => Clock.tick(fixed, Duration.ofNanos(1)) is fixed);
        r.row!bool("tick 0 is base", () => Clock.tick(fixed, Duration.ofSeconds(0)) is fixed);
        r.row!Clock("tick negative", () => Clock.tick(fixed, Duration.ofNanos(-1)));
        r.row!Clock("tick 7ns", () => Clock.tick(fixed, Duration.ofNanos(7)));
    }

    void part4()
    {
        r.row!Clock("tick 1500us", () => Clock.tick(fixed, Duration.ofNanos(1_500_000)));
        r.row!Clock("tick null", () => Clock.tick(null, Duration.ofSeconds(1)));
        r.row!Clock("tick huge", () => Clock.tick(fixed, Duration.ofSeconds(long.max / 1000)));

        r.row!ZoneId("systemUTC.getZone", () => Clock.systemUTC().getZone());
        r.row!Clock("systemUTC.toString", () => Clock.systemUTC());
        r.row!bool("systemUTC.equals", () => Clock.systemUTC().equals(Clock.system(utc)));
        r.row!int("systemUTC.hashCode", () => Clock.systemUTC().hashCode());
        r.row!Clock("system +02 toString", () => Clock.system(plus2));
        r.row!int("system +02 hashCode", () => Clock.system(plus2).hashCode());
    }

    void part5()
    {
        r.row!bool("system +02 equals utc", () => Clock.system(plus2).equals(Clock.systemUTC()));
        r.row!Clock("system withZone", () => Clock.systemUTC().withZone(plus2));
        r.row!Clock("tickSeconds", () => Clock.tickSeconds(utc));
        r.row!Clock("tickMillis", () => Clock.tickMillis(plus2));
        r.row!Clock("tickMinutes", () => Clock.tickMinutes(utc));
        r.row!bool("tickMinutes.equals", () => Clock.tickMinutes(utc).equals(Clock.tickMinutes(utc)));
        r.row!int("tickMinutes.hashCode", () => Clock.tickMinutes(utc).hashCode());

    }
}

@("Clock matches Temurin 21.0.13 step by step")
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
    foreach (line; lineSplitter(import("clock.tsv")))
        expected ~= line;
    assert(r.lines.length == expected.length, r.lines.length.to!string ~ " rows, golden " ~ expected.length.to!string);
    foreach (i, line; r.lines)
        assert(line == expected[i], "row " ~ i.to!string ~ ": D `" ~ line ~ "`, Temurin `" ~ expected[i] ~ "`");
}

@("the system clock reads the wall clock at full resolution, and its tick clocks truncate it")
unittest
{
    import flint.engine.aot.clock : currentTimeMillis;

    auto clock = Clock.systemUTC();
    const before = currentTimeMillis();
    const instant = clock.instant();
    const millis = clock.millis();
    const after = currentTimeMillis();
    assert(before <= instant.toEpochMilli() && instant.toEpochMilli() <= after);
    assert(before <= millis && millis <= after);
    // Sub-millisecond digits exist on this clock in nearly every read; demand one in 100.
    bool fine;
    foreach (i; 0 .. 100)
        fine = fine || clock.instant().getNano() % 1_000_000 != 0;
    assert(fine);
    assert(Clock.tickSeconds(clock.getZone()).instant().getNano() == 0);
    assert(Clock.tickMillis(clock.getZone()).instant().getNano() % 1_000_000 == 0);
    assert(Clock.systemDefaultZone().getZone() == ZoneId.systemDefault());
}
