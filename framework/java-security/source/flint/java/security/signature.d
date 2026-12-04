/*
 * Copyright (c) 1996, 2022, Oracle and/or its affiliates. All rights reserved.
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
// Signature.java
// Modified by the Flint authors.

/// The Java type `java.security.Signature`.
module flint.java.security.signature;

import flint.java.security.spec.algorithmparameterspec : AlgorithmParameterSpec;
import flint.java.security.algorithmparameters : AlgorithmParameters;
import flint.java.nio.bytebuffer : ByteBuffer;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.security.privatekey : PrivateKey;
import flint.java.security.provider : Provider;
import flint.java.security.provider : ProviderService;
import flint.java.security.publickey : PublicKey;
import flint.java.security.securerandom : SecureRandom;
import flint.java.security.signatureexception : SignatureException;
import flint.java.security.signaturespi : SignatureSpi;
import flint.engine.aot.any : Any;
import flint.java.security.cert.certificate : Certificate;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.nosuchproviderexception : NoSuchProviderException;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.Signature sha256:3ae3354de32337ca53aeed2bebd3218e60d153eaad9d154eecbb6fc634553352
/// The `Signature` class is used to provide applications the functionality of a digital signature algorithm. Digital
/// signatures are used for authentication and integrity assurance of digital data. The signature algorithm can be,
/// among others, the NIST standard DSA, using DSA and SHA-256. The DSA algorithm using the SHA-256 message digest
/// algorithm can be specified as `SHA256withDSA`. In the case of RSA the signing algorithm could be specified as, for
/// example, `SHA256withRSA`. The algorithm name must be specified, as there is no default. A `Signature` object can be
/// used to generate and verify digital signatures. There are three phases to the use of a `Signature` object for either
/// signing data or verifying a signature: Initialization, with either a public key, which initializes the signature for
/// verification (see `initVerify`), or a private key (and optionally a Secure Random Number Generator), which
/// initializes the signature for signing (see `initSign(PrivateKey)` and `SecureRandom)`). Updating Depending on the
/// type of initialization, this will update the bytes to be signed or verified. See the `update` methods. Signing or
/// Verifying a signature on all updated bytes. See the `sign` methods and the `verify` method. Note that this class is
/// abstract and extends from `SignatureSpi` for historical reasons. Application developers should only take notice of
/// the methods defined in this `Signature` class; all the methods in the superclass are intended for cryptographic
/// service providers who wish to supply their own implementations of digital signature algorithms. Every implementation
/// of the Java platform is required to support the following standard `Signature` algorithms: `SHA1withDSA`
/// `SHA256withDSA` `SHA1withRSA` `SHA256withRSA` These algorithms are described in the <a href=
/// "{@docRoot}/../specs/security/standard-names.html#signature-algorithms"> Signature section</a> of the Java Security
/// Standard Algorithm Names Specification. Consult the release documentation for your implementation to see if any
/// other algorithms are supported.
abstract class Signature : SignatureSpi
{
    private string algorithm;
    package Provider provider;
    /// Possible `state` value, signifying that this `Signature` object has not yet been initialized.
    protected enum int UNINITIALIZED = 0;
    /// Possible `state` value, signifying that this `Signature` object has been initialized for signing.
    protected enum int SIGN = 2;
    /// Possible `state` value, signifying that this `Signature` object has been initialized for verification.
    protected enum int VERIFY = 3;
    /// Current state of this `Signature` object.
    protected int state;

    /// Creates a `Signature` object for the specified algorithm.
    protected this(string algorithm)
    {
        // port:body java.security.Signature#<init>(String)
        this.algorithm = algorithm;
        // port:end-body
    }

    /// Returns a `Signature` object that implements the specified signature algorithm. This method traverses the list
    /// of registered security Providers, starting with the most preferred Provider. A new `Signature` object
    /// encapsulating the `SignatureSpi` implementation from the first provider that supports the specified algorithm is
    /// returned. Note that the list of registered providers may be retrieved via the `Security.getProviders()` method.
    static Signature getInstance(string algorithm)
    {
        // port:body java.security.Signature#getInstance(String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        // The first provider with the algorithm, or "<algorithm> Signature not available".
        return getInstance(algorithm, getService(ServiceType.signature, algorithm).provider);
        // port:end-body
    }

    private static bool isSpi(ProviderService s)
    {
        // port:body java.security.Signature#isSpi(Service)
        import flint.java.internal.nullcheck : throwNullPointerException;

        // Java reads s.getClassName() first, so a null service throws NullPointerException; every engine service is a
        // SignatureSpi that a Signature delegates to.
        if (s is null)
            throwNullPointerException();
        return true;
        // port:end-body
    }

    /// Returns a `Signature` object that implements the specified signature algorithm. A new `Signature` object
    /// encapsulating the `SignatureSpi` implementation from the specified provider is returned. The specified provider
    /// must be registered in the security provider list. Note that the list of registered providers may be retrieved
    /// via the `Security.getProviders()` method.
    static Signature getInstance(string algorithm, string provider)
    {
        // port:body java.security.Signature#getInstance(String,String)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        return getInstance(algorithm, getService(ServiceType.signature, algorithm, provider).provider);
        // port:end-body
    }

    /// Returns a `Signature` object that implements the specified signature algorithm. A new `Signature` object
    /// encapsulating the `SignatureSpi` implementation from the specified provider is returned. Note that the specified
    /// provider does not have to be registered in the provider list.
    static Signature getInstance(string algorithm, Provider provider)
    {
        // port:body java.security.Signature#getInstance(String,Provider)
        import flint.java.lang.nullpointerexception : NullPointerException;
        import flint.java.security.internal.algorithms : ServiceType;
        import flint.java.security.internal.getinstance : getService;
        import flint.java.security.internal.signatures : EngineSignatureSpi;

        // Signature.Delegate: the engine's SPI behind the abstract Signature. It derives from SignatureSpi, so it reaches
        // the SPI's protected engine methods.
        static final class Delegate : Signature
        {
            private SignatureSpi sigSpi;

            this(SignatureSpi sigSpi, string algorithm)
            {
                super(algorithm);
                this.sigSpi = sigSpi;
            }

            protected override void engineInitVerify(PublicKey publicKey)
            {
                sigSpi.engineInitVerify(publicKey);
            }

            protected override void engineInitSign(PrivateKey privateKey)
            {
                sigSpi.engineInitSign(privateKey);
            }

            protected override void engineInitSign(PrivateKey privateKey, SecureRandom random)
            {
                sigSpi.engineInitSign(privateKey, random);
            }

            protected override void engineUpdate(byte b)
            {
                sigSpi.engineUpdate(b);
            }

            protected override void engineUpdate(byte[] b, int off, int len)
            {
                sigSpi.engineUpdate(b, off, len);
            }

            protected override void engineUpdate(ByteBuffer data)
            {
                sigSpi.engineUpdate(data);
            }

            protected override byte[] engineSign()
            {
                return sigSpi.engineSign();
            }

            protected override int engineSign(byte[] outbuf, int offset, int len)
            {
                return sigSpi.engineSign(outbuf, offset, len);
            }

            protected override bool engineVerify(byte[] sigBytes)
            {
                return sigSpi.engineVerify(sigBytes);
            }

            protected override bool engineVerify(byte[] sigBytes, int offset, int length)
            {
                return sigSpi.engineVerify(sigBytes, offset, length);
            }

            protected override void engineSetParameter(AlgorithmParameterSpec params)
            {
                sigSpi.engineSetParameter(params);
            }

            protected override AlgorithmParameters engineGetParameters()
            {
                return sigSpi.engineGetParameters();
            }

            deprecated protected override void engineSetParameter(string param, Any value)
            {
                sigSpi.engineSetParameter(param, value);
            }

            deprecated protected override Any engineGetParameter(string param)
            {
                return sigSpi.engineGetParameter(param);
            }
        }

        if (algorithm is null)
            throw new NullPointerException("null algorithm name");
        auto service = getService(ServiceType.signature, algorithm, provider);
        auto signature = new Delegate(new EngineSignatureSpi(service.entry), algorithm);
        signature.provider = service.provider;
        return signature;
        // port:end-body
    }

    /// Returns the provider of this `Signature` object.
    final Provider getProvider()
    {
        // port:body java.security.Signature#getProvider()
        chooseFirstProvider();
        return this.provider;
        // port:end-body
    }

    private string getProviderName()
    {
        // port:body java.security.Signature#getProviderName()
        return provider is null ? "(no provider)" : provider.getName();
        // port:end-body
    }

    package void chooseFirstProvider() pure nothrow @nogc
    {
        // port:translated java.security.Signature#chooseFirstProvider():
    }

    /// Initializes this object for verification. If this method is called again with a different argument, it negates
    /// the effect of this call.
    final void initVerify(PublicKey publicKey)
    {
        // port:body java.security.Signature#initVerify(PublicKey)
        engineInitVerify(publicKey);
        state = VERIFY;
        // port:end-body
    }

    /// Initialize this object for verification. If this method is called again with different arguments, it negates the
    /// effect of this call.
    package final void initVerify(PublicKey publicKey, AlgorithmParameterSpec params)
    {
        // port:body java.security.Signature#initVerify(PublicKey,AlgorithmParameterSpec)
        engineInitVerify(publicKey, params);
        state = VERIFY;
        // port:end-body
    }

    /// Initialize this object for signing. If this method is called again with a different argument, it negates the
    /// effect of this call.
    final void initSign(PrivateKey privateKey)
    {
        // port:body java.security.Signature#initSign(PrivateKey)
        engineInitSign(privateKey);
        state = SIGN;
        // port:end-body
    }

    /// Initialize this object for signing. If this method is called again with a different argument, it negates the
    /// effect of this call.
    final void initSign(PrivateKey privateKey, SecureRandom random)
    {
        // port:body java.security.Signature#initSign(PrivateKey,SecureRandom)
        engineInitSign(privateKey, random);
        state = SIGN;
        // port:end-body
    }

    /// Initialize this object for signing. If this method is called again with different arguments, it negates the
    /// effect of this call.
    package final void initSign(PrivateKey privateKey, AlgorithmParameterSpec params, SecureRandom random)
    {
        // port:body java.security.Signature#initSign(PrivateKey,AlgorithmParameterSpec,SecureRandom)
        engineInitSign(privateKey, params, random);
        state = SIGN;
        // port:end-body
    }

    /// Returns the signature bytes of all the data updated. The format of the signature depends on the underlying
    /// signature scheme. A call to this method resets this `Signature` object to the state it was in when previously
    /// initialized for signing via a call to `initSign(PrivateKey)`. That is, the object is reset and available to
    /// generate another signature from the same signer, if desired, via new calls to `update` and `sign`.
    final byte[] sign()
    {
        // port:body java.security.Signature#sign()
        if (state == SIGN)
            return engineSign();
        throw new SignatureException("object not initialized for " ~ "signing");
        // port:end-body
    }

    /// Finishes the signature operation and stores the resulting signature bytes in the provided buffer `outbuf`,
    /// starting at `offset`. The format of the signature depends on the underlying signature scheme. This `Signature`
    /// object is reset to its initial state (the state it was in after a call to one of the `initSign` methods) and can
    /// be reused to generate further signatures with the same private key.
    final int sign(byte[] outbuf, int offset, int len)
    {
        // port:body java.security.Signature#sign(byte[],int,int)
        if (outbuf is null)
            throw new IllegalArgumentException("No output buffer given");
        if (offset < 0 || len < 0)
            throw new IllegalArgumentException("offset or len is less than 0");
        if (cast(long) outbuf.length - offset < len)
            throw new IllegalArgumentException("Output buffer too small for specified offset and length");
        if (state != SIGN)
            throw new SignatureException("object not initialized for " ~ "signing");
        return engineSign(outbuf, offset, len);
        // port:end-body
    }

    /// Verifies the passed-in signature. A call to this method resets this `Signature` object to the state it was in
    /// when previously initialized for verification via a call to `initVerify(PublicKey)`. That is, the object is reset
    /// and available to verify another signature from the identity whose public key was specified in the call to
    /// `initVerify`.
    final bool verify(byte[] signature)
    {
        // port:body java.security.Signature#verify(byte[])
        if (state == VERIFY)
            return engineVerify(signature);
        throw new SignatureException("object not initialized for " ~ "verification");
        // port:end-body
    }

    /// Verifies the passed-in signature in the specified array of bytes, starting at the specified offset. A call to
    /// this method resets this `Signature` object to the state it was in when previously initialized for verification
    /// via a call to `initVerify(PublicKey)`. That is, the object is reset and available to verify another signature
    /// from the identity whose public key was specified in the call to `initVerify`.
    final bool verify(byte[] signature, int offset, int length)
    {
        // port:body java.security.Signature#verify(byte[],int,int)
        if (state == VERIFY)
        {
            if (signature is null)
                throw new IllegalArgumentException("signature is null");
            if (offset < 0 || length < 0)
                throw new IllegalArgumentException("offset or length is less than 0");
            if (cast(long) signature.length - offset < length)
                throw new IllegalArgumentException("signature too small for specified offset and length");
            return engineVerify(signature, offset, length);
        }
        throw new SignatureException("object not initialized for " ~ "verification");
        // port:end-body
    }

    /// Updates the data to be signed or verified by a byte.
    final void update(byte b)
    {
        // port:body java.security.Signature#update(byte)
        if (state == VERIFY || state == SIGN)
            engineUpdate(b);
        else
            throw new SignatureException("object not initialized for " ~ "signature or verification");
        // port:end-body
    }

    /// Updates the data to be signed or verified, using the specified array of bytes.
    final void update(byte[] data)
    {
        // port:body java.security.Signature#update(byte[])
        if (data is null)
        {
            import flint.java.internal.nullcheck : throwNullPointerException;

            throwNullPointerException();
        }
        update(data, 0, cast(int) data.length);
        // port:end-body
    }

    /// Updates the data to be signed or verified, using the specified array of bytes, starting at the specified offset.
    final void update(byte[] data, int off, int len)
    {
        // port:body java.security.Signature#update(byte[],int,int)
        if (state == SIGN || state == VERIFY)
        {
            if (data is null)
                throw new IllegalArgumentException("data is null");
            if (off < 0 || len < 0)
                throw new IllegalArgumentException("off or len is less than 0");
            if (cast(long) data.length - off < len)
                throw new IllegalArgumentException("data too small for specified offset and length");
            engineUpdate(data, off, len);
        }
        else
            throw new SignatureException("object not initialized for " ~ "signature or verification");
        // port:end-body
    }

    /// Updates the data to be signed or verified using the specified ByteBuffer. Processes the `data.remaining()` bytes
    /// starting at `data.position()`. Upon return, the buffer's position will be equal to its limit; its limit will not
    /// have changed.
    final void update(ByteBuffer data)
    {
        // port:body java.security.Signature#update(ByteBuffer)
        import flint.java.lang.nullpointerexception : NullPointerException;

        if (state != SIGN && state != VERIFY)
            throw new SignatureException("object not initialized for " ~ "signature or verification");
        if (data is null)
            throw new NullPointerException();
        engineUpdate(data);
        // port:end-body
    }

    /// Returns the name of the algorithm for this `Signature` object.
    final string getAlgorithm() const pure nothrow @nogc
    {
        return this.algorithm;
    }

    /// Returns a string representation of this `Signature` object, providing information that includes the state of the
    /// object and the name of the algorithm used.
    override string toString()
    {
        // port:body java.security.Signature#toString()
        string initState;
        switch (state)
        {
        case UNINITIALIZED:
            initState = "<not initialized>";
            break;
        case VERIFY:
            initState = "<initialized for verifying>";
            break;
        case SIGN:
            initState = "<initialized for signing>";
            break;
        default:
            initState = "";
        }
        return "Signature object: " ~ getAlgorithm() ~ initState;
        // port:end-body
    }

    /// Sets the specified algorithm parameter to the specified value. This method supplies a general-purpose mechanism
    /// through which it is possible to set the various parameters of this object. A parameter may be any settable
    /// parameter for the algorithm, such as a parameter size, or a source of random bits for signature generation (if
    /// appropriate), or an indication of whether to perform a specific but optional computation. A uniform
    /// algorithm-specific naming scheme for each parameter is desirable but left unspecified at this time.
    deprecated final void setParameter(string param, Any value)
    {
        // port:body java.security.Signature#setParameter(String,Object)
        engineSetParameter(param, value);
        // port:end-body
    }

    /// Initializes this `Signature` object with the specified parameter values.
    final void setParameter(AlgorithmParameterSpec params)
    {
        // port:body java.security.Signature#setParameter(AlgorithmParameterSpec)
        engineSetParameter(params);
        // port:end-body
    }

    /// Returns the parameters used with this `Signature` object. The returned parameters may be the same that were used
    /// to initialize this `Signature` object, or may contain additional default or random parameter values used by the
    /// underlying signature scheme. If the required parameters were not supplied and can be generated by the
    /// `Signature` object, the generated parameters are returned; otherwise `null` is returned. However, if the
    /// signature scheme does not support returning the parameters as `AlgorithmParameters`, `null` is always returned.
    final AlgorithmParameters getParameters()
    {
        // port:body java.security.Signature#getParameters()
        return engineGetParameters();
        // port:end-body
    }

    /// Gets the value of the specified algorithm parameter. This method supplies a general-purpose mechanism through
    /// which it is possible to get the various parameters of this object. A parameter may be any settable parameter for
    /// the algorithm, such as a parameter size, or a source of random bits for signature generation (if appropriate),
    /// or an indication of whether to perform a specific but optional computation. A uniform algorithm-specific naming
    /// scheme for each parameter is desirable but left unspecified at this time.
    deprecated final Any getParameter(string param)
    {
        // port:body java.security.Signature#getParameter(String)
        return engineGetParameter(param);
        // port:end-body
    }

    /// Returns a clone if the implementation is cloneable.
    override Any clone()
    {
        // port:body java.security.Signature#clone()
        import flint.java.lang.clonenotsupportedexception : CloneNotSupportedException;

        // Cloneable is not a D base (P2): no Signature is Cloneable, so Java's else branch applies.
        throw new CloneNotSupportedException();
        // port:end-body
    }

    // port:pending java.security.Signature#debug: a constant whose initializer is not a literal

    // port:pending java.security.Signature#getInstance(Instance,String): type Instance does not resolve to a pinned type

    // port:pending java.security.Signature#getPublicKeyFromCert(Certificate): the body is not written yet (--strip-pending)

    // port:pending java.security.Signature#initVerify(Certificate): the body is not written yet (--strip-pending)

    // port:pending java.security.Signature#initVerify(Certificate,AlgorithmParameterSpec): the body is not written yet (--strip-pending)

    // port:pending java.security.Signature#pdebug: a constant whose initializer is not a literal

    // port:pending java.security.Signature#signatureInfo: a constant whose initializer is not a literal

    // port:pending java.security.Signature#skipDebug: a constant whose initializer is not a literal

    // port:pending java.security.Signature.Delegate: a nested class (R13)
}

@("port:oracle java.security.Signature#<init>(String)")
unittest
{
    import std.typecons : BlackHole;

    // R14: 1 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    {
        auto made = (cast(Signature) new BlackHole!(Signature)(""));
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "");
        assert(made.toString() == "Signature object: <not initialized>");
    }
    {
        auto made = (cast(Signature) new BlackHole!(Signature)("a"));
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "a");
        assert(made.toString() == "Signature object: a<not initialized>");
    }
    {
        auto made = (cast(Signature) new BlackHole!(Signature)("abc"));
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "abc");
        assert(made.toString() == "Signature object: abc<not initialized>");
    }
    {
        auto made = (cast(Signature) new BlackHole!(Signature)("ABC"));
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "ABC");
        assert(made.toString() == "Signature object: ABC<not initialized>");
    }
    {
        auto made = (cast(Signature) new BlackHole!(Signature)("a-b"));
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "a-b");
        assert(made.toString() == "Signature object: a-b<not initialized>");
    }
    {
        auto made = (cast(Signature) new BlackHole!(Signature)("rwx"));
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "rwx");
        assert(made.toString() == "Signature object: rwx<not initialized>");
    }
    {
        auto made = (cast(Signature) new BlackHole!(Signature)("rw-r--r--"));
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "rw-r--r--");
        assert(made.toString() == "Signature object: rw-r--r--<not initialized>");
    }
    {
        auto made = (cast(Signature) new BlackHole!(Signature)("0"));
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "0");
        assert(made.toString() == "Signature object: 0<not initialized>");
    }
    {
        auto made = (cast(Signature) new BlackHole!(Signature)("123"));
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "123");
        assert(made.toString() == "Signature object: 123<not initialized>");
    }
    {
        auto made = (cast(Signature) new BlackHole!(Signature)("-1"));
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "-1");
        assert(made.toString() == "Signature object: -1<not initialized>");
    }
    {
        auto made = (cast(Signature) new BlackHole!(Signature)(" "));
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == " ");
        assert(made.toString() == "Signature object:  <not initialized>");
    }
    {
        auto made = (cast(Signature) new BlackHole!(Signature)("\u00E9t\u00E9"));
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "\u00E9t\u00E9");
        assert(made.toString() == "Signature object: \u00E9t\u00E9<not initialized>");
    }
    {
        auto made = (cast(Signature) new BlackHole!(Signature)("\U0001F600"));
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "\U0001F600");
        assert(made.toString() == "Signature object: \U0001F600<not initialized>");
    }
    {
        auto made = (cast(Signature) new BlackHole!(Signature)("\uFFFD"));
        assert(made.getProviderName() == "(no provider)");
        assert(made.getAlgorithm() == "\uFFFD");
        assert(made.toString() == "Signature object: \uFFFD<not initialized>");
    }
}

@("port:oracle java.security.Signature#chooseFirstProvider()")
@system unittest
{
    auto storage = new void[__traits(classInstanceSize, Signature)];
    storage[] = __traits(initSymbol, Signature)[];
    auto self = cast(Signature) storage.ptr; // no constructor: the body never reads it
    self.Signature.chooseFirstProvider();
}

@("port:oracle java.security.Signature#getInstance(String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!NoSuchAlgorithmException(collectException(Signature.getInstance(""))));
    assert(threw!NoSuchAlgorithmException(collectException(Signature.getInstance("a"))));
    assert(threw!NoSuchAlgorithmException(collectException(Signature.getInstance("abc"))));
    assert(threw!NoSuchAlgorithmException(collectException(Signature.getInstance("ABC"))));
    assert(threw!NoSuchAlgorithmException(collectException(Signature.getInstance("a-b"))));
    assert(threw!NoSuchAlgorithmException(collectException(Signature.getInstance("rwx"))));
    assert(threw!NoSuchAlgorithmException(collectException(Signature.getInstance("rw-r--r--"))));
    assert(threw!NoSuchAlgorithmException(collectException(Signature.getInstance("0"))));
    assert(threw!NoSuchAlgorithmException(collectException(Signature.getInstance("123"))));
    assert(threw!NoSuchAlgorithmException(collectException(Signature.getInstance("-1"))));
    assert(threw!NoSuchAlgorithmException(collectException(Signature.getInstance(" "))));
    assert(threw!NoSuchAlgorithmException(collectException(Signature.getInstance("\u00E9t\u00E9"))));
    assert(threw!NoSuchAlgorithmException(collectException(Signature.getInstance("\U0001F600"))));
    assert(threw!NoSuchAlgorithmException(collectException(Signature.getInstance("\uFFFD"))));
    assert(threw!NoSuchAlgorithmException(collectException(Signature.getInstance("null algorithm name"))));
    assert(threw!NoSuchAlgorithmException(collectException(Signature.getInstance("Signature"))));
    assert(threw!NoSuchAlgorithmException(collectException(Signature.getInstance(" is disabled"))));
    assert(threw!NoSuchAlgorithmException(collectException(Signature.getInstance(" Signature not available"))));
}

@("port:oracle java.security.Signature#getInstance(String,Provider)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(Signature.getInstance("", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(Signature.getInstance("a", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(Signature.getInstance("abc", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(Signature.getInstance("ABC", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(Signature.getInstance("a-b", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(Signature.getInstance("rwx", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(Signature.getInstance("rw-r--r--", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(Signature.getInstance("0", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(Signature.getInstance("123", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(Signature.getInstance("-1", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(Signature.getInstance(" ", cast(Provider) null))));
    {
        auto thrown = collectException(Signature.getInstance("\u00E9t\u00E9", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(Signature.getInstance("\U0001F600", cast(Provider) null))));
    assert(threw!IllegalArgumentException(collectException(Signature.getInstance("\uFFFD", cast(Provider) null))));
    {
        auto thrown = collectException(Signature.getInstance("null algorithm name", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
    assert(threw!IllegalArgumentException(collectException(Signature.getInstance("Signature", cast(Provider) null))));
    {
        auto thrown = collectException(Signature.getInstance(" is disabled", cast(Provider) null));
        assert(threw!IllegalArgumentException(thrown));
    }
}

@("port:oracle java.security.Signature#getInstance(String,String)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!IllegalArgumentException(collectException(Signature.getInstance("", ""))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("a", "a"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("abc", "abc"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("ABC", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("a-b", "a-b"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("rwx", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("rw-r--r--", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("0", "0"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("123", "123"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("-1", "-1"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance(" ", " "))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("\u00E9t\u00E9", "\u00E9t\u00E9"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("\U0001F600", "\U0001F600"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("\uFFFD", "\uFFFD"))));
    {
        auto thrown = collectException(Signature.getInstance("null algorithm name", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("Signature", "Signature"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance(" is disabled", " is disabled"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("\u00E9t\u00E9", "a"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance(" ", " "))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance(" ", "123"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("\uFFFD", "0"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("\uFFFD", " is disabled"))));
    {
        auto thrown = collectException(Signature.getInstance("\u00E9t\u00E9", "null algorithm name"));
        assert(threw!NoSuchProviderException(thrown));
    }
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("\U0001F600", "null algorithm name"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("", "null algorithm name"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance(" is disabled", "a"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("abc", "-1"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("-1", "123"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("abc", "\u00E9t\u00E9"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("\U0001F600", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("rwx", "null algorithm name"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("0", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("Signature", "a"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("ABC", "\U0001F600"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("\U0001F600", "\U0001F600"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("a", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("abc", "abc"))));
    assert(threw!IllegalArgumentException(collectException(Signature.getInstance("ABC", ""))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("\U0001F600", "\U0001F600"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("a-b", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("null algorithm name", "ABC"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("ABC", "rw-r--r--"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("-1", "abc"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("null algorithm name", "0"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("a", "rwx"))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("ABC", "Signature"))));
    assert(threw!IllegalArgumentException(collectException(Signature.getInstance("-1", ""))));
    assert(threw!NoSuchProviderException(collectException(Signature.getInstance("Signature", "-1"))));
}

@("port:oracle java.security.Signature#getParameters()")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import std.typecons : BlackHole;

    // R14: 1 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("")).getParameters());
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a")).getParameters());
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("abc")).getParameters());
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("ABC")).getParameters());
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a-b")).getParameters());
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rwx")).getParameters());
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rw-r--r--")).getParameters());
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("0")).getParameters());
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("123")).getParameters());
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("-1")).getParameters());
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(" ")).getParameters());
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\u00E9t\u00E9")).getParameters());
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\U0001F600")).getParameters());
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\uFFFD")).getParameters());
        assert(threw!UnsupportedOperationException(thrown));
    }
}

@("port:oracle java.security.Signature#getProvider()")
unittest
{
    import std.typecons : BlackHole;

    // R14: 1 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    assert((cast(Signature) new BlackHole!(Signature)("")).getProvider() is null);
    assert((cast(Signature) new BlackHole!(Signature)("a")).getProvider() is null);
    assert((cast(Signature) new BlackHole!(Signature)("abc")).getProvider() is null);
    assert((cast(Signature) new BlackHole!(Signature)("ABC")).getProvider() is null);
    assert((cast(Signature) new BlackHole!(Signature)("a-b")).getProvider() is null);
    assert((cast(Signature) new BlackHole!(Signature)("rwx")).getProvider() is null);
    assert((cast(Signature) new BlackHole!(Signature)("rw-r--r--")).getProvider() is null);
    assert((cast(Signature) new BlackHole!(Signature)("0")).getProvider() is null);
    assert((cast(Signature) new BlackHole!(Signature)("123")).getProvider() is null);
    assert((cast(Signature) new BlackHole!(Signature)("-1")).getProvider() is null);
    assert((cast(Signature) new BlackHole!(Signature)(" ")).getProvider() is null);
    assert((cast(Signature) new BlackHole!(Signature)("\u00E9t\u00E9")).getProvider() is null);
    assert((cast(Signature) new BlackHole!(Signature)("\U0001F600")).getProvider() is null);
    assert((cast(Signature) new BlackHole!(Signature)("\uFFFD")).getProvider() is null);
}

@("port:oracle java.security.Signature#getProviderName()")
unittest
{
    import std.typecons : BlackHole;

    // R14: 1 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    assert((cast(Signature) new BlackHole!(Signature)("")).getProviderName() == "(no provider)");
    assert((cast(Signature) new BlackHole!(Signature)("a")).getProviderName() == "(no provider)");
    assert((cast(Signature) new BlackHole!(Signature)("abc")).getProviderName() == "(no provider)");
    assert((cast(Signature) new BlackHole!(Signature)("ABC")).getProviderName() == "(no provider)");
    assert((cast(Signature) new BlackHole!(Signature)("a-b")).getProviderName() == "(no provider)");
    assert((cast(Signature) new BlackHole!(Signature)("rwx")).getProviderName() == "(no provider)");
    assert((cast(Signature) new BlackHole!(Signature)("rw-r--r--")).getProviderName() == "(no provider)");
    assert((cast(Signature) new BlackHole!(Signature)("0")).getProviderName() == "(no provider)");
    assert((cast(Signature) new BlackHole!(Signature)("123")).getProviderName() == "(no provider)");
    assert((cast(Signature) new BlackHole!(Signature)("-1")).getProviderName() == "(no provider)");
    assert((cast(Signature) new BlackHole!(Signature)(" ")).getProviderName() == "(no provider)");
    assert((cast(Signature) new BlackHole!(Signature)("\u00E9t\u00E9")).getProviderName() == "(no provider)");
    assert((cast(Signature) new BlackHole!(Signature)("\U0001F600")).getProviderName() == "(no provider)");
    assert((cast(Signature) new BlackHole!(Signature)("(no provider)")).getProviderName() == "(no provider)");
    assert((cast(Signature) new BlackHole!(Signature)("\uFFFD")).getProviderName() == "(no provider)");
}

@("port:oracle java.security.Signature#isSpi(Service)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    assert(threw!NullPointerException(collectException(Signature.isSpi(cast(ProviderService) null))));
}

@("port:oracle java.security.Signature#setParameter(AlgorithmParameterSpec)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import std.typecons : BlackHole;

    // R14: 1 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(""))
                .setParameter(cast(AlgorithmParameterSpec) null));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a"))
                .setParameter(cast(AlgorithmParameterSpec) null));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("abc"))
                .setParameter(cast(AlgorithmParameterSpec) null));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("ABC"))
                .setParameter(cast(AlgorithmParameterSpec) null));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a-b"))
                .setParameter(cast(AlgorithmParameterSpec) null));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rwx"))
                .setParameter(cast(AlgorithmParameterSpec) null));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rw-r--r--"))
                .setParameter(cast(AlgorithmParameterSpec) null));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("0"))
                .setParameter(cast(AlgorithmParameterSpec) null));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("123"))
                .setParameter(cast(AlgorithmParameterSpec) null));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("-1"))
                .setParameter(cast(AlgorithmParameterSpec) null));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(" "))
                .setParameter(cast(AlgorithmParameterSpec) null));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\u00E9t\u00E9"))
                .setParameter(cast(AlgorithmParameterSpec) null));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\U0001F600"))
                .setParameter(cast(AlgorithmParameterSpec) null));
        assert(threw!UnsupportedOperationException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\uFFFD"))
                .setParameter(cast(AlgorithmParameterSpec) null));
        assert(threw!UnsupportedOperationException(thrown));
    }
}

@("port:oracle java.security.Signature#sign()")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import std.typecons : BlackHole;

    // R14: 1 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    assert(threw!SignatureException(collectException((cast(Signature) new BlackHole!(Signature)("")).sign())));
    assert(threw!SignatureException(collectException((cast(Signature) new BlackHole!(Signature)("a")).sign())));
    assert(threw!SignatureException(collectException((cast(Signature) new BlackHole!(Signature)("abc")).sign())));
    assert(threw!SignatureException(collectException((cast(Signature) new BlackHole!(Signature)("ABC")).sign())));
    assert(threw!SignatureException(collectException((cast(Signature) new BlackHole!(Signature)("a-b")).sign())));
    assert(threw!SignatureException(collectException((cast(Signature) new BlackHole!(Signature)("rwx")).sign())));
    assert(threw!SignatureException(collectException((cast(Signature) new BlackHole!(Signature)("rw-r--r--")).sign())));
    assert(threw!SignatureException(collectException((cast(Signature) new BlackHole!(Signature)("0")).sign())));
    assert(threw!SignatureException(collectException((cast(Signature) new BlackHole!(Signature)("123")).sign())));
    assert(threw!SignatureException(collectException((cast(Signature) new BlackHole!(Signature)("-1")).sign())));
    assert(threw!SignatureException(collectException((cast(Signature) new BlackHole!(Signature)(" ")).sign())));
    {
        auto c1 = "\u00E9t\u00E9";
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).sign());
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "\U0001F600";
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).sign());
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "object not initialized for ";
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).sign());
        assert(threw!SignatureException(thrown));
    }
    assert(threw!SignatureException(collectException((cast(Signature) new BlackHole!(Signature)("signing")).sign())));
    assert(threw!SignatureException(collectException((cast(Signature) new BlackHole!(Signature)("\uFFFD")).sign())));
}

@("port:oracle java.security.Signature#sign(byte[],int,int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import std.typecons : BlackHole;

    // R14: 1 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    // R26: 16 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a")).sign(cast(byte[])[
        ], 1, 1));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("abc")).sign(cast(byte[])[
            1
        ], (-1), (-1)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("ABC")).sign(cast(byte[])[
            0, 1, -1
        ], 2, 2));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a-b"))
                .sign(cast(byte[])[127, -128], 3, 3));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rw-r--r--"))
                .sign(cast(byte[])[], 10, 10));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("0")).sign(cast(byte[])[
            1
        ], 31, 31));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("123")).sign(cast(byte[])[
            0, 1, -1
        ], 32, 32));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("-1")).sign(cast(byte[])[
            127, -128
        ], 63, 63));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\u00E9t\u00E9"))
                .sign(cast(byte[])[], 100, 100));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\U0001F600"))
                .sign(cast(byte[])[1], (-100), (-100)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("No output buffer given"))
                .sign(cast(byte[])[127, -128], 256, 256));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("object not initialized for "))
                .sign(cast(byte[])[], 65_535, 65_535));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("signing"))
                .sign(cast(byte[])[1], 65_536, 65_536));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("")).sign(cast(byte[])[
            0, 1, -1
        ], 2_147_483_647, 2_147_483_647));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a")).sign(cast(byte[])[
            127, -128
        ], int.min, int.min));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("ABC"))
                .sign(cast(byte[])[], (-2_147_483_647), (-2_147_483_647)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a-b"))
                .sign(cast(byte[])[1], 305_419_896, 305_419_896));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rwx")).sign(cast(byte[])[
            0, 1, -1
        ], (-305_419_896), (-305_419_896)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("0")).sign(cast(byte[])[
            1
        ], 7, 1000));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("ABC"))
                .sign(cast(byte[])[127, -128], 65_535, 100));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a-b")).sign(cast(byte[])[
            0, 1, -1
        ], 63, 2_147_483_646));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a-b"))
                .sign(cast(byte[])[127, -128], (-1), 2_147_483_646));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("No output buffer given"))
                .sign(cast(byte[])[127, -128], 65_535, 7));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("signing"))
                .sign(cast(byte[])[0, 1, -1], 7, 10));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("abc")).sign(cast(byte[])[
            1
        ], 256, 10));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("")).sign(cast(byte[])[
            127, -128
        ], 0, 3));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(" ")).sign(cast(byte[])[
            127, -128
        ], (-305_419_896), 32));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("No output buffer given"))
                .sign(cast(byte[])[1], 31, 7));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("offset or len is less than 0"))
                .sign(cast(byte[])[1], 63, 65_536));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\u00E9t\u00E9"))
                .sign(cast(byte[])[0, 1, -1], (-305_419_896), 255));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\U0001F600"))
                .sign(cast(byte[])[], 2_147_483_646, 255));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("-1")).sign(cast(byte[])[
            0, 1, -1
        ], 31, 7));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a-b"))
                .sign(cast(byte[])[127, -128], 2_147_483_646, 2_147_483_646));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("abc"))
                .sign(cast(byte[])[], 2_147_483_647, (-305_419_896)));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("")).sign(cast(byte[])[
            1
        ], 255, 10));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("offset or len is less than 0"))
                .sign(cast(byte[])[], 10, 63));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\u00E9t\u00E9"))
                .sign(cast(byte[])[0, 1, -1], 31, 65_536));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("")).sign(cast(byte[])[
            1
        ], 255, 65_536));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("0")).sign(cast(byte[])[
            127, -128
        ], 2, 2));
        assert(threw!IllegalArgumentException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\uFFFD")).sign(cast(byte[])[
            0, 1, -1
        ], 255, 255));
        assert(threw!IllegalArgumentException(thrown));
    }
}

@("port:oracle java.security.Signature#toString()")
unittest
{
    import std.typecons : BlackHole;

    // R14: 1 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    assert((cast(Signature) new BlackHole!(Signature)("")).toString() == "Signature object: <not initialized>");
    assert((cast(Signature) new BlackHole!(Signature)("a")).toString() == "Signature object: a<not initialized>");
    assert((cast(Signature) new BlackHole!(Signature)("abc")).toString() == "Signature object: abc<not initialized>");
    assert((cast(Signature) new BlackHole!(Signature)("ABC")).toString() == "Signature object: ABC<not initialized>");
    assert((cast(Signature) new BlackHole!(Signature)("a-b")).toString() == "Signature object: a-b<not initialized>");
    assert((cast(Signature) new BlackHole!(Signature)("rwx")).toString() == "Signature object: rwx<not initialized>");
    {
        auto receiver = (cast(Signature) new BlackHole!(Signature)("rw-r--r--"));
        assert(receiver.toString() == "Signature object: rw-r--r--<not initialized>");
    }
    assert((cast(Signature) new BlackHole!(Signature)("0")).toString() == "Signature object: 0<not initialized>");
    assert((cast(Signature) new BlackHole!(Signature)("123")).toString() == "Signature object: 123<not initialized>");
    assert((cast(Signature) new BlackHole!(Signature)("-1")).toString() == "Signature object: -1<not initialized>");
    assert((cast(Signature) new BlackHole!(Signature)(" ")).toString() == "Signature object:  <not initialized>");
    {
        auto receiver = (cast(Signature) new BlackHole!(Signature)("\u00E9t\u00E9"));
        assert(receiver.toString() == "Signature object: \u00E9t\u00E9<not initialized>");
    }
    {
        auto receiver = (cast(Signature) new BlackHole!(Signature)("\U0001F600"));
        assert(receiver.toString() == "Signature object: \U0001F600<not initialized>");
    }
    {
        auto receiver = (cast(Signature) new BlackHole!(Signature)("<not initialized>"));
        assert(receiver.toString() == "Signature object: <not initialized><not initialized>");
    }
    {
        auto receiver = (cast(Signature) new BlackHole!(Signature)("<initialized for verifying>"));
        assert(receiver.toString() == "Signature object: <initialized for verifying><not initialized>");
    }
    {
        auto receiver = (cast(Signature) new BlackHole!(Signature)("<initialized for signing>"));
        assert(receiver.toString() == "Signature object: <initialized for signing><not initialized>");
    }
    {
        auto receiver = (cast(Signature) new BlackHole!(Signature)("Signature object: "));
        assert(receiver.toString() == "Signature object: Signature object: <not initialized>");
    }
    {
        auto receiver = (cast(Signature) new BlackHole!(Signature)("\uFFFD"));
        assert(receiver.toString() == "Signature object: \uFFFD<not initialized>");
    }
}

@("port:oracle java.security.Signature#update(ByteBuffer)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import std.typecons : BlackHole;

    // R14: 1 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    {
        auto c1 = "";
        auto a1 = cast(ByteBuffer) null;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "a";
        auto a1 = cast(ByteBuffer) null;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "abc";
        auto a1 = cast(ByteBuffer) null;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "ABC";
        auto a1 = cast(ByteBuffer) null;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "a-b";
        auto a1 = cast(ByteBuffer) null;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "rwx";
        auto a1 = cast(ByteBuffer) null;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "rw-r--r--";
        auto a1 = cast(ByteBuffer) null;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "0";
        auto a1 = cast(ByteBuffer) null;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "123";
        auto a1 = cast(ByteBuffer) null;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "-1";
        auto a1 = cast(ByteBuffer) null;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = " ";
        auto a1 = cast(ByteBuffer) null;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "\u00E9t\u00E9";
        auto a1 = cast(ByteBuffer) null;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "\U0001F600";
        auto a1 = cast(ByteBuffer) null;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "object not initialized for ";
        auto a1 = cast(ByteBuffer) null;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "signature or verification";
        auto a1 = cast(ByteBuffer) null;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "\uFFFD";
        auto a1 = cast(ByteBuffer) null;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
}

@("port:oracle java.security.Signature#update(byte)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import std.typecons : BlackHole;

    // R14: 3 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    {
        auto c1 = "";
        auto a1 = cast(byte) 0;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "a";
        auto a1 = cast(byte) 1;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "abc";
        auto a1 = cast(byte)(-1);
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "ABC";
        auto a1 = cast(byte) 2;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "a-b";
        auto a1 = cast(byte) 7;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "rwx";
        auto a1 = cast(byte) 42;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "rw-r--r--";
        auto a1 = cast(byte) 127;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "0";
        auto a1 = cast(byte)(-128);
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "123";
        auto a1 = cast(byte)(-42);
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "-1";
        auto a1 = cast(byte) 0;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = " ";
        auto a1 = cast(byte) 1;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "\u00E9t\u00E9";
        auto a1 = cast(byte)(-1);
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "\U0001F600";
        auto a1 = cast(byte) 2;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "object not initialized for ";
        auto a1 = cast(byte) 42;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "signature or verification";
        auto a1 = cast(byte) 127;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = " ";
        auto a1 = cast(byte) 42;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "a-b";
        auto a1 = cast(byte) 1;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "";
        auto a1 = cast(byte) 127;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "\u00E9t\u00E9";
        auto a1 = cast(byte) 0;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = " ";
        auto a1 = cast(byte)(-1);
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "abc";
        auto a1 = cast(byte)(-42);
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "rwx";
        auto a1 = cast(byte) 127;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "a";
        auto a1 = cast(byte) 2;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "a-b";
        auto a1 = cast(byte)(-1);
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "0";
        auto a1 = cast(byte)(-1);
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "rwx";
        auto a1 = cast(byte) 2;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "a-b";
        auto a1 = cast(byte) 1;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "\u00E9t\u00E9";
        auto a1 = cast(byte) 42;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "\u00E9t\u00E9";
        auto a1 = cast(byte) 42;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "a-b";
        auto a1 = cast(byte) 42;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "";
        auto a1 = cast(byte)(-1);
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "\U0001F600";
        auto a1 = cast(byte)(-128);
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "\u00E9t\u00E9";
        auto a1 = cast(byte) 7;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "object not initialized for ";
        auto a1 = cast(byte)(-1);
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "123";
        auto a1 = cast(byte) 0;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "rw-r--r--";
        auto a1 = cast(byte) 1;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "a-b";
        auto a1 = cast(byte)(-128);
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = " ";
        auto a1 = cast(byte)(-128);
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "0";
        auto a1 = cast(byte) 42;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "a";
        auto a1 = cast(byte) 2;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "\U0001F600";
        auto a1 = cast(byte) 2;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "a-b";
        auto a1 = cast(byte) 7;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "";
        auto a1 = cast(byte) 2;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "object not initialized for ";
        auto a1 = cast(byte)(-128);
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "a-b";
        auto a1 = cast(byte)(-42);
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "\uFFFD";
        auto a1 = cast(byte) 7;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "\uFFFD";
        auto a1 = cast(byte) 1;
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto c1 = "\uFFFD";
        auto a1 = cast(byte)(-42);
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(c1)).update(a1));
        assert(threw!SignatureException(thrown));
    }
}

@("port:oracle java.security.Signature#update(byte[])")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import std.typecons : BlackHole;

    // R14: 1 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    // R26: 9 recorded case(s) with an empty array, where Java tells it from null, are not replayed.
    // R26: 16 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("abc")).update(cast(byte[])[
            1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("ABC")).update(cast(byte[])[
            0, 1, -1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a-b"))
                .update(cast(byte[])[127, -128]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("0")).update(cast(byte[])[
            1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("123")).update(cast(byte[])[
            0, 1, -1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("-1"))
                .update(cast(byte[])[127, -128]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\U0001F600")).update(
                cast(byte[])[1]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\U0001F600"))
                .update(cast(byte[])[127, -128]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rwx"))
                .update(cast(byte[])[127, -128]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a-b")).update(cast(byte[])[
            0, 1, -1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("ABC")).update(cast(byte[])[
            1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("ABC"))
                .update(cast(byte[])[127, -128]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\u00E9t\u00E9"))
                .update(cast(byte[])[0, 1, -1]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\U0001F600"))
                .update(cast(byte[])[127, -128]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rw-r--r--")).update(cast(byte[])[
            1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("")).update(cast(byte[])[
            1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("ABC"))
                .update(cast(byte[])[127, -128]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(" ")).update(cast(byte[])[
            1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rwx"))
                .update(cast(byte[])[127, -128]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("0")).update(cast(byte[])[
            0, 1, -1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rw-r--r--")).update(cast(byte[])[
            1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("ABC"))
                .update(cast(byte[])[127, -128]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(" ")).update(cast(byte[])[
            1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a-b")).update(cast(byte[])[
            0, 1, -1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("123"))
                .update(cast(byte[])[127, -128]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\uFFFD"))
                .update(cast(byte[])[0, 1, -1]));
        assert(threw!SignatureException(thrown));
    }
}

@("port:oracle java.security.Signature#update(byte[],int,int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import std.typecons : BlackHole;

    // R14: 4 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    // R26: 21 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a")).update(cast(byte[])[
        ], 1, 1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("abc")).update(cast(byte[])[
            1
        ], (-1), (-1)));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("ABC")).update(cast(byte[])[
            0, 1, -1
        ], 2, 2));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a-b"))
                .update(cast(byte[])[127, -128], 3, 3));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rw-r--r--"))
                .update(cast(byte[])[], 10, 10));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("0")).update(cast(byte[])[
            1
        ], 31, 31));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("123")).update(cast(byte[])[
            0, 1, -1
        ], 32, 32));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("-1"))
                .update(cast(byte[])[127, -128], 63, 63));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\u00E9t\u00E9"))
                .update(cast(byte[])[], 100, 100));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\U0001F600"))
                .update(cast(byte[])[1], (-100), (-100)));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("data is null"))
                .update(cast(byte[])[127, -128], 256, 256));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("object not initialized for "))
                .update(cast(byte[])[], 65_535, 65_535));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("signature or verification"))
                .update(cast(byte[])[1], 65_536, 65_536));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("")).update(cast(byte[])[
            0, 1, -1
        ], 2_147_483_647, 2_147_483_647));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a"))
                .update(cast(byte[])[127, -128], int.min, int.min));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("ABC"))
                .update(cast(byte[])[], (-2_147_483_647), (-2_147_483_647)));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a-b"))
                .update(cast(byte[])[1], 305_419_896, 305_419_896));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rwx")).update(cast(byte[])[
            0, 1, -1
        ], (-305_419_896), (-305_419_896)));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rwx"))
                .update(cast(byte[])[127, -128], (-100), 7));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("123"))
                .update(cast(byte[])[127, -128], 305_419_896, 256));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a"))
                .update(cast(byte[])[1], 7, 65_536));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(" ")).update(cast(byte[])[
            1
        ], 0, 256));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("ABC")).update(cast(byte[])[
            0, 1, -1
        ], 0, 1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("data is null"))
                .update(cast(byte[])[1], 64, 2_147_483_646));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rw-r--r--"))
                .update(cast(byte[])[0, 1, -1], (-1), 255));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("off or len is less than 0"))
                .update(cast(byte[])[127, -128], 305_419_896, 100));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("abc"))
                .update(cast(byte[])[], (-305_419_896), (-1)));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a-b"))
                .update(cast(byte[])[1], 64, 255));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\u00E9t\u00E9"))
                .update(cast(byte[])[], 1000, (-305_419_896)));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a"))
                .update(cast(byte[])[127, -128], (-100), (-305_419_896)));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("")).update(cast(byte[])[
            1
        ], 0, 31));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("data is null"))
                .update(cast(byte[])[], 255, 32));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a")).update(cast(byte[])[
            1
        ], 10, 1000));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\u00E9t\u00E9"))
                .update(cast(byte[])[127, -128], 255, 2));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\uFFFD"))
                .update(cast(byte[])[0, 1, -1], 255, 255));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\uFFFD"))
                .update(cast(byte[])[], 65_535, 1000));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\uFFFD"))
                .update(cast(byte[])[0, 1, -1], 2_147_483_646, 32));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\uFFFD"))
                .update(cast(byte[])[1], 10, 100));
        assert(threw!SignatureException(thrown));
    }
}

@("port:oracle java.security.Signature#verify(byte[])")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import std.typecons : BlackHole;

    // R14: 3 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    // R26: 15 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a")).verify(cast(byte[])[
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("abc")).verify(cast(byte[])[
            1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("ABC")).verify(cast(byte[])[
            0, 1, -1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a-b"))
                .verify(cast(byte[])[127, -128]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rw-r--r--")).verify(cast(byte[])[
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("0")).verify(cast(byte[])[
            1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("123")).verify(cast(byte[])[
            0, 1, -1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("-1"))
                .verify(cast(byte[])[127, -128]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\u00E9t\u00E9"))
                .verify(cast(byte[])[]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\U0001F600")).verify(
                cast(byte[])[1]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("object not initialized for "))
                .verify(cast(byte[])[127, -128]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\u00E9t\u00E9"))
                .verify(cast(byte[])[127, -128]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("verification"))
                .verify(cast(byte[])[0, 1, -1]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("verification"))
                .verify(cast(byte[])[127, -128]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(" ")).verify(cast(byte[])[
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("-1"))
                .verify(cast(byte[])[127, -128]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\U0001F600")).verify(
                cast(byte[])[1]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("ABC"))
                .verify(cast(byte[])[127, -128]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("abc")).verify(cast(byte[])[
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("ABC")).verify(cast(byte[])[
            0, 1, -1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rw-r--r--")).verify(cast(byte[])[
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("")).verify(cast(byte[])[
            127, -128
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a")).verify(cast(byte[])[
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("")).verify(cast(byte[])[
            127, -128
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rwx")).verify(cast(byte[])[
            1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("-1")).verify(cast(byte[])[
            0, 1, -1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("0")).verify(cast(byte[])[
            1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rwx"))
                .verify(cast(byte[])[127, -128]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("123")).verify(cast(byte[])[
            1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a-b")).verify(cast(byte[])[
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("abc")).verify(cast(byte[])[
            0, 1, -1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a")).verify(cast(byte[])[
            1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a-b")).verify(cast(byte[])[
            0, 1, -1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(" ")).verify(cast(byte[])[
            127, -128
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a-b")).verify(cast(byte[])[
            0, 1, -1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("0")).verify(cast(byte[])[
            0, 1, -1
        ]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\uFFFD"))
                .verify(cast(byte[])[0, 1, -1]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\uFFFD"))
                .verify(cast(byte[])[127, -128]));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\uFFFD")).verify(cast(byte[])[
        ]));
        assert(threw!SignatureException(thrown));
    }
}

@("port:oracle java.security.Signature#verify(byte[],int,int)")
unittest
{
    import std.exception : collectException;

    static bool threw(E)(Exception e)
    {
        return e !is null && typeid(e) is typeid(E);
    }

    import std.typecons : BlackHole;

    // R14: 1 recorded case(s) with a lone surrogate are replayed by their U+FFFD twin.
    // R26: 18 recorded case(s) with a null String or array argument are not replayed (a null D slice is empty).
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a")).verify(cast(byte[])[
        ], 1, 1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("abc")).verify(cast(byte[])[
            1
        ], (-1), (-1)));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("ABC")).verify(cast(byte[])[
            0, 1, -1
        ], 2, 2));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a-b"))
                .verify(cast(byte[])[127, -128], 3, 3));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rw-r--r--"))
                .verify(cast(byte[])[], 10, 10));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("0")).verify(cast(byte[])[
            1
        ], 31, 31));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("123")).verify(cast(byte[])[
            0, 1, -1
        ], 32, 32));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("-1"))
                .verify(cast(byte[])[127, -128], 63, 63));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\u00E9t\u00E9"))
                .verify(cast(byte[])[], 100, 100));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\U0001F600"))
                .verify(cast(byte[])[1], (-100), (-100)));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("signature is null"))
                .verify(cast(byte[])[127, -128], 256, 256));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("object not initialized for "))
                .verify(cast(byte[])[], 65_535, 65_535));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("verification"))
                .verify(cast(byte[])[1], 65_536, 65_536));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("")).verify(cast(byte[])[
            0, 1, -1
        ], 2_147_483_647, 2_147_483_647));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a"))
                .verify(cast(byte[])[127, -128], int.min, int.min));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("ABC"))
                .verify(cast(byte[])[], (-2_147_483_647), (-2_147_483_647)));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a-b"))
                .verify(cast(byte[])[1], 305_419_896, 305_419_896));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rwx")).verify(cast(byte[])[
            0, 1, -1
        ], (-305_419_896), (-305_419_896)));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\U0001F600"))
                .verify(cast(byte[])[127, -128], 1000, 2_147_483_646));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("offset or length is less than 0"))
                .verify(cast(byte[])[1], (-305_419_896), 1000));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("verification"))
                .verify(cast(byte[])[0, 1, -1], 2_147_483_646, 256));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("ABC")).verify(cast(byte[])[
            0, 1, -1
        ], 2_147_483_646, 0));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("123")).verify(cast(byte[])[
        ], 10, (-305_419_896)));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("object not initialized for "))
                .verify(cast(byte[])[1], (-305_419_896), 0));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rwx"))
                .verify(cast(byte[])[], (-305_419_896), 305_419_896));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(" "))
                .verify(cast(byte[])[127, -128], int.min, 32));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rw-r--r--"))
                .verify(cast(byte[])[0, 1, -1], 32, 1));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rwx")).verify(cast(byte[])[
            0, 1, -1
        ], 2, 2_147_483_646));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)(" ")).verify(cast(byte[])[
            0, 1, -1
        ], (-305_419_896), 256));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rw-r--r--"))
                .verify(cast(byte[])[1], 65_536, 65_535));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("a-b"))
                .verify(cast(byte[])[127, -128], 0, 1000));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("abc")).verify(cast(byte[])[
            0, 1, -1
        ], 0, 7));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\U0001F600"))
                .verify(cast(byte[])[127, -128], 1000, 10));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("rw-r--r--"))
                .verify(cast(byte[])[127, -128], 2, 32));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\u00E9t\u00E9"))
                .verify(cast(byte[])[0, 1, -1], (-305_419_896), 255));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\U0001F600"))
                .verify(cast(byte[])[0, 1, -1], 7, 2_147_483_646));
        assert(threw!SignatureException(thrown));
    }
    {
        auto thrown = collectException((cast(Signature) new BlackHole!(Signature)("\uFFFD"))
                .verify(cast(byte[])[0, 1, -1], 255, 255));
        assert(threw!SignatureException(thrown));
    }
}
// port:end
