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
import flint.java.io : InputStream;
import flint.java.security.key : Key;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.io : OutputStream;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.KeyStoreSpi sha256:8cc31a96a543090ee8aee9cd9e05e8e2cb5ab96a541f0ef52087750524a839d5
/// This class defines the Service Provider Interface (SPI) for the `KeyStore` class. All the abstract methods in this
/// class must be implemented by each cryptographic service provider who wishes to supply the implementation of a
/// keystore for a particular keystore type.
abstract class KeyStoreSpi
{
    /// Returns the key associated with the given alias, using the given password to recover it. The key must have been
    /// associated with the alias by a call to `setKeyEntry`, or by a call to `setEntry` with a `PrivateKeyEntry` or
    /// `SecretKeyEntry`.
    abstract Key engineGetKey(string alias_, wchar[] password);

    /// Returns the creation date of the entry identified by the given alias.
    abstract Date engineGetCreationDate(string alias_);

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

    // port:pending java.security.KeyStoreSpi#engineGetCertificate(String): type java.security.cert.Certificate is not mapped to a D symbol

    // port:pending java.security.KeyStoreSpi#engineGetCertificateAlias(Certificate): type java.security.cert.Certificate is not mapped to a D symbol

    // port:pending java.security.KeyStoreSpi#engineGetCertificateChain(String): type java.security.cert.Certificate is not mapped to a D symbol

    // port:pending java.security.KeyStoreSpi#engineGetEntry(String,KeyStore.ProtectionParameter): type java.security.KeyStore.Entry is not mapped to a D symbol

    // port:pending java.security.KeyStoreSpi#engineLoad(InputStream,KeyStore.LoadStoreParameter): type java.security.KeyStore.LoadStoreParameter is not mapped to a D symbol

    // port:pending java.security.KeyStoreSpi#engineLoad(KeyStore.LoadStoreParameter): type java.security.KeyStore.LoadStoreParameter is not mapped to a D symbol

    // port:pending java.security.KeyStoreSpi#engineSetCertificateEntry(String,Certificate): type java.security.cert.Certificate is not mapped to a D symbol

    // port:pending java.security.KeyStoreSpi#engineSetEntry(String,KeyStore.Entry,KeyStore.ProtectionParameter): type java.security.KeyStore.Entry is not mapped to a D symbol

    // port:pending java.security.KeyStoreSpi#engineSetKeyEntry(String,Key,char,Certificate): type java.security.cert.Certificate is not mapped to a D symbol

    // port:pending java.security.KeyStoreSpi#engineSetKeyEntry(String,byte,Certificate): type java.security.cert.Certificate is not mapped to a D symbol

    // port:pending java.security.KeyStoreSpi#engineStore(KeyStore.LoadStoreParameter): type java.security.KeyStore.LoadStoreParameter is not mapped to a D symbol
}
// port:end
