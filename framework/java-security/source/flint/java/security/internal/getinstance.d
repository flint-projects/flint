// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/++
The engine binding of `sun.security.jca.GetInstance` and `Security.getImpl`: the service an engine class's
`getInstance` uses, or the exception Temurin throws, with Java's message.

The lookups themselves are `flint.java.security.internal.algorithms` (pure, `nothrow @nogc`); this module only adds
the Java boundary: `NoSuchAlgorithmException`, `NoSuchProviderException` and `IllegalArgumentException`.
+/
module flint.java.security.internal.getinstance;

import flint.java.lang.runtimeexception : IllegalArgumentException;
import flint.java.security.internal.algorithms : Algorithm, findProvider, lookup, ProviderId,
    serviceName, ServiceType;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.nosuchproviderexception : NoSuchProviderException;
import flint.java.security.provider : Provider;

@safe:

/// A service and the provider object that offers it: `GetInstance.Instance` without the reflective `impl`.
struct Service
{
    immutable(Algorithm)* entry; /// The table row.
    Provider provider; /// The provider `getProvider()` returns.
}

/// `GetInstance.getInstance(type, clazz, algorithm)`: the first provider's service, or
/// `NoSuchAlgorithmException("<algorithm> <type> not available")`.
Service getService(ServiceType type, string algorithm)
{
    auto entry = lookup(type, algorithm);
    if (entry is null)
        throw new NoSuchAlgorithmException(algorithm ~ " " ~ serviceName(type) ~ " not available");
    return Service(entry, Provider.installed(entry.provider));
}

/// `GetInstance.getService(type, algorithm, String provider)`: `IllegalArgumentException("missing provider")` for a
/// null or empty name, `NoSuchProviderException("no such provider: <name>")` for an unknown one, and
/// `NoSuchAlgorithmException("no such algorithm: <algorithm> for provider <name>")` when it lacks the service.
Service getService(ServiceType type, string algorithm, string provider)
{
    if (provider.length == 0)
        throw new IllegalArgumentException("missing provider");
    ProviderId id;
    if (!findProvider(provider, id))
        throw new NoSuchProviderException("no such provider: " ~ provider);
    auto entry = lookup(type, id, algorithm);
    if (entry is null)
        throw new NoSuchAlgorithmException("no such algorithm: " ~ algorithm ~ " for provider " ~ provider);
    return Service(entry, Provider.installed(id));
}

/// `GetInstance.getService(type, algorithm, Provider provider)`: `IllegalArgumentException("missing provider")` for
/// null, and `NoSuchAlgorithmException("no such algorithm: <algorithm> for provider <name>")` when the provider
/// lacks the service (a subclass of `Provider` offers none).
Service getService(ServiceType type, string algorithm, Provider provider)
{
    if (provider is null)
        throw new IllegalArgumentException("missing provider");
    ProviderId id;
    auto entry = provider.installedId(id) ? lookup(type, id, algorithm) : null;
    if (entry is null)
        throw new NoSuchAlgorithmException("no such algorithm: " ~ algorithm ~ " for provider " ~ provider.getName());
    return Service(entry, provider);
}

@("getinstance: Java's messages for unknown algorithms and providers")
unittest
{
    string message(void delegate() @safe call)
    {
        try
            call();
        catch (Exception e)
            return typeid(e).name ~ ": " ~ e.msg;
        return null;
    }

    assert(getService(ServiceType.mac, "hmacSHA256").entry.name == "HmacSHA256");
    assert(message(() { getService(ServiceType.mac, "HmacFoo"); }) == "flint.java.security.nosuchalgorithmexception.NoSuchAlgorithmException: HmacFoo Mac not available");
    assert(message(() { getService(ServiceType.mac, "HmacSHA256", ""); }) == "flint.java.lang.runtimeexception.IllegalArgumentException: missing provider");
    assert(message(() { getService(ServiceType.mac, "HmacSHA256", "BC"); }) == "flint.java.security.nosuchproviderexception.NoSuchProviderException: no such provider: BC");
    assert(message(() { getService(ServiceType.mac, "HmacSHA256", "SUN"); }) == "flint.java.security.nosuchalgorithmexception.NoSuchAlgorithmException: no such algorithm: HmacSHA256 for provider SUN");
    assert(getService(ServiceType.mac, "HmacSHA256", "SunJCE").provider.getName() == "SunJCE");
    auto jce = Provider.installed("SunJCE");
    assert(getService(ServiceType.mac, "HmacSHA256", jce).provider is jce);
    assert(message(() { getService(ServiceType.mac, "HmacSHA256", cast(Provider) null); }) == "flint.java.lang.runtimeexception.IllegalArgumentException: missing provider");
}
