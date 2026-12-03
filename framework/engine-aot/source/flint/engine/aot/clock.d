/++
Java's `System.currentTimeMillis()` without `std.datetime`, whose `Clock` instantiates its templates in every module
that asks for the time (ADR-030 section 5).
+/
module flint.engine.aot.clock;

import flint.engine.aot.sys.clock : epochMillis, epochSecondsNanos, epochTicks, localOffsetSeconds, monotonicNanos;

@safe:

/// Signed milliseconds since 1970-01-01T00:00Z, as `System.currentTimeMillis()`; 0 if the wall clock is unavailable.
long currentTimeMillis() nothrow @nogc
{
    return epochMillis();
}

/// Monotonic nanoseconds from an arbitrary origin, as `System.nanoTime()`: only differences between reads are
/// meaningful; 0 if the monotonic clock is unavailable.
long nanoTime() nothrow @nogc
{
    return monotonicNanos();
}

/++
The JDK's `jdk.internal.misc.VM.getNanoTimeAdjustment(offsetInSeconds)` (HotSpot `JVM_GetNanoTimeAdjustment`): the
nanoseconds from `offsetInSeconds` (seconds since 1970-01-01T00:00Z) to the wall clock's current time, at the
clock's full resolution, or -1 when the offset is 2^32 seconds or more away from now, or the clock can't be read.
`Clock.systemUTC().instant()` is `Instant.ofEpochSecond(offset, nanoTimeAdjustment(offset))` (engine binding
`os.clock.*`, docs/spring/phase2/jdk-engines.md).
+/
long nanoTimeAdjustment(long offsetInSeconds) nothrow @nogc
{
    const now = epochSecondsNanos();
    return now.valid ? adjustment(now.seconds, now.nanos, offsetInSeconds) : -1;
}

// HotSpot's range check: |seconds - offset| < 2^32, so the result fits a long.
private long adjustment(long seconds, long nanos, long offsetInSeconds) pure nothrow @nogc
{
    enum long maxDiffSeconds = 0x1_0000_0000;
    // Saturate instead of overflowing for offsets near the long range; either way they are out of range.
    if (offsetInSeconds < 0 && seconds > long.max + offsetInSeconds)
        return -1;
    if (offsetInSeconds > 0 && seconds < long.min + offsetInSeconds)
        return -1;
    const diff = seconds - offsetInSeconds;
    if (diff >= maxDiffSeconds || diff <= -maxDiffSeconds)
        return -1;
    return diff * 1_000_000_000 + nanos;
}

unittest
{
    // The JDK's limits: 2^32 seconds either way is out of range, one less is in.
    assert(adjustment(100, 5, 100) == 5);
    assert(adjustment(100, 5, 99) == 1_000_000_005);
    assert(adjustment(100, 5, 101) == -999_999_995);
    assert(adjustment(0x1_0000_0000 - 1, 7, 0) == (0x1_0000_0000L - 1) * 1_000_000_000 + 7);
    assert(adjustment(0x1_0000_0000, 7, 0) == -1);
    assert(adjustment(0, 7, 0x1_0000_0000) == -1);
    assert(adjustment(0, 7, 0x1_0000_0000 - 1) == -(0x1_0000_0000L - 1) * 1_000_000_000 + 7);
    assert(adjustment(1_767_225_600, 0, long.min) == -1);
    assert(adjustment(1_767_225_600, 0, long.max) == -1);
}

unittest
{
    // Against the millisecond clock: the adjustment from "now minus 1024 s" lands between two millisecond reads.
    const before = currentTimeMillis();
    const offset = before / 1000 - 1024;
    const nanos = nanoTimeAdjustment(offset);
    const after = currentTimeMillis();
    assert(nanos != -1);
    const millis = offset * 1000 + nanos / 1_000_000;
    assert(before <= millis && millis <= after);
    assert(nanoTimeAdjustment(offset - 0x1_0000_0000) == -1);
}

/++
100 ns ticks since 1970-01-01T00:00Z, the resolution of std.datetime's `Clock.currStdTime` (which counts from
0001-01-01); 0 if the wall clock is unavailable or before the epoch. `Instant.now()` splits it into seconds and nanoseconds.
+/
long currentTimeTicks() nothrow @nogc
{
    const ticks = epochTicks();
    return ticks < 0 ? 0 : ticks;
}

/++
The local zone's current offset from UTC in minutes (east positive), as std.datetime's
`Clock.currTime.utcOffset.total!"minutes"`; 0 when it cannot be read. On POSIX it follows `TZ` as localtime does
(tzset first). On Windows it is the system zone's current bias (GetTimeZoneInformation): `TZ` is not read, and the
offset is today's, so an instant on the other side of a daylight-saving change would get today's offset. That suits
log timestamps, its use; code that converts past or future instants needs a zone database. The lookup uses the clamped
tick clock.
+/
int localOffsetMinutes() nothrow @nogc
{
    return cast(int)(localOffsetSeconds(currentTimeTicks() / 10_000_000) / 60);
}

unittest
{
    import std.datetime.systime : Clock;

    assert(localOffsetMinutes() == Clock.currTime.utcOffset.total!"minutes");
}

unittest
{
    // 2026-01-01T00:00Z: any working clock reads later.
    assert(currentTimeMillis() > 1_767_225_600_000);
    assert(currentTimeTicks() > 17_672_256_000_000_000);
    const first = nanoTime();
    assert(first != 0 && nanoTime() >= first);
}
