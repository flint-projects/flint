/*
 * Copyright (c) 1996, 2020, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.sql/share/classes/java/sql/
// Timestamp.java
// Modified by the Flint authors.

/// The Java type `java.sql.Timestamp`.
module flint.java.sql.timestamp;

import flint.java.util.date : Date;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.internal.nullcheck : throwNullPointerException;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.sql.Timestamp sha256:8d421347ce3b950560d30b090c5e5b10f46efd97288fbd47d421120d662973a0
/// <P>A thin wrapper around `java.util.Date` that allows the JDBC API to identify this as an SQL `TIMESTAMP` value. It
/// adds the ability to hold the SQL `TIMESTAMP` fractional seconds value, by allowing the specification of fractional
/// seconds to a precision of nanoseconds. A Timestamp also provides formatting and parsing operations to support the
/// JDBC escape syntax for timestamp values. The precision of a Timestamp object is calculated to be either: `19`, which
/// is the number of characters in yyyy-mm-dd hh:mm:ss `20 + s`, which is the number of characters in the yyyy-mm-dd
/// hh:mm:ss.[fff...] and `s` represents the scale of the given Timestamp, its fractional seconds precision.
/// <P><B>Note:</B> This type is a composite of a `java.util.Date` and a separate nanoseconds value. Only integral
/// seconds are stored in the `java.util.Date` component. The fractional seconds - the nanos - are separate. The
/// `Timestamp.equals(Object)` method never returns `true` when passed an object that isn't an instance of
/// `java.sql.Timestamp`, because the nanos component of a date is unknown. As a result, the `Timestamp.equals(Object)`
/// method is not symmetric with respect to the `java.util.Date.equals(Object)` method. Also, the `hashCode` method uses
/// the underlying `java.util.Date` implementation and therefore does not include nanos in its computation. <P> Due to
/// the differences between the `Timestamp` class and the `java.util.Date` class mentioned above, it is recommended that
/// code not view `Timestamp` values generically as an instance of `java.util.Date`. The inheritance relationship
/// between `Timestamp` and `java.util.Date` really denotes implementation inheritance, and not type inheritance.
class Timestamp : Date
{
    private int nanos;
    private enum int MILLIS_PER_SECOND = 1000;

    alias after = Date.after;
    alias before = Date.before;
    alias compareTo = Date.compareTo;
    alias equals = Date.equals;

    /// Constructs a `Timestamp` object using a milliseconds time value. The integral seconds are stored in the
    /// underlying date value; the fractional seconds are stored in the `nanos` field of the `Timestamp` object.
    this(long time)
    {
        // port:translated java.sql.Timestamp#<init>(long): B2 B3 B4 B5 B7 B9 B12 B14 B23 B34
        super((time / 1000) * 1000);
        nanos = cast(int)((time % 1000) * 1_000_000);
        if (nanos < 0)
        {
            nanos = 1_000_000_000 + nanos;
            super.setTime(((time / 1000) - 1) * 1000);
        }
    }

    /// Sets this `Timestamp` object to represent a point in time that is `time` milliseconds after January 1, 1970
    /// 00:00:00 GMT.
    override void setTime(long time)
    {
        // port:translated java.sql.Timestamp#setTime(long): B2 B3 B4 B5 B7 B9 B12 B14 B34
        super.setTime((time / 1000) * 1000);
        nanos = cast(int)((time % 1000) * 1_000_000);
        if (nanos < 0)
        {
            nanos = 1_000_000_000 + nanos;
            super.setTime(((time / 1000) - 1) * 1000);
        }
    }

    /// Gets this `Timestamp` object's `nanos` value.
    int getNanos() const pure nothrow @nogc
    {
        return this.nanos;
    }

    /// Sets this `Timestamp` object's `nanos` field to the given value.
    void setNanos(int n)
    {
        // port:translated java.sql.Timestamp#setNanos(int): B2 B3 B5 B7 B9 B11
        if ((n > 999_999_999) || (n < 0))
        {
            throw new IllegalArgumentException("nanos > 999999999 or < 0");
        }
        nanos = n;
    }

    /// Tests to see if this `Timestamp` object is equal to the given `Timestamp` object.
    bool equals(Timestamp ts)
    {
        // port:translated java.sql.Timestamp#equals(Timestamp): B1 B2 B3 B5 B7 B12 B26 B34
        if (super.equals(ts))
        {
            if (ts is null)
                throwNullPointerException();
            if (nanos == ts.nanos)
            {
                return true;
            }
            else
            {
                return false;
            }
        }
        else
        {
            return false;
        }
    }

    /// Indicates whether this `Timestamp` object is earlier than the given `Timestamp` object.
    bool before(Timestamp ts)
    {
        // port:translated java.sql.Timestamp#before(Timestamp): B1 B2 B3 B5 B12
        return compareTo(ts) < 0;
    }

    /// Indicates whether this `Timestamp` object is later than the given `Timestamp` object.
    bool after(Timestamp ts)
    {
        // port:translated java.sql.Timestamp#after(Timestamp): B1 B2 B3 B5 B12
        return compareTo(ts) > 0;
    }

    /// Compares this `Timestamp` object to the given `Timestamp` object.
    int compareTo(Timestamp ts)
    {
        // port:translated java.sql.Timestamp#compareTo(Timestamp): B1 B2 B3 B4 B5 B6 B7 B8 B12 B22 B26
        long thisTime = getTime();
        if (ts is null)
            throwNullPointerException();
        long anotherTime = ts.getTime();
        int i = ((thisTime < anotherTime) ? (-1) : ((thisTime == anotherTime) ? 0 : 1));
        if (i == 0)
        {
            if (ts is null)
                throwNullPointerException();
            if (nanos > ts.nanos)
            {
                return 1;
            }
            else
            {
                if (ts is null)
                    throwNullPointerException();
                if (nanos < ts.nanos)
                {
                    return -1;
                }
            }
        }
        return i;
    }

    // port:pending java.sql.Timestamp#<init>(int,int,int,int,int,int,int): the body is not written yet (--strip-pending)

    // port:pending java.sql.Timestamp#compareTo(java.util.Date): the body is not written yet (--strip-pending)

    // port:pending java.sql.Timestamp#equals(java.lang.Object): the body is not written yet (--strip-pending)

    // port:pending java.sql.Timestamp#from(Instant): the body is not written yet (--strip-pending)

    // port:pending java.sql.Timestamp#getTime(): the body is not written yet (--strip-pending)

    // port:pending java.sql.Timestamp#hashCode(): the body is not written yet (--strip-pending)

    // port:pending java.sql.Timestamp#toInstant(): the body is not written yet (--strip-pending)

    // port:pending java.sql.Timestamp#toLocalDateTime(): the body is not written yet (--strip-pending)

    // port:pending java.sql.Timestamp#toString(): the body is not written yet (--strip-pending)

    // port:pending java.sql.Timestamp#valueOf(LocalDateTime): the body is not written yet (--strip-pending)

    // port:pending java.sql.Timestamp#valueOf(String): the body is not written yet (--strip-pending)
}

@("port:oracle java.sql.Timestamp#<init>(long)")
unittest
{
    {
        auto made = new Timestamp(0L);
        assert(made.getNanos() == 0);
    }
    {
        auto made = new Timestamp(1L);
        assert(made.getNanos() == 1_000_000);
    }
    {
        auto made = new Timestamp((-1L));
        assert(made.getNanos() == 999_000_000);
    }
    {
        auto made = new Timestamp(2L);
        assert(made.getNanos() == 2_000_000);
    }
    {
        auto made = new Timestamp(31L);
        assert(made.getNanos() == 31_000_000);
    }
    {
        auto made = new Timestamp(32L);
        assert(made.getNanos() == 32_000_000);
    }
    {
        auto made = new Timestamp(63L);
        assert(made.getNanos() == 63_000_000);
    }
    {
        auto made = new Timestamp(64L);
        assert(made.getNanos() == 64_000_000);
    }
    {
        auto made = new Timestamp(1000L);
        assert(made.getNanos() == 0);
    }
    {
        auto made = new Timestamp(2_147_483_647L);
        assert(made.getNanos() == 647_000_000);
    }
    {
        auto made = new Timestamp((-2_147_483_648L));
        assert(made.getNanos() == 352_000_000);
    }
    {
        auto made = new Timestamp(9_223_372_036_854_775_807L);
        assert(made.getNanos() == 807_000_000);
    }
    {
        auto made = new Timestamp(long.min);
        assert(made.getNanos() == 192_000_000);
    }
    {
        auto made = new Timestamp(1_099_511_627_776L);
        assert(made.getNanos() == 776_000_000);
    }
    {
        auto made = new Timestamp((-1_099_511_627_776L));
        assert(made.getNanos() == 224_000_000);
    }
    {
        auto made = new Timestamp(81_985_529_216_486_895L);
        assert(made.getNanos() == 895_000_000);
    }
    {
        auto made = new Timestamp(999L);
        assert(made.getNanos() == 999_000_000);
    }
    {
        auto made = new Timestamp(1001L);
        assert(made.getNanos() == 1_000_000);
    }
    {
        auto made = new Timestamp(999_999L);
        assert(made.getNanos() == 999_000_000);
    }
    {
        auto made = new Timestamp(1_000_000L);
        assert(made.getNanos() == 0);
    }
    {
        auto made = new Timestamp(1_000_001L);
        assert(made.getNanos() == 1_000_000);
    }
    {
        auto made = new Timestamp(999_999_999L);
        assert(made.getNanos() == 999_000_000);
    }
    {
        auto made = new Timestamp(1_000_000_000L);
        assert(made.getNanos() == 0);
    }
    {
        auto made = new Timestamp(1_000_000_001L);
        assert(made.getNanos() == 1_000_000);
    }
}

@("port:oracle java.sql.Timestamp#after(Timestamp)")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, Timestamp)];
    storage[] = __traits(initSymbol, Timestamp)[];
    auto self = cast(Timestamp) storage.ptr; // no constructor: the body never reads it
    assert(threw!NullPointerException(collectException(self.Timestamp.after(cast(Timestamp) null))));
    assert(!self.Timestamp.after(new Timestamp(1L)));
}

@("port:oracle java.sql.Timestamp#before(Timestamp)")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, Timestamp)];
    storage[] = __traits(initSymbol, Timestamp)[];
    auto self = cast(Timestamp) storage.ptr; // no constructor: the body never reads it
    assert(threw!NullPointerException(collectException(self.Timestamp.before(cast(Timestamp) null))));
    assert(self.Timestamp.before(new Timestamp(1L)));
}

@("port:oracle java.sql.Timestamp#compareTo(Timestamp)")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, Timestamp)];
    storage[] = __traits(initSymbol, Timestamp)[];
    auto self = cast(Timestamp) storage.ptr; // no constructor: the body never reads it
    assert(threw!NullPointerException(collectException(self.Timestamp.compareTo(cast(Timestamp) null))));
    assert(self.Timestamp.compareTo(new Timestamp(1L)) == (-1));
}

@("port:oracle java.sql.Timestamp#equals(Timestamp)")
unittest
{
    assert(!new Timestamp(0L).equals(cast(Timestamp) null));
    assert(!new Timestamp(0L).equals(new Timestamp(1L)));
    assert(!new Timestamp(1L).equals(cast(Timestamp) null));
    assert(new Timestamp(1L).equals(new Timestamp(1L)));
    assert(!new Timestamp((-1L)).equals(cast(Timestamp) null));
    assert(!new Timestamp((-1L)).equals(new Timestamp(1L)));
    assert(!new Timestamp(2L).equals(cast(Timestamp) null));
    assert(!new Timestamp(2L).equals(new Timestamp(1L)));
    assert(!new Timestamp(31L).equals(cast(Timestamp) null));
    assert(!new Timestamp(31L).equals(new Timestamp(1L)));
    assert(!new Timestamp(32L).equals(cast(Timestamp) null));
    assert(!new Timestamp(32L).equals(new Timestamp(1L)));
    assert(!new Timestamp(63L).equals(cast(Timestamp) null));
    assert(!new Timestamp(63L).equals(new Timestamp(1L)));
    assert(!new Timestamp(64L).equals(cast(Timestamp) null));
    assert(!new Timestamp(64L).equals(new Timestamp(1L)));
    assert(!new Timestamp(1000L).equals(cast(Timestamp) null));
    assert(!new Timestamp(1000L).equals(new Timestamp(1L)));
    assert(!new Timestamp(2_147_483_647L).equals(cast(Timestamp) null));
    assert(!new Timestamp(2_147_483_647L).equals(new Timestamp(1L)));
    assert(!new Timestamp((-2_147_483_648L)).equals(cast(Timestamp) null));
    assert(!new Timestamp((-2_147_483_648L)).equals(new Timestamp(1L)));
    assert(!new Timestamp(9_223_372_036_854_775_807L).equals(cast(Timestamp) null));
    assert(!new Timestamp(9_223_372_036_854_775_807L).equals(new Timestamp(1L)));
    assert(!new Timestamp(long.min).equals(cast(Timestamp) null));
    assert(!new Timestamp(long.min).equals(new Timestamp(1L)));
    assert(!new Timestamp(1_099_511_627_776L).equals(cast(Timestamp) null));
    assert(!new Timestamp(1_099_511_627_776L).equals(new Timestamp(1L)));
    assert(!new Timestamp((-1_099_511_627_776L)).equals(cast(Timestamp) null));
    assert(!new Timestamp((-1_099_511_627_776L)).equals(new Timestamp(1L)));
    assert(!new Timestamp(81_985_529_216_486_895L).equals(cast(Timestamp) null));
    assert(!new Timestamp(81_985_529_216_486_895L).equals(new Timestamp(1L)));
}

@("port:oracle java.sql.Timestamp#setNanos(int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    new Timestamp(0L).setNanos(0);
    new Timestamp(1L).setNanos(1);
    assert(threw!IllegalArgumentException(collectException(new Timestamp((-1L)).setNanos((-1)))));
    new Timestamp(2L).setNanos(2);
    new Timestamp(31L).setNanos(3);
    new Timestamp(32L).setNanos(7);
    new Timestamp(63L).setNanos(10);
    new Timestamp(64L).setNanos(31);
    new Timestamp(1000L).setNanos(32);
    new Timestamp(2_147_483_647L).setNanos(63);
    new Timestamp((-2_147_483_648L)).setNanos(64);
    new Timestamp(9_223_372_036_854_775_807L).setNanos(100);
    assert(threw!IllegalArgumentException(collectException(new Timestamp(long.min).setNanos((-100)))));
    new Timestamp(1_099_511_627_776L).setNanos(255);
    new Timestamp((-1_099_511_627_776L)).setNanos(256);
    new Timestamp(81_985_529_216_486_895L).setNanos(1000);
    new Timestamp(999_999_998L).setNanos(65_535);
    new Timestamp(999_999_999L).setNanos(65_536);
    assert(threw!IllegalArgumentException(collectException(new Timestamp(1_000_000_000L).setNanos(2_147_483_647))));
    assert(threw!IllegalArgumentException(collectException(new Timestamp(0L).setNanos(int.min))));
    assert(threw!IllegalArgumentException(collectException(new Timestamp(1L).setNanos(2_147_483_646))));
    assert(threw!IllegalArgumentException(collectException(new Timestamp((-1L)).setNanos((-2_147_483_647)))));
    new Timestamp(2L).setNanos(305_419_896);
    assert(threw!IllegalArgumentException(collectException(new Timestamp(31L).setNanos((-305_419_896)))));
    new Timestamp(32L).setNanos(999_999_998);
    new Timestamp(63L).setNanos(999_999_999);
    assert(threw!IllegalArgumentException(collectException(new Timestamp(64L).setNanos(1_000_000_000))));
    assert(threw!IllegalArgumentException(collectException(new Timestamp(999_999_998L).setNanos(int.min))));
    new Timestamp(long.min).setNanos(32);
    new Timestamp(999_999_999L).setNanos(3);
    new Timestamp(long.min).setNanos(65_536);
    new Timestamp(999_999_998L).setNanos(7);
    new Timestamp(1000L).setNanos(1000);
    assert(threw!IllegalArgumentException(collectException(new Timestamp((-2_147_483_648L)).setNanos(int.min))));
    new Timestamp(2L).setNanos(1000);
    new Timestamp((-1_099_511_627_776L)).setNanos(65_536);
    assert(threw!IllegalArgumentException(collectException(new Timestamp((-1L)).setNanos(2_147_483_646))));
    new Timestamp(9_223_372_036_854_775_807L).setNanos(65_536);
    new Timestamp(9_223_372_036_854_775_807L).setNanos(999_999_998);
    new Timestamp(long.min).setNanos(32);
    new Timestamp((-1L)).setNanos(100);
    new Timestamp(81_985_529_216_486_895L).setNanos(999_999_999);
    new Timestamp(31L).setNanos(255);
    assert(threw!IllegalArgumentException(collectException(new Timestamp(1_099_511_627_776L).setNanos(2_147_483_646))));
    new Timestamp(63L).setNanos(0);
    new Timestamp(1_099_511_627_776L).setNanos(999_999_998);
    new Timestamp(0L).setNanos(1);
    new Timestamp(9_223_372_036_854_775_807L).setNanos(305_419_896);
}

@("port:oracle java.sql.Timestamp#setTime(long)")
unittest
{
    new Timestamp(0L).setTime(0L);
    new Timestamp(1L).setTime(1L);
    new Timestamp((-1L)).setTime((-1L));
    new Timestamp(2L).setTime(2L);
    new Timestamp(31L).setTime(31L);
    new Timestamp(32L).setTime(32L);
    new Timestamp(63L).setTime(63L);
    new Timestamp(64L).setTime(64L);
    new Timestamp(1000L).setTime(1000L);
    new Timestamp(2_147_483_647L).setTime(2_147_483_647L);
    new Timestamp((-2_147_483_648L)).setTime((-2_147_483_648L));
    new Timestamp(9_223_372_036_854_775_807L).setTime(9_223_372_036_854_775_807L);
    new Timestamp(long.min).setTime(long.min);
    new Timestamp(1_099_511_627_776L).setTime(1_099_511_627_776L);
    new Timestamp((-1_099_511_627_776L)).setTime((-1_099_511_627_776L));
    new Timestamp(81_985_529_216_486_895L).setTime(81_985_529_216_486_895L);
    new Timestamp(999L).setTime(999L);
    new Timestamp(1001L).setTime(1001L);
    new Timestamp(999_999L).setTime(999_999L);
    new Timestamp(1_000_000L).setTime(1_000_000L);
    new Timestamp(1_000_001L).setTime(1_000_001L);
    new Timestamp(999_999_999L).setTime(999_999_999L);
    new Timestamp(1_000_000_000L).setTime(1_000_000_000L);
    new Timestamp(1_000_000_001L).setTime(1_000_000_001L);
    new Timestamp(999_999_999L).setTime(0L);
    new Timestamp((-1_099_511_627_776L)).setTime(0L);
    new Timestamp(1_000_000L).setTime(1_000_000L);
    new Timestamp(1_099_511_627_776L).setTime(1_000_000L);
    new Timestamp((-1L)).setTime(1_000_000_001L);
    new Timestamp(2_147_483_647L).setTime(1000L);
    new Timestamp(999_999_999L).setTime(long.min);
    new Timestamp(1_000_000_001L).setTime(9_223_372_036_854_775_807L);
    new Timestamp(32L).setTime((-1L));
    new Timestamp(2_147_483_647L).setTime(999_999L);
    new Timestamp(63L).setTime(999L);
    new Timestamp(1L).setTime(1000L);
    new Timestamp(1_099_511_627_776L).setTime(1_000_000_001L);
    new Timestamp(31L).setTime(999_999L);
    new Timestamp(1_000_000L).setTime((-1L));
    new Timestamp(64L).setTime(31L);
    new Timestamp(32L).setTime(long.min);
    new Timestamp((-1_099_511_627_776L)).setTime(1001L);
    new Timestamp(1_000_000L).setTime((-1_099_511_627_776L));
    new Timestamp(0L).setTime(2_147_483_647L);
    new Timestamp(1_000_001L).setTime(64L);
    new Timestamp(999L).setTime(0L);
    new Timestamp(long.min).setTime(1_000_000_000L);
    new Timestamp(64L).setTime(999_999_999L);
}
// port:end
