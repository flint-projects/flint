/*
 * Copyright (c) 1998, 2022, Oracle and/or its affiliates. All rights reserved.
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
// KeyStoreSpi.java
// Modified by the Flint authors.

/// The Java type `java.security.KeyStoreSpi`.
module flint.java.security.keystorespi;

import flint.java.util.date : Date;
import flint.java.util.enumeration : Enumeration;
import flint.java.security.key : Key;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.security.cert.certificate : Certificate;
import flint.java.io.inputstream : InputStream;
import flint.java.io.outputstream : OutputStream;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.KeyStoreSpi sha256:935e00ba0e9a3f6e98f63e545b1a294d2d1db6cb576e1615b0212d4d7012f6ca
/// This class defines the Service Provider Interface (SPI) for the `KeyStore` class. All the abstract methods in this
/// class must be implemented by each cryptographic service provider who wishes to supply the implementation of a
/// keystore for a particular keystore type.
abstract class KeyStoreSpi
{
    /// Returns the key associated with the given alias, using the given password to recover it. The key must have been
    /// associated with the alias by a call to `setKeyEntry`, or by a call to `setEntry` with a `PrivateKeyEntry` or
    /// `SecretKeyEntry`.
    abstract Key engineGetKey(string alias_, wchar[] password);

    /// Returns the certificate chain associated with the given alias. The certificate chain must have been associated
    /// with the alias by a call to `setKeyEntry`, or by a call to `setEntry` with a `PrivateKeyEntry`.
    abstract Certificate[] engineGetCertificateChain(string alias_);

    /// Returns the certificate associated with the given alias. If the given alias name identifies an entry created by
    /// a call to `setCertificateEntry`, or created by a call to `setEntry` with a `TrustedCertificateEntry`, then the
    /// trusted certificate contained in that entry is returned. If the given alias name identifies an entry created by
    /// a call to `setKeyEntry`, or created by a call to `setEntry` with a `PrivateKeyEntry`, then the first element of
    /// the certificate chain in that entry (if a chain exists) is returned.
    abstract Certificate engineGetCertificate(string alias_);

    /// Returns the creation date of the entry identified by the given alias.
    abstract Date engineGetCreationDate(string alias_);

    /// Assigns the given key to the given alias, protecting it with the given password. If the given key is of type
    /// `java.security.PrivateKey`, it must be accompanied by a certificate chain certifying the corresponding public
    /// key. If the given alias already exists, the keystore information associated with it is overridden by the given
    /// key (and possibly certificate chain).
    abstract void engineSetKeyEntry(string alias_, Key key, wchar[] password, Certificate[] chain);

    /// Assigns the given key (that has already been protected) to the given alias. If the protected key is of type
    /// `java.security.PrivateKey`, it must be accompanied by a certificate chain certifying the corresponding public
    /// key. If the given alias already exists, the keystore information associated with it is overridden by the given
    /// key (and possibly certificate chain).
    abstract void engineSetKeyEntry(string alias_, byte[] key, Certificate[] chain);

    /// Assigns the given certificate to the given alias. If the given alias identifies an existing entry created by a
    /// call to `setCertificateEntry`, or created by a call to `setEntry` with a `TrustedCertificateEntry`, the trusted
    /// certificate in the existing entry is overridden by the given certificate.
    abstract void engineSetCertificateEntry(string alias_, Certificate cert);

    /// Deletes the entry identified by the given alias from this keystore.
    abstract void engineDeleteEntry(string alias_);

    /// Lists all the alias names of this keystore.
    abstract Enumeration!string engineAliases();

    /// Checks if the given alias exists in this keystore.
    abstract bool engineContainsAlias(string alias_);

    /// Retrieves the number of entries in this keystore.
    abstract int engineSize();

    /// Returns `true` if the entry identified by the given alias was created by a call to `setKeyEntry`, or created by
    /// a call to `setEntry` with a `PrivateKeyEntry` or a `SecretKeyEntry`.
    abstract bool engineIsKeyEntry(string alias_);

    /// Returns `true` if the entry identified by the given alias was created by a call to `setCertificateEntry`, or
    /// created by a call to `setEntry` with a `TrustedCertificateEntry`.
    abstract bool engineIsCertificateEntry(string alias_);

    /// Returns the (alias) name of the first keystore entry whose certificate matches the given certificate. This
    /// method attempts to match the given certificate with each keystore entry. If the entry being considered was
    /// created by a call to `setCertificateEntry`, or created by a call to `setEntry` with a `TrustedCertificateEntry`,
    /// then the given certificate is compared to that entry's certificate. If the entry being considered was created by
    /// a call to `setKeyEntry`, or created by a call to `setEntry` with a `PrivateKeyEntry`, then the given certificate
    /// is compared to the first element of that entry's certificate chain.
    abstract string engineGetCertificateAlias(Certificate cert);

    /// Stores this keystore to the given output stream, and protects its integrity with the given password.
    abstract void engineStore(OutputStream stream, wchar[] password);

    /// Loads the keystore from the given input stream. A password may be given to unlock the keystore (e.g. the
    /// keystore resides on a hardware token device), or to check the integrity of the keystore data. If a password is
    /// not given for integrity checking, then integrity checking is not performed.
    abstract void engineLoad(InputStream stream, wchar[] password);

    /// Probes the specified input stream to determine whether it contains a keystore that is supported by this
    /// implementation, or not.
    bool engineProbe(InputStream stream)
    {
        // port:translated java.security.KeyStoreSpi#engineProbe(InputStream): B1 B2 B3 B5 B7 B11
        if (stream is null)
        {
            throw new NullPointerException("input stream must not be null");
        }
        return false;
    }

    // port:pending java.security.KeyStoreSpi#engineEntryInstanceOf(String,Class): Class<?> needs a plan choice (R4: ClassRef or RuntimeClassRef)

    // port:pending java.security.KeyStoreSpi#engineGetAttributes(String): type java.security.KeyStore.Entry.Attribute is not mapped to a D symbol

    // port:pending java.security.KeyStoreSpi#engineGetEntry(String,KeyStore.ProtectionParameter): type java.security.KeyStore.Entry is not mapped to a D symbol

    // port:pending java.security.KeyStoreSpi#engineLoad(InputStream,KeyStore.LoadStoreParameter): type java.security.KeyStore.LoadStoreParameter is not mapped to a D symbol

    // port:pending java.security.KeyStoreSpi#engineLoad(KeyStore.LoadStoreParameter): type java.security.KeyStore.LoadStoreParameter is not mapped to a D symbol

    // port:pending java.security.KeyStoreSpi#engineSetEntry(String,KeyStore.Entry,KeyStore.ProtectionParameter): type java.security.KeyStore.Entry is not mapped to a D symbol

    // port:pending java.security.KeyStoreSpi#engineStore(KeyStore.LoadStoreParameter): type java.security.KeyStore.LoadStoreParameter is not mapped to a D symbol
}

@("port:oracle java.security.KeyStoreSpi#engineProbe(InputStream)")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, KeyStoreSpi)];
    storage[] = __traits(initSymbol, KeyStoreSpi)[];
    auto self = cast(KeyStoreSpi) storage.ptr; // no constructor: the body never reads it
    assert(threw!NullPointerException(collectException(self.KeyStoreSpi.engineProbe(cast(InputStream) null))));
}
// port:end
