/*
 * Copyright (c) 1997, 2022, Oracle and/or its affiliates. All rights reserved.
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
// KeyStore.java
// Modified by the Flint authors.

/// The Java type `java.security.KeyStore`.
module flint.java.security.keystore;

import flint.java.util.date : Date;
import flint.java.util.enumeration : Enumeration;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.security.key : Key;
import flint.java.security.keystoreexception : KeyStoreException;
import flint.java.security.keystorespi : KeyStoreSpi;
import flint.java.security.provider : Provider;
import flint.java.security.cert.certificate : Certificate;
import flint.java.io.file : File;
import flint.java.io.inputstream : InputStream;
import flint.java.io.outputstream : OutputStream;
import flint.java.internal.nullcheck : throwNullPointerException;
import flint.java.security.privatekey : PrivateKey;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.KeyStore sha256:a88434161c367f6f4562efc765184a3bbcb0729080ff010457b7388676e1c57b
/// This class represents a storage facility for cryptographic keys and certificates. A `KeyStore` manages different
/// types of entries. Each type of entry implements the `KeyStore.Entry` interface. Three basic `KeyStore.Entry`
/// implementations are provided: KeyStore.PrivateKeyEntry This type of entry holds a cryptographic `PrivateKey`, which
/// is optionally stored in a protected format to prevent unauthorized access. It is also accompanied by a certificate
/// chain for the corresponding public key. Private keys and certificate chains are used by a given entity for
/// self-authentication. Applications for this authentication include software distribution organizations which sign JAR
/// files as part of releasing and/or licensing software. KeyStore.SecretKeyEntry This type of entry holds a
/// cryptographic `SecretKey`, which is optionally stored in a protected format to prevent unauthorized access.
/// KeyStore.TrustedCertificateEntry This type of entry contains a single public key `Certificate` belonging to another
/// party. It is called a trusted certificate because the keystore owner trusts that the public key in the certificate
/// indeed belongs to the identity identified by the subject (owner) of the certificate. This type of entry can be used
/// to authenticate other parties. Each entry in a keystore is identified by an "alias" string. In the case of private
/// keys and their associated certificate chains, these strings distinguish among the different ways in which the entity
/// may authenticate itself. For example, the entity may authenticate itself using different certificate authorities, or
/// using different public key algorithms. Whether aliases are case-sensitive is implementation dependent. In order to
/// avoid problems, it is recommended not to use aliases in a KeyStore that only differ in case. Whether keystores are
/// persistent, and the mechanisms used by the keystore if it is persistent, are not specified here. This allows use of
/// a variety of techniques for protecting sensitive (e.g., private or secret) keys. Smart cards or other integrated
/// cryptographic engines (SafeKeyper) are one option, and simpler mechanisms such as files may also be used (in a
/// variety of formats). Typical ways to request a `KeyStore` object include specifying an existing keystore file,
/// relying on the default type and providing a specific keystore type. To specify an existing keystore file: // get
/// keystore password char[] password = getPassword(); // probe the keystore file and load the keystore entries KeyStore
/// ks = KeyStore.getInstance(new File("keyStoreName"), password); The system will probe the specified file to determine
/// its keystore type and return a keystore implementation with its entries already loaded. When this approach is used
/// there is no need to call the keystore's `char[]) load` method. To rely on the default type: KeyStore ks =
/// KeyStore.getInstance(KeyStore.getDefaultType()); The system will return a keystore implementation for the default
/// type. To provide a specific keystore type: KeyStore ks = KeyStore.getInstance("JKS"); The system will return the
/// most preferred implementation of the specified keystore type available in the environment. Before a keystore can be
/// accessed, it must be `char[]) loaded` (unless it was already loaded during instantiation). KeyStore ks =
/// KeyStore.getInstance(KeyStore.getDefaultType()); // get user password and file input stream char[] password =
/// getPassword(); try (FileInputStream fis = new FileInputStream("keyStoreName")) { ks.load(fis, password); } To create
/// an empty keystore using the above `load` method, pass `null` as the `InputStream` argument. Once the keystore has
/// been loaded, it is possible to read existing entries from the keystore, or to write new entries into the keystore:
/// KeyStore.PasswordProtection protParam = new KeyStore.PasswordProtection(password); try (FileOutputStream fos = new
/// FileOutputStream("newKeyStoreName")) { // get my private key KeyStore.PrivateKeyEntry pkEntry =
/// (KeyStore.PrivateKeyEntry) ks.getEntry("privateKeyAlias", protParam); PrivateKey myPrivateKey =
/// pkEntry.getPrivateKey(); // save my secret key javax.crypto.SecretKey mySecretKey; KeyStore.SecretKeyEntry skEntry =
/// new KeyStore.SecretKeyEntry(mySecretKey); ks.setEntry("secretKeyAlias", skEntry, protParam); // store away the
/// keystore ks.store(fos, password); } finally { protParam.destroy(); } Note that although the same password may be
/// used to load the keystore, to protect the private key entry, to protect the secret key entry, and to store the
/// keystore (as is shown in the sample code above), different passwords or other protection parameters may also be
/// used. Every implementation of the Java platform is required to support the following standard `KeyStore` type:
/// `PKCS12` This type is described in the <a href= "{@docRoot}/../specs/security/standard-names.html#keystore-types">
/// KeyStore section</a> of the Java Security Standard Algorithm Names Specification. Consult the release documentation
/// for your implementation to see if any other types are supported.
class KeyStore
{
    private enum string KEYSTORE_TYPE = "keystore.type";
    private string type;
    private Provider provider;
    private KeyStoreSpi keyStoreSpi;
    private bool initialized;

    @disable this();

    private string getProviderName()
    {
        // port:translated java.security.KeyStore#getProviderName(): B1 B2 B3 B5 B6 B12 B22 B36
        return (provider is null) ? "(no provider)" : ((provider is null)
                ? throwNullPointerException() : provider).getName();
    }

    /// Returns the provider of this keystore.
    final Provider getProvider() pure nothrow @nogc
    {
        return this.provider;
    }

    /// Returns the type of this keystore.
    final string getType() const pure nothrow @nogc
    {
        return this.type;
    }

    /// Returns the key associated with the given alias, using the given password to recover it. The key must have been
    /// associated with the alias by a call to `setKeyEntry`, or by a call to `setEntry` with a `PrivateKeyEntry` or
    /// `SecretKeyEntry`.
    final Key getKey(string alias_, wchar[] password)
    {
        // port:translated java.security.KeyStore#getKey(String,char[]): B1 B2 B3 B5 B7 B11 B12 B22
        if (!initialized)
        {
            throw new KeyStoreException("Uninitialized keystore");
        }
        if (keyStoreSpi is null)
            throwNullPointerException();
        return keyStoreSpi.engineGetKey(alias_, password);
    }

    /// Returns the certificate chain associated with the given alias. The certificate chain must have been associated
    /// with the alias by a call to `setKeyEntry`, or by a call to `setEntry` with a `PrivateKeyEntry`.
    final Certificate[] getCertificateChain(string alias_)
    {
        // port:translated java.security.KeyStore#getCertificateChain(String): B1 B2 B3 B5 B7 B11 B12 B22
        if (!initialized)
        {
            throw new KeyStoreException("Uninitialized keystore");
        }
        if (keyStoreSpi is null)
            throwNullPointerException();
        return keyStoreSpi.engineGetCertificateChain(alias_);
    }

    /// Returns the certificate associated with the given alias. If the given alias name identifies an entry created by
    /// a call to `setCertificateEntry`, or created by a call to `setEntry` with a `TrustedCertificateEntry`, then the
    /// trusted certificate contained in that entry is returned. If the given alias name identifies an entry created by
    /// a call to `setKeyEntry`, or created by a call to `setEntry` with a `PrivateKeyEntry`, then the first element of
    /// the certificate chain in that entry is returned.
    final Certificate getCertificate(string alias_)
    {
        // port:translated java.security.KeyStore#getCertificate(String): B1 B2 B3 B5 B7 B11 B12 B22
        if (!initialized)
        {
            throw new KeyStoreException("Uninitialized keystore");
        }
        if (keyStoreSpi is null)
            throwNullPointerException();
        return keyStoreSpi.engineGetCertificate(alias_);
    }

    /// Returns the creation date of the entry identified by the given alias.
    final Date getCreationDate(string alias_)
    {
        // port:translated java.security.KeyStore#getCreationDate(String): B1 B2 B3 B5 B7 B11 B12 B22
        if (!initialized)
        {
            throw new KeyStoreException("Uninitialized keystore");
        }
        if (keyStoreSpi is null)
            throwNullPointerException();
        return keyStoreSpi.engineGetCreationDate(alias_);
    }

    /// Assigns the given key to the given alias, protecting it with the given password. If the given key is of type
    /// `java.security.PrivateKey`, it must be accompanied by a certificate chain certifying the corresponding public
    /// key. If the given alias already exists, the keystore information associated with it is overridden by the given
    /// key (and possibly certificate chain).
    final void setKeyEntry(string alias_, Key key, wchar[] password, Certificate[] chain)
    {
        // port:translated java.security.KeyStore#setKeyEntry(String,Key,char[],Certificate[]): B2 B3 B5 B7 B11 B12 B19 B22 B25 B32
        if (!initialized)
        {
            throw new KeyStoreException("Uninitialized keystore");
        }
        if (((cast(PrivateKey) key) !is null) && ((chain is null) || ((cast(int) chain.length) == 0)))
        {
            throw new IllegalArgumentException("Private key must be accompanied by certificate chain");
        }
        if (keyStoreSpi is null)
            throwNullPointerException();
        keyStoreSpi.engineSetKeyEntry(alias_, key, password, chain);
    }

    /// Assigns the given key (that has already been protected) to the given alias. If the protected key is of type
    /// `java.security.PrivateKey`, it must be accompanied by a certificate chain certifying the corresponding public
    /// key. If the underlying keystore implementation is of type `jks`, `key` must be encoded as an
    /// `EncryptedPrivateKeyInfo` as defined in the PKCS #8 standard. If the given alias already exists, the keystore
    /// information associated with it is overridden by the given key (and possibly certificate chain).
    final void setKeyEntry(string alias_, byte[] key, Certificate[] chain)
    {
        // port:translated java.security.KeyStore#setKeyEntry(String,byte[],Certificate[]): B2 B3 B5 B7 B11 B12 B22
        if (!initialized)
        {
            throw new KeyStoreException("Uninitialized keystore");
        }
        if (keyStoreSpi is null)
            throwNullPointerException();
        keyStoreSpi.engineSetKeyEntry(alias_, key, chain);
    }

    /// Assigns the given trusted certificate to the given alias. If the given alias identifies an existing entry
    /// created by a call to `setCertificateEntry`, or created by a call to `setEntry` with a `TrustedCertificateEntry`,
    /// the trusted certificate in the existing entry is overridden by the given certificate.
    final void setCertificateEntry(string alias_, Certificate cert)
    {
        // port:translated java.security.KeyStore#setCertificateEntry(String,Certificate): B2 B3 B5 B7 B11 B12 B22
        if (!initialized)
        {
            throw new KeyStoreException("Uninitialized keystore");
        }
        if (keyStoreSpi is null)
            throwNullPointerException();
        keyStoreSpi.engineSetCertificateEntry(alias_, cert);
    }

    /// Deletes the entry identified by the given alias from this keystore.
    final void deleteEntry(string alias_)
    {
        // port:translated java.security.KeyStore#deleteEntry(String): B2 B3 B5 B7 B11 B12 B22
        if (!initialized)
        {
            throw new KeyStoreException("Uninitialized keystore");
        }
        if (keyStoreSpi is null)
            throwNullPointerException();
        keyStoreSpi.engineDeleteEntry(alias_);
    }

    /// Lists all the alias names of this keystore.
    final Enumeration!string aliases()
    {
        // port:translated java.security.KeyStore#aliases(): B1 B2 B3 B5 B7 B11 B12 B22
        if (!initialized)
        {
            throw new KeyStoreException("Uninitialized keystore");
        }
        if (keyStoreSpi is null)
            throwNullPointerException();
        return keyStoreSpi.engineAliases();
    }

    /// Checks if the given alias exists in this keystore.
    final bool containsAlias(string alias_)
    {
        // port:translated java.security.KeyStore#containsAlias(String): B1 B2 B3 B5 B7 B11 B12 B22
        if (!initialized)
        {
            throw new KeyStoreException("Uninitialized keystore");
        }
        if (keyStoreSpi is null)
            throwNullPointerException();
        return keyStoreSpi.engineContainsAlias(alias_);
    }

    /// Retrieves the number of entries in this keystore.
    final int size()
    {
        // port:translated java.security.KeyStore#size(): B1 B2 B3 B5 B7 B11 B12 B22
        if (!initialized)
        {
            throw new KeyStoreException("Uninitialized keystore");
        }
        if (keyStoreSpi is null)
            throwNullPointerException();
        return keyStoreSpi.engineSize();
    }

    /// Returns `true` if the entry identified by the given alias was created by a call to `setKeyEntry`, or created by
    /// a call to `setEntry` with a `PrivateKeyEntry` or a `SecretKeyEntry`.
    final bool isKeyEntry(string alias_)
    {
        // port:translated java.security.KeyStore#isKeyEntry(String): B1 B2 B3 B5 B7 B11 B12 B22
        if (!initialized)
        {
            throw new KeyStoreException("Uninitialized keystore");
        }
        if (keyStoreSpi is null)
            throwNullPointerException();
        return keyStoreSpi.engineIsKeyEntry(alias_);
    }

    /// Returns `true` if the entry identified by the given alias was created by a call to `setCertificateEntry`, or
    /// created by a call to `setEntry` with a `TrustedCertificateEntry`.
    final bool isCertificateEntry(string alias_)
    {
        // port:translated java.security.KeyStore#isCertificateEntry(String): B1 B2 B3 B5 B7 B11 B12 B22
        if (!initialized)
        {
            throw new KeyStoreException("Uninitialized keystore");
        }
        if (keyStoreSpi is null)
            throwNullPointerException();
        return keyStoreSpi.engineIsCertificateEntry(alias_);
    }

    /// Returns the (alias) name of the first keystore entry whose certificate matches the given certificate. This
    /// method attempts to match the given certificate with each keystore entry. If the entry being considered was
    /// created by a call to `setCertificateEntry`, or created by a call to `setEntry` with a `TrustedCertificateEntry`,
    /// then the given certificate is compared to that entry's certificate. If the entry being considered was created by
    /// a call to `setKeyEntry`, or created by a call to `setEntry` with a `PrivateKeyEntry`, then the given certificate
    /// is compared to the first element of that entry's certificate chain.
    final string getCertificateAlias(Certificate cert)
    {
        // port:translated java.security.KeyStore#getCertificateAlias(Certificate): B1 B2 B3 B5 B7 B11 B12 B22
        if (!initialized)
        {
            throw new KeyStoreException("Uninitialized keystore");
        }
        if (keyStoreSpi is null)
            throwNullPointerException();
        return keyStoreSpi.engineGetCertificateAlias(cert);
    }

    /// Stores this keystore to the given output stream, and protects its integrity with the given password.
    final void store(OutputStream stream, wchar[] password)
    {
        // port:translated java.security.KeyStore#store(OutputStream,char[]): B2 B3 B5 B7 B11 B12 B22
        if (!initialized)
        {
            throw new KeyStoreException("Uninitialized keystore");
        }
        if (keyStoreSpi is null)
            throwNullPointerException();
        keyStoreSpi.engineStore(stream, password);
    }

    /// Loads this keystore from the given input stream. A password may be given to unlock the keystore (e.g. the
    /// keystore resides on a hardware token device), or to check the integrity of the keystore data. If a password is
    /// not given for integrity checking, then integrity checking is not performed. In order to create an empty
    /// keystore, or if the keystore cannot be initialized from a stream, pass `null` as the `stream` argument. Note
    /// that if this keystore has already been loaded, it is reinitialized and loaded again from the given input stream.
    final void load(InputStream stream, wchar[] password)
    {
        // port:translated java.security.KeyStore#load(InputStream,char[]): B2 B3 B9 B12 B22
        if (keyStoreSpi is null)
            throwNullPointerException();
        keyStoreSpi.engineLoad(stream, password);
        initialized = true;
    }

    // port:pending java.security.KeyStore#<init>(KeyStoreSpi,Provider,String): the body is not written yet (--strip-pending)

    // port:pending java.security.KeyStore#entryInstanceOf(String,Class): Class<?> needs a plan choice (R4: ClassRef or RuntimeClassRef)

    // port:pending java.security.KeyStore#getAttributes(String): type java.security.KeyStore.Entry.Attribute is not mapped to a D symbol

    // port:pending java.security.KeyStore#getDefaultType(): the body is not written yet (--strip-pending)

    // port:pending java.security.KeyStore#getEntry(String,ProtectionParameter): type java.security.KeyStore.Entry is not mapped to a D symbol

    // port:pending java.security.KeyStore#getInstance(File,LoadStoreParameter): type java.security.KeyStore.LoadStoreParameter is not mapped to a D symbol

    // port:pending java.security.KeyStore#getInstance(File,char[]): the body is not written yet (--strip-pending)

    // port:pending java.security.KeyStore#getInstance(File,char[],LoadStoreParameter,boolean): type java.security.KeyStore.LoadStoreParameter is not mapped to a D symbol

    // port:pending java.security.KeyStore#getInstance(String): the body is not written yet (--strip-pending)

    // port:pending java.security.KeyStore#getInstance(String,Provider): the body is not written yet (--strip-pending)

    // port:pending java.security.KeyStore#getInstance(String,String): the body is not written yet (--strip-pending)

    // port:pending java.security.KeyStore#kdebug: a constant whose initializer is not a literal

    // port:pending java.security.KeyStore#load(LoadStoreParameter): type java.security.KeyStore.LoadStoreParameter is not mapped to a D symbol

    // port:pending java.security.KeyStore#pdebug: a constant whose initializer is not a literal

    // port:pending java.security.KeyStore#setEntry(String,Entry,ProtectionParameter): type java.security.KeyStore.Entry is not mapped to a D symbol

    // port:pending java.security.KeyStore#skipDebug: a constant whose initializer is not a literal

    // port:pending java.security.KeyStore#store(LoadStoreParameter): type java.security.KeyStore.LoadStoreParameter is not mapped to a D symbol

    // port:pending java.security.KeyStore.Builder: a nested class (R13)

    // port:pending java.security.KeyStore.CallbackHandlerProtection: a nested class (R13)

    // port:pending java.security.KeyStore.Entry: a nested interface (R13)

    // port:pending java.security.KeyStore.LoadStoreParameter: a nested interface (R13)

    // port:pending java.security.KeyStore.PasswordProtection: a nested class (R13)

    // port:pending java.security.KeyStore.PrivateKeyEntry: a nested class (R13)

    // port:pending java.security.KeyStore.ProtectionParameter: a nested interface (R13)

    // port:pending java.security.KeyStore.SecretKeyEntry: a nested class (R13)

    // port:pending java.security.KeyStore.SimpleLoadStoreParameter: a nested class (R13)

    // port:pending java.security.KeyStore.TrustedCertificateEntry: a nested class (R13)
}

@("port:oracle java.security.KeyStore#aliases()")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, KeyStore)];
    storage[] = __traits(initSymbol, KeyStore)[];
    auto self = cast(KeyStore) storage.ptr; // no constructor: the body never reads it
    assert(threw!KeyStoreException(collectException(self.KeyStore.aliases())));
}

@("port:oracle java.security.KeyStore#getProviderName()")
@system unittest
{
    auto storage = new void[__traits(classInstanceSize, KeyStore)];
    storage[] = __traits(initSymbol, KeyStore)[];
    auto self = cast(KeyStore) storage.ptr; // no constructor: the body never reads it
    assert(self.KeyStore.getProviderName() == "(no provider)");
}
// port:end
