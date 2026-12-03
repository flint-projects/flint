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
// SignatureSpi.java
// Modified by the Flint authors.

/// The Java type `java.security.SignatureSpi`.
module flint.java.security.signaturespi;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.security.algorithmparameters : AlgorithmParameters;
import flint.java.nio.bytebuffer : ByteBuffer;
import flint.java.security.invalidalgorithmparameterexception : InvalidAlgorithmParameterException;
import flint.java.security.privatekey : PrivateKey;
import flint.java.security.publickey : PublicKey;
import flint.java.security.securerandom : SecureRandom;
import flint.java.security.signatureexception : SignatureException;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.internal.arrays : checkSize;
import flint.engine.aot.any : Any;
import flint.java.lang.arrayindexoutofboundsexception : ArrayIndexOutOfBoundsException;
import flint.java.lang.negativearraysizeexception : NegativeArraySizeException;
import flint.java.lang.nullpointerexception : NullPointerException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.SignatureSpi sha256:07999caf9a1189189e56577e17221a3bde179619285d0079fc87d9e1718e84ef
/// This class defines the Service Provider Interface (SPI) for the `Signature` class, which is used to provide the
/// functionality of a digital signature algorithm. Digital signatures are used for authentication and integrity
/// assurance of digital data. All the abstract methods in this class must be implemented by each cryptographic service
/// provider who wishes to supply the implementation of a particular signature algorithm.
abstract class SignatureSpi
{
    /// Application-specified source of randomness.
    protected SecureRandom appRandom = null;

    /// Initializes this `Signature` object with the specified public key for verification operations.
    protected abstract void engineInitVerify(PublicKey publicKey);

    /// Initializes this `Signature` object with the specified public key for verification operations.
    package void engineInitVerify(PublicKey publicKey, AlgorithmParameterSpec params)
    {
        // port:body java.security.SignatureSpi#engineInitVerify(PublicKey,AlgorithmParameterSpec)
        if (params !is null)
        {
            try
                engineSetParameter(params);
            catch (UnsupportedOperationException usoe)
                throw new InvalidAlgorithmParameterException(usoe);
        }
        engineInitVerify(publicKey);
        // port:end-body
    }

    /// Initializes this `Signature` object with the specified private key for signing operations.
    protected abstract void engineInitSign(PrivateKey privateKey);

    /// Initializes this `Signature` object with the specified private key and source of randomness for signing
    /// operations. This concrete method has been added to this previously-defined abstract class. (For backwards
    /// compatibility, it cannot be abstract.)
    protected void engineInitSign(PrivateKey privateKey, SecureRandom random)
    {
        // port:body java.security.SignatureSpi#engineInitSign(PrivateKey,SecureRandom)
        this.appRandom = random;
        engineInitSign(privateKey);
        // port:end-body
    }

    /// Initializes this `Signature` object with the specified private key and source of randomness for signing
    /// operations. This concrete method has been added to this previously-defined abstract class. (For backwards
    /// compatibility, it cannot be abstract.)
    package void engineInitSign(PrivateKey privateKey, AlgorithmParameterSpec params, SecureRandom random)
    {
        // port:body java.security.SignatureSpi#engineInitSign(PrivateKey,AlgorithmParameterSpec,SecureRandom)
        if (params !is null)
        {
            try
                engineSetParameter(params);
            catch (UnsupportedOperationException usoe)
                throw new InvalidAlgorithmParameterException(usoe);
        }
        engineInitSign(privateKey, random);
        // port:end-body
    }

    /// Updates the data to be signed or verified using the specified byte.
    protected abstract void engineUpdate(byte b);

    /// Updates the data to be signed or verified, using the specified array of bytes, starting at the specified offset.
    protected abstract void engineUpdate(byte[] b, int off, int len);

    /// Updates the data to be signed or verified using the specified ByteBuffer. Processes the `data.remaining()` bytes
    /// starting at `data.position()`. Upon return, the buffer's position will be equal to its limit; its limit will not
    /// have changed.
    protected void engineUpdate(ByteBuffer input)
    {
        // port:body java.security.SignatureSpi#engineUpdate(ByteBuffer)
        import flint.java.security.providerexception : ProviderException;
        import flint.java.internal.nullcheck : throwNullPointerException;

        if (input is null) // R8: Java dereferences it first, so it throws NullPointerException
            throwNullPointerException();
        if (!input.hasRemaining())
            return;
        try
        {
            if (input.hasArray())
            {
                auto b = input.array();
                const ofs = input.arrayOffset();
                const pos = input.position();
                const lim = input.limit();
                engineUpdate(b, ofs + pos, lim - pos);
                input.position(lim);
            }
            else
            {
                int len = input.remaining();
                // JCAUtil.getTempArraySize: at most 4096 bytes.
                auto b = new byte[len < 4096 ? len : 4096];
                while (len > 0)
                {
                    const chunk = len < cast(int) b.length ? len : cast(int) b.length;
                    input.get(b, 0, chunk);
                    engineUpdate(b, 0, chunk);
                    len -= chunk;
                }
            }
        }
        catch (SignatureException e)
            throw new ProviderException("update() failed", e);
        // port:end-body
    }

    /// Returns the signature bytes of all the data updated so far. The format of the signature depends on the
    /// underlying signature scheme.
    protected abstract byte[] engineSign();

    /// Finishes this signature operation and stores the resulting signature bytes in the provided buffer `outbuf`,
    /// starting at `offset`. The format of the signature depends on the underlying signature scheme. The signature
    /// implementation is reset to its initial state (the state it was in after a call to one of the `engineInitSign`
    /// methods) and can be reused to generate further signatures with the same private key. This method should be
    /// abstract, but we leave it concrete for binary compatibility. Knowledgeable providers should override this
    /// method.
    protected int engineSign(byte[] outbuf, int offset, int len)
    {
        // port:body java.security.SignatureSpi#engineSign(byte[],int,int)
        auto sig = engineSign();
        if (len < sig.length)
            throw new SignatureException("partial signatures not returned");
        if (cast(long) outbuf.length - offset < sig.length)
            throw new SignatureException("insufficient space in the output buffer to store the " ~ "signature");
        outbuf[offset .. offset + sig.length] = sig[];
        return cast(int) sig.length;
        // port:end-body
    }

    /// Verifies the passed-in signature.
    protected abstract bool engineVerify(byte[] sigBytes);

    /// Verifies the passed-in signature in the specified array of bytes, starting at the specified offset. Note:
    /// Subclasses should overwrite the default implementation.
    protected bool engineVerify(byte[] sigBytes, int offset, int length)
    {
        // port:body java.security.SignatureSpi#engineVerify(byte[],int,int)
        import flint.java.internal.arrays : checkIndex;

        // Java allocates `new byte[length]`, then copies through System.arraycopy: a negative length throws
        // NegativeArraySizeException and a bad offset or length ArrayIndexOutOfBoundsException (with Flint's index
        // message, not HotSpot's arraycopy one); a null array is empty (R26).
        checkSize(length);
        const last = cast(long) offset + length;
        if (offset < 0 || last > sigBytes.length)
            checkIndex(offset < 0 ? offset : cast(int)(last < int.max ? last : int.max), sigBytes.length);
        return engineVerify(sigBytes[offset .. offset + length].dup);
        // port:end-body
    }

    /// Sets the specified algorithm parameter to the specified value. This method supplies a general-purpose mechanism
    /// through which it is possible to set the various parameters of this object. A parameter may be any settable
    /// parameter for the algorithm, such as a parameter size, or a source of random bits for signature generation (if
    /// appropriate), or an indication of whether to perform a specific but optional computation. A uniform
    /// algorithm-specific naming scheme for each parameter is desirable but left unspecified at this time.
    deprecated protected abstract void engineSetParameter(string param, Any value);

    /// Initializes this `Signature` object with the specified parameter values.
    protected void engineSetParameter(AlgorithmParameterSpec params)
    {
        // port:translated java.security.SignatureSpi#engineSetParameter(AlgorithmParameterSpec): B11
        throw new UnsupportedOperationException();
    }

    /// Returns the parameters used with this `Signature` object. The returned parameters may be the same that were used
    /// to initialize this `Signature` object, or may contain additional default or random parameter values used by the
    /// underlying signature scheme. If the required parameters were not supplied and can be generated by the
    /// `Signature` object, the generated parameters are returned; otherwise `null` is returned. However, if the
    /// signature scheme does not support returning the parameters as `AlgorithmParameters`, `null` is always returned.
    protected AlgorithmParameters engineGetParameters()
    {
        // port:translated java.security.SignatureSpi#engineGetParameters(): B11
        throw new UnsupportedOperationException();
    }

    /// Gets the value of the specified algorithm parameter. This method supplies a general-purpose mechanism through
    /// which it is possible to get the various parameters of this object. A parameter may be any settable parameter for
    /// the algorithm, such as a parameter size, or a source of random bits for signature generation (if appropriate),
    /// or an indication of whether to perform a specific but optional computation. A uniform algorithm-specific naming
    /// scheme for each parameter is desirable but left unspecified at this time.
    deprecated protected abstract Any engineGetParameter(string param);

    /// Returns a clone if the implementation is cloneable.
    Any clone()
    {
        // port:body java.security.SignatureSpi#clone()
        import flint.java.lang.clonenotsupportedexception : CloneNotSupportedException;

        // Cloneable is not a D base (P2): no SignatureSpi is Cloneable, so Java's else branch applies.
        throw new CloneNotSupportedException();
        // port:end-body
    }
}

@("port:oracle java.security.SignatureSpi#engineGetParameters()")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, SignatureSpi)];
    storage[] = __traits(initSymbol, SignatureSpi)[];
    auto self = cast(SignatureSpi) storage.ptr; // no constructor: the body never reads it
    assert(threw!UnsupportedOperationException(collectException(self.SignatureSpi.engineGetParameters())));
}

@("port:oracle java.security.SignatureSpi#engineSetParameter(AlgorithmParameterSpec)")
@system unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    auto storage = new void[__traits(classInstanceSize, SignatureSpi)];
    storage[] = __traits(initSymbol, SignatureSpi)[];
    auto self = cast(SignatureSpi) storage.ptr; // no constructor: the body never reads it
    {
        auto thrown = collectException(self.SignatureSpi.engineSetParameter(cast(AlgorithmParameterSpec) null));
        assert(threw!UnsupportedOperationException(thrown));
    }
}

@("port:oracle java.security.SignatureSpi#engineUpdate(ByteBuffer)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import std.typecons : BlackHole;

    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineUpdate(cast(ByteBuffer) null));
        assert(threw!NullPointerException(thrown));
    }
}

@("port:oracle java.security.SignatureSpi#engineVerify(byte[],int,int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import std.typecons : BlackHole;

    // R26: 11 recorded case(s) with an empty array, where Java tells it from null, are not replayed.
    // R26: 19 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[1], (-1), (-1)));
        assert(threw!NegativeArraySizeException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[0, 1, -1], 2, 2));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[127, -128], 3, 3));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[1], 31, 31));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[0, 1, -1], 32, 32));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[127, -128], 63, 63));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[1], (-100), (-100)));
        assert(threw!NegativeArraySizeException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[0, 1, -1], 255, 255));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[127, -128], 256, 256));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[1], 65_536, 65_536));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[127, -128], int.min, int.min));
        assert(threw!NegativeArraySizeException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[], (-2_147_483_647), (-2_147_483_647)));
        assert(threw!NegativeArraySizeException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[1], 305_419_896, 305_419_896));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[0, 1, -1], (-305_419_896), (-305_419_896)));
        assert(threw!NegativeArraySizeException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[0, 1, -1], (-1), 255));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[0, 1, -1], 2_147_483_646, 10));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[1], (-1), 2));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[127, -128], 7, 65_536));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[127, -128], 64, 7));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[0, 1, -1], (-2_147_483_647), 3));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[0, 1, -1], 10, 32));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[0, 1, -1], 32, 31));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[0, 1, -1], 1, 10));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[127, -128], 2, (-305_419_896)));
        assert(threw!NegativeArraySizeException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[127, -128], int.min, 65_535));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[1], 305_419_896, 31));
        assert(threw!ArrayIndexOutOfBoundsException(thrown));
    }
    {
        auto thrown = collectException((cast(SignatureSpi) new BlackHole!(SignatureSpi)())
                .engineVerify(cast(byte[])[127, -128], 0, (-100)));
        assert(threw!NegativeArraySizeException(thrown));
    }
}
// port:end
