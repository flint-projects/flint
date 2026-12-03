// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/// The engine's `SecretKeyFactory` implementations: PBKDF2WithHmac* over the pinned OpenSSL's PBKDF2, with the key
/// class, checks and messages of Temurin's `PBKDF2Core` and `PBKDF2KeyImpl`.
module flint.javax.crypto.internal.secretkeyfactories;

import flint.java.lang.runtimeexception : RuntimeException;
import flint.java.security.ffi.crypto : CryptoStatus, pbkdf2;
import flint.java.security.internal.algorithms : Algorithm, Kind;
import flint.java.security.invalidkeyexception : InvalidKeyException;
import flint.java.security.spec.invalidkeyspecexception : InvalidKeySpecException;
import flint.java.security.spec.keyspec : KeySpec;
import flint.javax.crypto.interfaces.pbekey : PBEKey;
import flint.javax.crypto.secretkey : SecretKey;
import flint.javax.crypto.secretkeyfactoryspi : SecretKeyFactorySpi;
import flint.javax.crypto.spec.pbekeyspec : PBEKeySpec;

@safe:

/// The `SecretKeyFactorySpi` of a `Kind.pbkdf2` table row.
final class EngineSecretKeyFactorySpi : SecretKeyFactorySpi
{
    private immutable(Algorithm)* entry;

    this(immutable(Algorithm)* entry) pure nothrow @nogc
    in (entry.kind == Kind.pbkdf2)
    {
        this.entry = entry;
    }

    protected override SecretKey engineGenerateSecret(KeySpec keySpec)
    {
        auto spec = cast(PBEKeySpec) keySpec;
        if (spec is null)
            throw new InvalidKeySpecException("Only PBEKeySpec is accepted");
        return new Pbkdf2Key(entry, spec);
    }

    protected override SecretKey engineTranslateKey(SecretKey key)
    {
        auto pbe = cast(PBEKey) key;
        if (pbe is null)
            throw new InvalidKeyException("Only PBEKey is accepted");
        if (pbe.getAlgorithm() == entry.name && pbe.getFormat() == "RAW" && cast(Pbkdf2Key) key !is null)
            return key;
        if (pbe.getFormat() != "RAW" || !sameIgnoringCase(pbe.getAlgorithm(), entry.name))
            throw new InvalidKeyException("Only " ~ entry.name ~ " key with RAW format is accepted");
        auto password = pbe.getPassword();
        scope (exit)
            password[] = 0;
        try
            return new Pbkdf2Key(entry, new PBEKeySpec(password, pbe.getSalt(),
                    pbe.getIterationCount(), cast(int)(pbe.getEncoded().length * 8)));
        catch (InvalidKeySpecException e)
            throw new InvalidKeyException("Invalid key component(s)", e);
    }
}

/// `PBKDF2KeyImpl`: the derived key and the inputs it came from.
final class Pbkdf2Key : PBEKey
{
    private immutable(Algorithm)* entry;
    private wchar[] password;
    private byte[] salt;
    private int iterationCount;
    private byte[] key;

    private this(immutable(Algorithm)* entry, PBEKeySpec spec)
    {
        this.entry = entry;
        password = spec.getPassword();
        salt = spec.getSalt();
        if (salt is null)
            throw new InvalidKeySpecException("Salt not found");
        iterationCount = spec.getIterationCount();
        if (iterationCount == 0)
            throw new InvalidKeySpecException("Iteration count not found");
        else if (iterationCount < 0)
            throw new InvalidKeySpecException("Iteration count is negative");
        const keyLength = spec.getKeyLength();
        if (keyLength == 0)
            throw new InvalidKeySpecException("Key length not found");
        else if (keyLength < 0)
            throw new InvalidKeySpecException("Key length is negative");
        auto passwordBytes = utf8(password);
        scope (exit)
            passwordBytes[] = 0;
        key = new byte[keyLength / 8];
        if (key.length != 0 && pbkdf2(entry.nativeName, passwordBytes, cast(const(ubyte)[]) salt,
                iterationCount, cast(ubyte[]) key) != CryptoStatus.ok)
            throw new RuntimeException("Error deriving PBKDF2 keys");
    }

    /// "PBKDF2WithHmacSHA256", for example.
    string getAlgorithm()
    {
        return entry.name;
    }

    string getFormat()
    {
        return "RAW";
    }

    byte[] getEncoded()
    {
        return key.dup;
    }

    wchar[] getPassword()
    {
        return password.length == 0 ? (new wchar[1])[0 .. 0] : password.dup;
    }

    byte[] getSalt()
    {
        return salt.dup;
    }

    int getIterationCount()
    {
        return iterationCount;
    }

    /// Keys are equal when their algorithms match ignoring case and their key bytes are equal.
    override bool opEquals(Object other)
    {
        if (this is other)
            return true;
        auto that = cast(SecretKey) other;
        if (that is null || !sameIgnoringCase(that.getAlgorithm(), getAlgorithm()))
            return false;
        auto thatKey = that.getEncoded();
        scope (exit)
            thatKey[] = 0;
        return thatKey == key;
    }

    /// Java's `PBKDF2KeyImpl.hashCode`.
    override size_t toHash() nothrow
    {
        int retval = 0;
        foreach (i; 1 .. key.length)
            retval += key[i] * cast(int) i;
        int hash;
        foreach (ch; entry.name) // an ASCII table name: its UTF-16 units are its bytes
            hash = 31 * hash + (ch >= 'A' && ch <= 'Z' ? ch + 32 : ch);
        return cast(uint)(retval ^ hash);
    }
}

// The password's UTF-8 bytes, as PBKDF2KeyImpl.getPasswordBytes encodes them (an unpaired surrogate becomes '?').
private ubyte[] utf8(scope const(wchar)[] password) pure nothrow
{
    ubyte[] bytes;
    bytes.reserve(password.length * 3);
    for (size_t i = 0; i < password.length; i++)
    {
        uint cp = password[i];
        if (cp >= 0xD800 && cp <= 0xDBFF && i + 1 < password.length && password[i + 1] >= 0xDC00
                && password[i + 1] <= 0xDFFF)
            cp = 0x10000 + ((cp - 0xD800) << 10) + (password[++i] - 0xDC00);
        else if (cp >= 0xD800 && cp <= 0xDFFF)
            cp = '?';
        if (cp < 0x80)
            bytes ~= cast(ubyte) cp;
        else if (cp < 0x800)
            bytes ~= [cast(ubyte)(0xC0 | cp >> 6), cast(ubyte)(0x80 | cp & 0x3F)];
        else if (cp < 0x10000)
            bytes ~= [
            cast(ubyte)(0xE0 | cp >> 12), cast(ubyte)(0x80 | cp >> 6 & 0x3F),
            cast(ubyte)(0x80 | cp & 0x3F)
        ];
        else
            bytes ~= [
            cast(ubyte)(0xF0 | cp >> 18), cast(ubyte)(0x80 | cp >> 12 & 0x3F),
            cast(ubyte)(0x80 | cp >> 6 & 0x3F), cast(ubyte)(0x80 | cp & 0x3F)
        ];
    }
    return bytes;
}

private bool sameIgnoringCase(scope const(char)[] left, scope const(char)[] right) pure nothrow @nogc
{
    if (left.length != right.length)
        return false;
    foreach (index, ch; left)
    {
        const a = ch >= 'A' && ch <= 'Z' ? ch + 32 : ch;
        const b = right[index] >= 'A' && right[index] <= 'Z' ? right[index] + 32 : right[index];
        if (a != b)
            return false;
    }
    return true;
}

@("PBKDF2: RFC 6070 and RFC 7914 test vectors")
unittest
{
    import flint.java.security.internal.algorithms : lookup, ServiceType;

    static byte[] derive(string algorithm, string password, string salt, int iterations, int bits)
    {
        auto spi = new EngineSecretKeyFactorySpi(lookup(ServiceType.secretKeyFactory, algorithm));
        wchar[] chars;
        foreach (wchar unit; password)
            chars ~= unit;
        return spi.engineGenerateSecret(new PBEKeySpec(chars, cast(byte[]) salt.dup, iterations, bits)).getEncoded();
    }

    static string hex(scope const(byte)[] bytes)
    {
        enum digits = "0123456789abcdef";
        string text;
        foreach (value; bytes)
            text ~= [digits[(value >> 4) & 15], digits[value & 15]];
        return text;
    }

    version (FlintNativeOpenssl)
    {
        // RFC 6070, iterations 1 and 4096.
        assert(hex(derive("PBKDF2WithHmacSHA1", "password", "salt", 1,
                160)) == "0c60c80f961f0e71f3a9b524af6012062fe037a6");
        assert(hex(derive("PBKDF2WithHmacSHA1", "password", "salt", 4096,
                160)) == "4b007901b765489abead49d926f721d065a429c1");
        // RFC 7914 section 11.
        assert(hex(derive("PBKDF2WithHmacSHA256", "passwd", "salt", 1, 512)) == "55ac046e56e3089fec1691c22544b605"
                ~ "f94185216dde0465e68b9d57c20dacbc49ca9cccf179b645991664b39d77ef317c71b845b1e30bd509112041d3a19783");
        auto key = cast(PBEKey) new EngineSecretKeyFactorySpi(lookup(ServiceType.secretKeyFactory,
                "PBKDF2WithHmacSHA256")).engineGenerateSecret(new PBEKeySpec("pw"w.dup, [1, 2], 3, 128));
        assert(key.getAlgorithm() == "PBKDF2WithHmacSHA256" && key.getFormat() == "RAW");
        assert(key.getIterationCount() == 3 && key.getSalt() == [1, 2] && key.getPassword() == "pw"w);
        assert(key.getEncoded().length == 16);
    }
}

@("PBKDF2: Java's key-spec checks")
unittest
{
    import flint.java.security.internal.algorithms : lookup, ServiceType;
    import std.exception : collectException;

    auto spi = new EngineSecretKeyFactorySpi(lookup(ServiceType.secretKeyFactory, "PBKDF2WithHmacSHA256"));
    assert(collectException!InvalidKeySpecException(spi.engineGenerateSecret(null))
            .msg == "Only PBEKeySpec is accepted");
    assert(collectException!InvalidKeySpecException(spi.engineGenerateSecret(new PBEKeySpec("pw"w.dup)))
            .msg == "Salt not found");
    assert(collectException!InvalidKeySpecException(spi.engineGenerateSecret(new PBEKeySpec("pw"w.dup,
            [1], 1))).msg == "Key length not found");
}
