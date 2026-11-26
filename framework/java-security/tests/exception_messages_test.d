// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module exception_messages_test;
import std.meta : AliasSeq;

import flint.java.security : DigestException, GeneralSecurityException, NoSuchAlgorithmException, ProviderException;

@safe:

@("Java Security exceptions treat empty and null detail messages as absent")
unittest
{
    auto cause = new Exception("cause");
    string storage = "unused";
    foreach (message; [storage[0 .. 0], cast(string) null])
    {
        static foreach (SecurityException; AliasSeq!(GeneralSecurityException, DigestException,
                NoSuchAlgorithmException, ProviderException))
        {
            {
                auto detailOnly = new SecurityException(message);
                auto withCause = new SecurityException(message, cause);
                assert(detailOnly.getMessage() is null);
                assert(withCause.getMessage() is null);
                assert(detailOnly.toString() == typeid(detailOnly).name);
                assert(withCause.toString() == typeid(withCause).name);
            }
        }
    }
}

@("Java Security exceptions preserve nonempty detail and the original cause")
unittest
{
    auto cause = new Exception("cause");
    static foreach (SecurityException; AliasSeq!(GeneralSecurityException, DigestException,
            NoSuchAlgorithmException, ProviderException))
    {
        {
            auto failure = new SecurityException("detail", cause);
            assert(failure.getMessage() == "detail");
            assert(failure.toString() == typeid(failure).name ~ ": detail");
            static if (is(SecurityException == ProviderException))
                assert(failure.getCause() is cause);
            else
                assert(failure.next is cause);
        }
    }
}
