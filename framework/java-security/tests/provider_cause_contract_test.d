// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module provider_cause_contract_test;

import flint.java.lang : IllegalStateException;
import flint.java.security.providerexception : ProviderException;

@safe:

@("A message-only ProviderException accepts its first cause")
unittest
{
    auto cause = new Exception("reason");
    auto failure = new ProviderException("detail");
    assert(failure.initCause(cause) is failure);
    assert(failure.getCause() is cause);
}

@("An explicit null ProviderException cause cannot be initialized again")
unittest
{
    auto cause = new Exception("reason");
    auto failure = new ProviderException("detail", null);
    try
    {
        failure.initCause(cause);
        assert(0, "explicit null cause was accepted for reinitialization");
    }
    catch (IllegalStateException expected)
    {
        assert(failure.getCause() is null);
    }
}
