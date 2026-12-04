/*
 * Copyright (c) 2012, 2021, Oracle and/or its affiliates. All rights reserved.
 * DO NOT ALTER OR REMOVE COPYRIGHT NOTICES OR THIS FILE HEADER.
 *
 * This code is free software; you can redistribute it and/or modify it
 * under the terms of the GNU General Public License version 2 only, as
 * published by the Free Software Foundation.  Oracle designates this
 * particular file as subject to the "Classpath" exception as provided
 * by Oracle in the LICENSE file that accompanied this code.
 *
 * This code is distributed in the hope that it will be useful, but WITHOUT
 * ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
 * FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
 * version 2 for more details (a copy is included in the LICENSE file that
 * accompanied this code).
 *
 * You should have received a copy of the GNU General Public License version
 * 2 along with this work; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301 USA.
 *
 * Please contact Oracle, 500 Oracle Parkway, Redwood Shores, CA 94065 USA
 * or visit www.oracle.com if you need additional information or have any
 * questions.
 */

/*
 * This file is available under and governed by the GNU General Public
 * License version 2 only, as published by the Free Software Foundation.
 * However, the following notice accompanied the original version of this
 * file:
 *
 * Copyright (c) 2007-2012, Stephen Colebourne & Michael Nascimento Santos
 *
 * All rights reserved.
 *
 * Redistribution and use in source and binary forms, with or without
 * modification, are permitted provided that the following conditions are met:
 *
 *  * Redistributions of source code must retain the above copyright notice,
 *    this list of conditions and the following disclaimer.
 *
 *  * Redistributions in binary form must reproduce the above copyright notice,
 *    this list of conditions and the following disclaimer in the documentation
 *    and/or other materials provided with the distribution.
 *
 *  * Neither the name of JSR-310 nor the names of its contributors
 *    may be used to endorse or promote products derived from this software
 *    without specific prior written permission.
 *
 * THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
 * "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
 * LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR
 * A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR
 * CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL,
 * EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO,
 * PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR
 * PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF
 * LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING
 * NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
 * SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
 */

// Ported from openjdk 21.0.13: src/java.base/share/classes/java/time/Clock.java
// Modified by the Flint authors: the system clock reads flint.engine.aot.clock.nanoTimeAdjustment (os.clock); no InstantSource, SourceClock, serialization or shared UTC instance.
module flint.java.time.clock;

import flint.java.time : Duration, ZoneId, ZoneOffset;
import flint.java.time : Instant;

@safe:

/++
Java's `Clock`: the current instant and a time-zone. The system clock reads the wall clock through the `os.clock`
engine (`flint.engine.aot.clock.nanoTimeAdjustment`, Java's `VM.getNanoTimeAdjustment`), at its full resolution;
the fixed, offset and tick clocks are as in the JDK, with the same `equals`, `hashCode` and `toString`.

Adapted: `Clock` doesn't implement `InstantSource` yet (not ported). `systemUTC` returns a new clock on each call,
equal to every other UTC system clock, instead of one shared instance (no module-level mutable state). `ZoneId` and
`Duration` are D values, so they can't be `null`; a `null` base clock throws `NullPointerException` as in Java.
+/
// port:generated port-skeleton/1 openjdk@21.0.13 java.time.Clock sha256:d2c4014b283076c17f0f405d80cb8d05751b7f4a38dd37a20cc36d962abb60b5
/// A clock providing access to the current instant, date and time using a time-zone. Instances of this abstract class
/// are used to access a pluggable representation of the current instant, which can be interpreted using the stored
/// time-zone to find the current date and time. For example, `Clock` can be used instead of
/// `System.currentTimeMillis()` and `TimeZone.getDefault()`. Use of a `Clock` is optional. All key date-time classes
/// also have a `now()` factory method that uses the system clock in the default time zone. The primary purpose of this
/// abstraction is to allow alternate clocks to be plugged in as and when required. Applications use an object to obtain
/// the current time rather than a static method. This can simplify testing. As such, this abstract class does not
/// guarantee the result actually represents the current instant on the time-line. Instead, it allows the application to
/// provide a controlled view as to what the current instant and time-zone are. Best practice for applications is to
/// pass a `Clock` into any method that requires the current instant and time-zone. A dependency injection framework is
/// one way to achieve this: public class MyBean { private Clock clock; // dependency inject ... public void
/// process(LocalDate eventDate) { if (eventDate.isBefore(LocalDate.now(clock)) { ... } } } This approach allows an
/// alternative clock, such as `ZoneId) fixed` or `Duration) offset` to be used during testing. The `system` factory
/// methods provide clocks based on the best available system clock. This may use `System.currentTimeMillis()`, or a
/// higher resolution clock if one is available.
abstract class Clock
{
    // port:hand java.time.Clock
    private enum long nanosPerMilli = 1_000_000, nanosPerSecond = 1_000_000_000, nanosPerMinute = 60 * nanosPerSecond;

    /// The system clock in UTC (`ZoneOffset.UTC`).
    static Clock systemUTC() nothrow
    {
        return new SystemClock(ZoneOffset.UTC.toZoneId());
    }

    /// The system clock in the default time-zone (`ZoneId.systemDefault()`).
    static Clock systemDefaultZone() nothrow
    {
        return new SystemClock(ZoneId.systemDefault());
    }

    /// The system clock in `zone`.
    static Clock system(ZoneId zone) nothrow
    {
        return new SystemClock(zone);
    }

    /// The system clock in `zone`, truncated to whole milliseconds.
    static Clock tickMillis(ZoneId zone) nothrow
    {
        return new TickClock(system(zone), nanosPerMilli);
    }

    /// The system clock in `zone`, truncated to whole seconds.
    static Clock tickSeconds(ZoneId zone) nothrow
    {
        return new TickClock(system(zone), nanosPerSecond);
    }

    /// The system clock in `zone`, truncated to whole minutes.
    static Clock tickMinutes(ZoneId zone) nothrow
    {
        return new TickClock(system(zone), nanosPerMinute);
    }

    /++
    `baseClock` truncated to multiples of `tickDuration`. A duration of at most one nanosecond returns `baseClock`.
    Throws `NullPointerException` "baseClock", `IllegalArgumentException` "Tick duration must not be negative", or
    "Invalid tick duration" unless the duration is whole milliseconds or divides a second, and `ArithmeticException`
    when it doesn't fit a long of nanoseconds.
    +/
    static Clock tick(Clock baseClock, Duration tickDuration)
    {
        import flint.java.lang.illegalargumentexception : IllegalArgumentException;

        if (baseClock is null)
            throwNull("baseClock");
        if (tickDuration.isNegative())
            throw new IllegalArgumentException("Tick duration must not be negative");
        const tickNanos = tickDuration.toNanos();
        if (tickNanos % 1_000_000 == 0)
        {
            // whole milliseconds
        }
        else if (tickNanos != 0 && 1_000_000_000 % tickNanos == 0)
        {
            // divides a second without remainder
        }
        else
            throw new IllegalArgumentException("Invalid tick duration");
        if (tickNanos <= 1)
            return baseClock;
        return new TickClock(baseClock, tickNanos);
    }

    /// A clock that always reports `fixedInstant` in `zone`.
    static Clock fixed(Instant fixedInstant, ZoneId zone) nothrow
    {
        return new FixedClock(fixedInstant, zone);
    }

    /// `baseClock` shifted by `offsetDuration`; a zero duration returns `baseClock`. Throws `NullPointerException`
    /// "baseClock".
    static Clock offset(Clock baseClock, Duration offsetDuration)
    {
        if (baseClock is null)
            throwNull("baseClock");
        if (offsetDuration.equals(Duration.ofSeconds(0)))
            return baseClock;
        return new OffsetClock(baseClock, offsetDuration);
    }

    /// Java's protected constructor, for subclasses.
    protected this() pure nothrow @nogc
    {
    }

    /// The time-zone that converts this clock's instants to dates and times.
    abstract ZoneId getZone();

    /// This clock in `zone`.
    abstract Clock withZone(ZoneId zone);

    /// The current instant in milliseconds since 1970-01-01T00:00Z.
    long millis()
    {
        return instant().toEpochMilli();
    }

    /// The current instant.
    abstract Instant instant();

    /// Java's `equals`: identity, unless a clock overrides it.
    bool equals(Object obj)
    {
        return obj is this;
    }

    /// Java's `hashCode`: identity-based, unless a clock overrides it.
    int hashCode() nothrow
    {
        return cast(int) super.toHash();
    }

    /// `==` through an `Object` reference calls `equals`.
    override bool opEquals(Object obj)
    {
        return equals(obj);
    }

    /// Associative arrays hash with `hashCode`, consistent with `equals`.
    override size_t toHash() nothrow
    {
        return cast(size_t) cast(uint) hashCode();
    }
    // port:end-hand

    // port:pending java.time.Clock#OFFSET_SEED: a constant whose initializer is not a literal

    // port:pending java.time.Clock#currentInstant(): the body is not written yet (--strip-pending)

    // port:pending java.time.Clock.FixedClock: a nested class (R13)

    // port:pending java.time.Clock.OffsetClock: a nested class (R13)

    // port:pending java.time.Clock.SourceClock: a nested class (R13)

    // port:pending java.time.Clock.SystemClock: a nested class (R13)

    // port:pending java.time.Clock.SystemInstantSource: a nested class (R13)

    // port:pending java.time.Clock.TickClock: a nested class (R13)
}
// port:end

private final class SystemClock : Clock
{
    private ZoneId zone_;
    private long offset_;

    this(ZoneId zone) nothrow
    {
        import flint.engine.aot.clock : currentTimeMillis;

        zone_ = zone;
        offset_ = currentTimeMillis() / 1000 - 1024;
    }

    override ZoneId getZone()
    {
        return zone_;
    }

    override Clock withZone(ZoneId zone)
    {
        return zone == zone_ ? this : new SystemClock(zone);
    }

    override long millis()
    {
        import flint.engine.aot.clock : currentTimeMillis;

        return currentTimeMillis();
    }

    override Instant instant()
    {
        import flint.engine.aot.clock : currentTimeMillis, nanoTimeAdjustment;
        import flint.java.lang.internalerror : InternalError;

        long localOffset = offset_;
        long adjustment = nanoTimeAdjustment(localOffset);
        if (adjustment == -1)
        {
            localOffset = currentTimeMillis() / 1000 - 1024;
            adjustment = nanoTimeAdjustment(localOffset);
            if (adjustment == -1)
                throw new InternalError("Offset " ~ decimal(localOffset) ~ " is not in range");
            offset_ = localOffset;
        }
        return Instant.ofEpochSecond(localOffset, adjustment);
    }

    override bool equals(Object obj)
    {
        auto other = cast(SystemClock) obj;
        return other !is null && zone_ == other.zone_;
    }

    override int hashCode() nothrow
    {
        return zoneHash(zone_) + 1;
    }

    override string toString()
    {
        return "SystemClock[" ~ zone_.toString() ~ "]";
    }
}

private final class FixedClock : Clock
{
    private Instant instant_;
    private ZoneId zone_;

    this(Instant fixedInstant, ZoneId zone) pure nothrow @nogc
    {
        instant_ = fixedInstant;
        zone_ = zone;
    }

    override ZoneId getZone()
    {
        return zone_;
    }

    override Clock withZone(ZoneId zone)
    {
        return zone == zone_ ? this : new FixedClock(instant_, zone);
    }

    override long millis()
    {
        return instant_.toEpochMilli();
    }

    override Instant instant()
    {
        return instant_;
    }

    override bool equals(Object obj)
    {
        auto other = cast(FixedClock) obj;
        return other !is null && instant_.equals(other.instant_) && zone_ == other.zone_;
    }

    override int hashCode() nothrow
    {
        return instant_.hashCode() ^ zoneHash(zone_);
    }

    override string toString()
    {
        return "FixedClock[" ~ instant_.toString() ~ "," ~ zone_.toString() ~ "]";
    }
}

private final class OffsetClock : Clock
{
    private Clock baseClock_;
    private Duration offset_;

    this(Clock baseClock, Duration offset) pure nothrow @nogc
    {
        baseClock_ = baseClock;
        offset_ = offset;
    }

    override ZoneId getZone()
    {
        return baseClock_.getZone();
    }

    override Clock withZone(ZoneId zone)
    {
        return zone == baseClock_.getZone() ? this : new OffsetClock(baseClock_.withZone(zone), offset_);
    }

    override long millis()
    {
        import flint.java.lang.arithmeticexception : ArithmeticException;

        // Java's Math.addExact, written out so this leaf instantiates none of Math's templates.
        const x = baseClock_.millis(), y = offset_.toMillis();
        const sum = x + y;
        if (((x ^ sum) & (y ^ sum)) < 0)
            throw new ArithmeticException("long overflow");
        return sum;
    }

    override Instant instant()
    {
        return baseClock_.instant().plus(offset_);
    }

    override bool equals(Object obj)
    {
        auto other = cast(OffsetClock) obj;
        return other !is null && baseClock_.equals(other.baseClock_) && offset_.equals(other.offset_);
    }

    override int hashCode() nothrow
    {
        return baseClock_.hashCode() ^ durationHash(offset_);
    }

    override string toString()
    {
        import flint.engine.aot.objects : objectToString;

        return "OffsetClock[" ~ objectToString(baseClock_) ~ "," ~ offset_.toString() ~ "]";
    }
}

private final class TickClock : Clock
{
    private Clock baseClock_;
    private long tickNanos_;

    this(Clock baseClock, long tickNanos) pure nothrow @nogc
    {
        baseClock_ = baseClock;
        tickNanos_ = tickNanos;
    }

    override ZoneId getZone()
    {
        return baseClock_.getZone();
    }

    override Clock withZone(ZoneId zone)
    {
        return zone == baseClock_.getZone() ? this : new TickClock(baseClock_.withZone(zone), tickNanos_);
    }

    override long millis()
    {
        const millis = baseClock_.millis();
        return millis - floorMod(millis, tickNanos_ / 1_000_000);
    }

    override Instant instant()
    {
        if (tickNanos_ % 1_000_000 == 0)
        {
            const millis = baseClock_.millis();
            return Instant.ofEpochMilli(millis - floorMod(millis, tickNanos_ / 1_000_000));
        }
        const instant = baseClock_.instant();
        const adjust = floorMod(instant.getNano(), tickNanos_);
        return Instant.ofEpochSecond(instant.getEpochSecond(), instant.getNano() - adjust);
    }

    override bool equals(Object obj)
    {
        auto other = cast(TickClock) obj;
        return other !is null && tickNanos_ == other.tickNanos_ && baseClock_.equals(other.baseClock_);
    }

    override int hashCode() nothrow
    {
        return baseClock_.hashCode() ^ cast(int)(tickNanos_ ^ (tickNanos_ >>> 32));
    }

    override string toString()
    {
        import flint.engine.aot.objects : objectToString;

        return "TickClock[" ~ objectToString(baseClock_) ~ "," ~ Duration.ofNanos(tickNanos_).toString() ~ "]";
    }
}

// Java's Math.floorMod, with its "/ by zero" for a zero divisor.
private long floorMod(long x, long y)
{
    import flint.java.lang.arithmeticexception : ArithmeticException;

    if (y == 0)
        throw new ArithmeticException("/ by zero");
    const r = x % y;
    return (r != 0 && (r ^ y) < 0) ? r + y : r;
}

// Java's ZoneId.hashCode: a ZoneOffset's total seconds, a region's ID hash.
private int zoneHash(ZoneId zone) pure nothrow @nogc
{
    import flint.java.lang.string : stringHashCode;

    return zone.isOffset() ? zone.offset().getTotalSeconds() : stringHashCode(zone.getId());
}

// Java's Duration.hashCode.
private int durationHash(Duration duration) pure nothrow @nogc
{
    const seconds = duration.getSeconds();
    return cast(int)(seconds ^ (seconds >>> 32)) + 51 * duration.getNano();
}

// Java's Long.toString, without instantiating flint.java.lang's formatting templates in this leaf.
private string decimal(long value) pure nothrow
{
    char[20] digits;
    size_t at = digits.length;
    ulong magnitude = value < 0 ? -cast(ulong) value : value;
    do
    {
        digits[--at] = cast(char)('0' + magnitude % 10);
        magnitude /= 10;
    }
    while (magnitude != 0);
    return (value < 0 ? "-" : "") ~ digits[at .. $].idup;
}

pragma(inline, false) private noreturn throwNull(string what) pure
{
    import flint.java.lang.nullpointerexception : NullPointerException;

    throw new NullPointerException(what);
}
