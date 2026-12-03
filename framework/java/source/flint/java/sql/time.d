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
// Time.java
// Modified by the Flint authors.

/// The Java type `java.sql.Time`.
module flint.java.sql.time;

import flint.java.util.date : Date;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.sql.Time sha256:5a2dbfaf2e756205e5c48fcc94454ed6969e12262a346709c1512654bfbb04f6
/// <P>A thin wrapper around the `java.util.Date` class that allows the JDBC API to identify this as an SQL `TIME`
/// value. The `Time` class adds formatting and parsing operations to support the JDBC escape syntax for time values.
/// The date components should be set to the "zero epoch" value of January 1, 1970 and should not be accessed.
class Time : Date
{
    /// Constructs a `Time` object using a milliseconds time value.
    this(long time)
    {
        super(time);
    }

    /// Sets a `Time` object using a milliseconds time value.
    override void setTime(long time)
    {
        // port:translated java.sql.Time#setTime(long): B3 B12 B34
        super.setTime(time);
    }

    // port:pending java.sql.Time#<init>(int,int,int): the body is not written yet (--strip-pending)

    // port:pending java.sql.Time#getDate(): the body is not written yet (--strip-pending)

    // port:pending java.sql.Time#getDay(): the body is not written yet (--strip-pending)

    // port:pending java.sql.Time#getMonth(): the body is not written yet (--strip-pending)

    // port:pending java.sql.Time#getYear(): the body is not written yet (--strip-pending)

    // port:pending java.sql.Time#setDate(int): the body is not written yet (--strip-pending)

    // port:pending java.sql.Time#setMonth(int): the body is not written yet (--strip-pending)

    // port:pending java.sql.Time#setYear(int): the body is not written yet (--strip-pending)

    // port:pending java.sql.Time#toInstant(): the body is not written yet (--strip-pending)

    // port:pending java.sql.Time#toLocalTime(): the body is not written yet (--strip-pending)

    // port:pending java.sql.Time#toString(): the body is not written yet (--strip-pending)

    // port:pending java.sql.Time#valueOf(LocalTime): the body is not written yet (--strip-pending)

    // port:pending java.sql.Time#valueOf(String): the body is not written yet (--strip-pending)
}

@("port:oracle java.sql.Time#setTime(long)")
unittest
{
    new Time(0L).setTime(0L);
    new Time(1L).setTime(1L);
    new Time((-1L)).setTime((-1L));
    new Time(2L).setTime(2L);
    new Time(31L).setTime(31L);
    new Time(32L).setTime(32L);
    new Time(63L).setTime(63L);
    new Time(64L).setTime(64L);
    new Time(1000L).setTime(1000L);
    new Time(2_147_483_647L).setTime(2_147_483_647L);
    new Time((-2_147_483_648L)).setTime((-2_147_483_648L));
    new Time(9_223_372_036_854_775_807L).setTime(9_223_372_036_854_775_807L);
    new Time(long.min).setTime(long.min);
    new Time(1_099_511_627_776L).setTime(1_099_511_627_776L);
    new Time((-1_099_511_627_776L)).setTime((-1_099_511_627_776L));
    new Time(81_985_529_216_486_895L).setTime(81_985_529_216_486_895L);
    new Time(long.min).setTime(0L);
    new Time(64L).setTime(63L);
    new Time((-2_147_483_648L)).setTime(2L);
    new Time((-1_099_511_627_776L)).setTime(64L);
    new Time(31L).setTime(1_099_511_627_776L);
    new Time(32L).setTime(64L);
    new Time(2L).setTime(1000L);
    new Time((-1L)).setTime((-2_147_483_648L));
    new Time((-1_099_511_627_776L)).setTime(64L);
    new Time((-1_099_511_627_776L)).setTime(0L);
    new Time(1_099_511_627_776L).setTime(63L);
    new Time(long.min).setTime(1000L);
    new Time(1L).setTime(2L);
    new Time(63L).setTime((-1L));
    new Time(31L).setTime(1_099_511_627_776L);
    new Time((-1L)).setTime((-1L));
    new Time(63L).setTime(31L);
    new Time(81_985_529_216_486_895L).setTime(64L);
    new Time(long.min).setTime(81_985_529_216_486_895L);
    new Time(0L).setTime(0L);
    new Time((-2_147_483_648L)).setTime(2_147_483_647L);
    new Time((-1_099_511_627_776L)).setTime(64L);
    new Time(0L).setTime(2L);
    new Time((-2_147_483_648L)).setTime(1000L);
    new Time(31L).setTime(63L);
    new Time((-2_147_483_648L)).setTime(9_223_372_036_854_775_807L);
    new Time(1_099_511_627_776L).setTime(long.min);
    new Time(2L).setTime(64L);
    new Time(2L).setTime(1000L);
    new Time(1_099_511_627_776L).setTime(2L);
    new Time(long.min).setTime(2_147_483_647L);
    new Time(32L).setTime(63L);
}
// port:end
