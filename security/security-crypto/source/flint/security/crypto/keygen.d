// Ported from spring-security 7.2.0: crypto/src/main/java/org/springframework/security/crypto/keygen/KeyGenerators.java
/*
 * Copyright 2004-present the original author or authors.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      https://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */
// Modified by the Flint authors.
/*
 * Also ports BytesKeyGenerator, StringKeyGenerator, SecureRandomBytesKeyGenerator and
 * HexEncodingStringKeyGenerator from the same package.
 */

/// Secure random byte and string key generators.
module flint.security.crypto.keygen;

import core.atomic : MemoryOrder, atomicStore;
import flint.conc : fillSecureRandom;
import flint.java.lang.illegalstateexception : IllegalStateException;

@safe:

/// Generates a byte-array key.
interface BytesKeyGenerator
{
    /// The length of each generated key in bytes.
    int getKeyLength();

    /// Generate a key.
    ubyte[] generateKey();
}

/// Generates a string key.
interface StringKeyGenerator
{
    /// Generate a key.
    string generateKey();
}

/// Factories for OS-backed secure random key generators.
struct KeyGenerators
{
    /// Generate a fresh eight-byte key on each call.
    static BytesKeyGenerator secureRandom()
    {
        return new SecureRandomBytesKeyGenerator;
    }

    /// Generate an eight-byte key encoded as sixteen lowercase hex characters.
    static StringKeyGenerator string()
    {
        return new HexEncodingStringKeyGenerator;
    }
}

private enum defaultKeyLength = 8;

private final class SecureRandomBytesKeyGenerator : BytesKeyGenerator
{
    override int getKeyLength() pure nothrow @nogc
    {
        return defaultKeyLength;
    }

    override ubyte[] generateKey()
    {
        auto key = new ubyte[defaultKeyLength];
        fillKey(key);
        return key;
    }
}

private final class HexEncodingStringKeyGenerator : StringKeyGenerator
{
    override string generateKey()
    {
        ubyte[defaultKeyLength] key;
        char[defaultKeyLength * 2] encoded;
        fillKey(key[]);
        scope (exit)
        {
            clearKey(key[]);
            clearKey(cast(ubyte[]) encoded[]);
        }

        enum digits = "0123456789abcdef";
        foreach (index, value; key)
        {
            encoded[index * 2] = digits[value >> 4];
            encoded[index * 2 + 1] = digits[value & 0x0f];
        }
        return encoded[].idup;
    }
}

private void fillKey(scope ubyte[] key)
{
    const result = fillSecureRandom(key);
    if (result.code)
    {
        clearKey(key);
        throw new IllegalStateException(result.message);
    }
}

private void clearKey(scope ubyte[] key) nothrow @nogc
{
    // Retain the stores after the temporary key buffer's last read.
    foreach (ref value; key)
        atomicStore!(MemoryOrder.raw)(value, cast(ubyte) 0);
}
