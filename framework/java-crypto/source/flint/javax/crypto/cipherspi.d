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
// Ported from openjdk 21.0.13: src/java.base/share/classes/javax/crypto/
// CipherSpi.java
// Modified by the Flint authors.

/// The Java type `javax.crypto.CipherSpi`.
module flint.javax.crypto.cipherspi;

import flint.java.nio.bytebuffer : ByteBuffer;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 javax.crypto.CipherSpi sha256:83a072996f843c118c8d87f6b48c5fb2c835292cb20bf8a34a635eafb860d680
/// This class defines the Service Provider Interface (SPI) for the `Cipher` class. All the abstract methods in this
/// class must be implemented by each cryptographic service provider who wishes to supply the implementation of a
/// particular cipher algorithm. In order to create an instance of `Cipher`, which encapsulates an instance of this
/// `CipherSpi` class, an application calls one of the `getInstance` factory methods of the `Cipher` engine class and
/// specifies the requested transformation. Optionally, the application may also specify the name of a provider. A
/// transformation is a string that describes the operation (or set of operations) to be performed on the given input,
/// to produce some output. A transformation always includes the name of a cryptographic algorithm (e.g., AES), and may
/// be followed by a feedback mode and padding scheme. A transformation is of the form: "algorithm/mode/padding" or
/// "algorithm" <P> (in the latter case, provider-specific default values for the mode and padding scheme are used). For
/// example, the following is a valid transformation: Cipher c = Cipher.getInstance("AES/CBC/PKCS5Padding"); A provider
/// may supply a separate class for each combination of algorithm/mode/padding, or may decide to provide more generic
/// classes representing sub-transformations corresponding to algorithm or algorithm/mode or algorithm//padding (note
/// the double slashes), in which case the requested mode and/or padding are set automatically by the `getInstance`
/// methods of `Cipher`, which invoke the `engineSetMode` and `engineSetPadding` methods of the provider's subclass of
/// `CipherSpi`. A `Cipher` property in a provider master class may have one of the following formats: // provider's
/// subclass of "CipherSpi" implements "algName" with // pluggable mode and padding `Cipher.`algName // provider's
/// subclass of "CipherSpi" implements "algName" in the // specified "mode", with pluggable padding
/// `Cipher.`algName/mode // provider's subclass of "CipherSpi" implements "algName" with the // specified "padding",
/// with pluggable mode `Cipher.`algName//padding // provider's subclass of "CipherSpi" implements "algName" with the //
/// specified "mode" and "padding" `Cipher.`algName/mode/padding For example, a provider may supply a subclass of
/// `CipherSpi` that implements AES/ECB/PKCS5Padding, one that implements AES/CBC/PKCS5Padding, one that implements
/// AES/CFB/PKCS5Padding, and yet another one that implements AES/OFB/PKCS5Padding. That provider would have the
/// following `Cipher` properties in its master class: `Cipher.`AES/ECB/PKCS5Padding `Cipher.`AES/CBC/PKCS5Padding
/// `Cipher.`AES/CFB/PKCS5Padding `Cipher.`AES/OFB/PKCS5Padding Another provider may implement a class for each of the
/// above modes (i.e., one class for ECB, one for CBC, one for CFB, and one for OFB), one class for PKCS5Padding, and a
/// generic AES class that subclasses from `CipherSpi`. That provider would have the following `Cipher` properties in
/// its master class: `Cipher.`AES The `getInstance` factory method of the `Cipher` engine class follows these rules in
/// order to instantiate a provider's implementation of `CipherSpi` for a transformation of the form "algorithm": Check
/// if the provider has registered a subclass of `CipherSpi` for the specified "algorithm". If the answer is YES,
/// instantiate this class, for whose mode and padding scheme default values (as supplied by the provider) are used. If
/// the answer is NO, throw a `NoSuchAlgorithmException` exception. The `getInstance` factory method of the `Cipher`
/// engine class follows these rules in order to instantiate a provider's implementation of `CipherSpi` for a
/// transformation of the form "algorithm/mode/padding": Check if the provider has registered a subclass of `CipherSpi`
/// for the specified "algorithm/mode/padding" transformation. If the answer is YES, instantiate it. If the answer is
/// NO, go to the next step. Check if the provider has registered a subclass of `CipherSpi` for the sub-transformation
/// "algorithm/mode". If the answer is YES, instantiate it, and call `engineSetPadding(padding)` on the new instance. If
/// the answer is NO, go to the next step. Check if the provider has registered a subclass of `CipherSpi` for the
/// sub-transformation "algorithm//padding" (note the double slashes). If the answer is YES, instantiate it, and call
/// `engineSetMode(mode)` on the new instance. If the answer is NO, go to the next step. Check if the provider has
/// registered a subclass of `CipherSpi` for the sub-transformation "algorithm". If the answer is YES, instantiate it,
/// and call `engineSetMode(mode)` and `engineSetPadding(padding)` on the new instance. If the answer is NO, throw a
/// `NoSuchAlgorithmException` exception.
abstract class CipherSpi
{
    /// Sets the mode of this cipher.
    protected abstract void engineSetMode(string mode);

    /// Sets the padding mechanism of this cipher.
    protected abstract void engineSetPadding(string padding);

    /// Returns the block size (in bytes).
    protected abstract int engineGetBlockSize();

    /// Returns the length in bytes that an output buffer would need to be in order to hold the result of the next
    /// `update` or `doFinal` operation, given the input length `inputLen` (in bytes). This call takes into account any
    /// unprocessed (buffered) data from a previous `update` call, padding, and AEAD tagging. The actual output length
    /// of the next `update` or `doFinal` call may be smaller than the length returned by this method.
    protected abstract int engineGetOutputSize(int inputLen);

    /// Returns the initialization vector (IV) in a new buffer. This is useful in the context of password-based
    /// encryption or decryption, where the IV is derived from a user-provided passphrase.
    protected abstract byte[] engineGetIV();

    /// Continues a multiple-part encryption or decryption operation (depending on how this `CipherSpi` object was
    /// initialized), processing another data part. The first `inputLen` bytes in the `input` buffer, starting at
    /// `inputOffset` inclusive, are processed, and the result is stored in a new buffer.
    protected abstract byte[] engineUpdate(byte[] input, int inputOffset, int inputLen);

    /// Continues a multiple-part encryption or decryption operation (depending on how this `CipherSpi` object was
    /// initialized), processing another data part. The first `inputLen` bytes in the `input` buffer, starting at
    /// `inputOffset` inclusive, are processed, and the result is stored in the `output` buffer, starting at
    /// `outputOffset` inclusive. If the `output` buffer is too small to hold the result, a `ShortBufferException` is
    /// thrown.
    protected abstract int engineUpdate(byte[] input, int inputOffset, int inputLen, byte[] output, int outputOffset);

    /// Encrypts or decrypts data in a single-part operation, or finishes a multiple-part operation. The data is
    /// encrypted or decrypted, depending on how this `CipherSpi` object was initialized. The first `inputLen` bytes in
    /// the `input` buffer, starting at `inputOffset` inclusive, and any input bytes that may have been buffered during
    /// a previous `update` operation, are processed, with padding (if requested) being applied. If an AEAD mode (such
    /// as GCM or CCM) is being used, the authentication tag is appended in the case of encryption, or verified in the
    /// case of decryption. The result is stored in a new buffer. Upon finishing, this method resets this `CipherSpi`
    /// object to the state it was in when previously initialized via a call to `engineInit`. That is, the object is
    /// reset and available to encrypt or decrypt (depending on the operation mode that was specified in the call to
    /// `engineInit`) more data. Note: if any exception is thrown, this `CipherSpi` object may need to be reset before
    /// it can be used again.
    protected abstract byte[] engineDoFinal(byte[] input, int inputOffset, int inputLen);

    /// Encrypts or decrypts data in a single-part operation, or finishes a multiple-part operation. The data is
    /// encrypted or decrypted, depending on how this `CipherSpi` object was initialized. The first `inputLen` bytes in
    /// the `input` buffer, starting at `inputOffset` inclusive, and any input bytes that may have been buffered during
    /// a previous `update` operation, are processed, with padding (if requested) being applied. If an AEAD mode such as
    /// GCM or CCM is being used, the authentication tag is appended in the case of encryption, or verified in the case
    /// of decryption. The result is stored in the `output` buffer, starting at `outputOffset` inclusive. If the
    /// `output` buffer is too small to hold the result, a `ShortBufferException` is thrown. Upon finishing, this method
    /// resets this `CipherSpi` object to the state it was in when previously initialized via a call to `engineInit`.
    /// That is, the object is reset and available to encrypt or decrypt (depending on the operation mode that was
    /// specified in the call to `engineInit`) more data. Note: if any exception is thrown, this `CipherSpi` object may
    /// need to be reset before it can be used again.
    protected abstract int engineDoFinal(byte[] input, int inputOffset, int inputLen, byte[] output, int outputOffset);

    // port:pending javax.crypto.CipherSpi#bufferCrypt(ByteBuffer,ByteBuffer,boolean): the body is not written yet (--strip-pending)

    // port:pending javax.crypto.CipherSpi#engineDoFinal(ByteBuffer,ByteBuffer): the body is not written yet (--strip-pending)

    // port:pending javax.crypto.CipherSpi#engineGetKeySize(Key): type java.security.Key is not mapped to a D symbol

    // port:pending javax.crypto.CipherSpi#engineGetParameters(): type java.security.AlgorithmParameters is not mapped to a D symbol

    // port:pending javax.crypto.CipherSpi#engineInit(int,Key,AlgorithmParameterSpec,SecureRandom): type java.security.Key is not mapped to a D symbol

    // port:pending javax.crypto.CipherSpi#engineInit(int,Key,AlgorithmParameters,SecureRandom): type java.security.Key is not mapped to a D symbol

    // port:pending javax.crypto.CipherSpi#engineInit(int,Key,SecureRandom): type java.security.Key is not mapped to a D symbol

    // port:pending javax.crypto.CipherSpi#engineUnwrap(byte[],String,int): type java.security.Key is not mapped to a D symbol

    // port:pending javax.crypto.CipherSpi#engineUpdate(ByteBuffer,ByteBuffer): the body is not written yet (--strip-pending)

    // port:pending javax.crypto.CipherSpi#engineUpdateAAD(ByteBuffer): the body is not written yet (--strip-pending)

    // port:pending javax.crypto.CipherSpi#engineUpdateAAD(byte[],int,int): the body is not written yet (--strip-pending)

    // port:pending javax.crypto.CipherSpi#engineWrap(Key): type java.security.Key is not mapped to a D symbol

    // port:pending javax.crypto.CipherSpi#getTempArraySize(int): the body is not written yet (--strip-pending)
}
// port:end
