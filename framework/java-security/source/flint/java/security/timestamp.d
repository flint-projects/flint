/*
 * Copyright (c) 2003, 2024, Oracle and/or its affiliates. All rights reserved.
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
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/
// Timestamp.java
// Modified by the Flint authors.

/// The Java type `java.security.Timestamp`.
module flint.java.security.timestamp;

import flint.java.security.cert.certpath : CertPath;
import flint.java.util.date : Date;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.internal.nullcheck : throwNullPointerException;
import flint.java.lang.javaobject : JavaObject;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.Timestamp sha256:2955211d2b59ac4b49373404650e8920eb1bf45b0050ab8d7304291e27551b1a
/// This class encapsulates information about a signed timestamp. It is immutable. It includes the timestamp's date and
/// time as well as information about the Timestamping Authority (TSA) which generated and signed the timestamp.
final class Timestamp
{
    private Date timestamp;
    private CertPath signerCertPath;
    private int myhash = -1;

    /// Constructs a `Timestamp`.
    this(Date timestamp, CertPath signerCertPath)
    {
        // port:translated java.security.Timestamp#<init>(Date,CertPath): B3 B7 B9 B11 B12 B22
        if (isNull(timestamp, signerCertPath))
        {
            throw new NullPointerException();
        }
        if (timestamp is null)
            throwNullPointerException();
        this.timestamp = new Date(timestamp.getTime());
        this.signerCertPath = signerCertPath;
    }

    /// Returns the date and time when the `Timestamp` was generated.
    Date getTimestamp()
    {
        // port:translated java.security.Timestamp#getTimestamp(): B1 B3 B12 B22
        if (timestamp is null)
            throwNullPointerException();
        return new Date(timestamp.getTime());
    }

    /// Returns the certificate path for the Timestamping Authority.
    CertPath getSignerCertPath() pure nothrow @nogc
    {
        return this.signerCertPath;
    }

    private static bool isNull(Date d, CertPath c) pure nothrow @nogc
    {
        // port:translated java.security.Timestamp#isNull(Date,CertPath): B1 B2 B3 B5
        return ((d is null) || (c is null));
    }

    // port:pending java.security.Timestamp#equals(Object): the body is not written yet (--strip-pending)

    // port:pending java.security.Timestamp#hashCode(): the body is not written yet (--strip-pending)

    // port:pending java.security.Timestamp#readObject(ObjectInputStream): type java.io.ObjectInputStream is excluded (jvm-platform)

    // port:pending java.security.Timestamp#toString(): the body is not written yet (--strip-pending)
}

@("port:oracle java.security.Timestamp#<init>(Date,CertPath)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!NullPointerException(collectException(new Timestamp(cast(Date) null, cast(CertPath) null))));
    assert(threw!NullPointerException(collectException(new Timestamp(new Date(), cast(CertPath) null))));
}

@("port:oracle java.security.Timestamp#getTimestamp()")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    {
        auto thrown = collectException(new Timestamp(cast(Date) null, cast(CertPath) null).getTimestamp());
        assert(threw!NullPointerException(thrown));
    }
    assert(threw!NullPointerException(collectException(new Timestamp(new Date(), cast(CertPath) null).getTimestamp())));
}

@("port:oracle java.security.Timestamp#isNull(Date,CertPath)")
unittest
{
    assert(Timestamp.isNull(cast(Date) null, cast(CertPath) null));
    assert(Timestamp.isNull(new Date(), cast(CertPath) null));
}
// port:end
