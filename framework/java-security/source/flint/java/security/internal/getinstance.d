// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/++
The engine binding of `sun.security.jca.GetInstance` and `Security.getImpl`: the service an engine class's
`getInstance` uses, or the exception Temurin throws, with Java's message.

The lookups themselves are `flint.java.security.internal.algorithms` (pure, `nothrow @nogc`); this module only adds
the Java boundary: `NoSuchAlgorithmException`, `NoSuchProviderException` and `IllegalArgumentException`.
+/
module flint.java.security.internal.getinstance;

import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.security.internal.algorithms : Algorithm, findProvider, findService, lookup,
    ProviderId, serviceName, ServiceType;
import flint.java.security.nosuchalgorithmexception : NoSuchAlgorithmException;
import flint.java.security.nosuchproviderexception : NoSuchProviderException;
import flint.java.security.provider : Provider;
import flint.java.security.securerandom : SecureRandom;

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
    const id = requireProvider(provider);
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

/// The `getService` overloads by JCA type name ("KeyGenerator"), as OpenJDK's bodies pass it: an engine class the
/// table doesn't know has no services, so the lookup fails with the same message.
Service getService(string type, string algorithm)
{
    ServiceType service;
    if (!findService(type, service))
        throw new NoSuchAlgorithmException(algorithm ~ " " ~ type ~ " not available");
    return getService(service, algorithm);
}

/// ditto, from the named provider.
Service getService(string type, string algorithm, string provider)
{
    ServiceType service;
    if (findService(type, service))
        return getService(service, algorithm, provider);
    requireProvider(provider);
    throw new NoSuchAlgorithmException("no such algorithm: " ~ algorithm ~ " for provider " ~ provider);
}

// The installed provider a name selects, or Java's IllegalArgumentException / NoSuchProviderException.
private ProviderId requireProvider(string provider)
{
    if (provider.length == 0)
        throw new IllegalArgumentException("missing provider");
    ProviderId id;
    if (!findProvider(provider, id))
        throw new NoSuchProviderException("no such provider: " ~ provider);
    return id;
}

/// ditto, from the specified provider object.
Service getService(string type, string algorithm, Provider provider)
{
    ServiceType service;
    if (findService(type, service))
        return getService(service, algorithm, provider);
    if (provider is null)
        throw new IllegalArgumentException("missing provider");
    throw new NoSuchAlgorithmException("no such algorithm: " ~ algorithm ~ " for provider " ~ provider.getName());
}

/// `JCAUtil.getDefSecureRandom()`: null, which every engine SPI reads as the pinned OpenSSL's DRBG (typed, so an
/// overloaded `init(..., random)` stays unambiguous).
SecureRandom defaultSecureRandom() pure nothrow @nogc
{
    return null;
}

/// `JCAUtil.getTempArraySize(totalSize)`: at most 4096 bytes.
int tempArraySize(int totalSize) pure nothrow @nogc
{
    return totalSize < 4096 ? totalSize : 4096;
}

/// `Security.getProperty(key)` for the keys the engine classes read: Temurin's conf/security/java.security values
/// (Flint has no security properties file); null for every other key.
string securityProperty(string key) pure nothrow @nogc
{
    switch (key)
    {
    case "ssl.KeyManagerFactory.algorithm":
        return "SunX509";
    case "ssl.TrustManagerFactory.algorithm":
        return "PKIX";
    default:
        return null;
    }
}

@("getinstance: Java's messages for unknown algorithms and providers")
unittest
{
    string message(string delegate() @safe call)
    {
        try
            return call();
        catch (Exception e)
            return typeid(e).name ~ ": " ~ e.msg;
    }

    enum nsae = "flint.java.security.nosuchalgorithmexception.NoSuchAlgorithmException: ";
    enum iae = "flint.java.lang.illegalargumentexception.IllegalArgumentException: ";
    enum nspe = "flint.java.security.nosuchproviderexception.NoSuchProviderException: ";
    assert(getService(ServiceType.mac, "hmacSHA256").entry.name == "HmacSHA256");
    assert(message(() => getService(ServiceType.mac, "HmacFoo").entry.name) == nsae ~ "HmacFoo Mac not available");
    assert(message(() => getService(ServiceType.mac, "HmacSHA256", "").entry.name) == iae ~ "missing provider");
    assert(message(() => getService(ServiceType.mac, "HmacSHA256", "BC").entry.name) == nspe ~ "no such provider: BC");
    assert(message(() => getService(ServiceType.mac, "HmacSHA256", "SUN")
            .entry.name) == nsae ~ "no such algorithm: HmacSHA256 for provider SUN");
    assert(getService(ServiceType.mac, "HmacSHA256", "SunJCE").provider.getName() == "SunJCE");
    auto jce = Provider.installed("SunJCE");
    assert(getService(ServiceType.mac, "HmacSHA256", jce).provider is jce);
    assert(message(() => getService(ServiceType.mac, "HmacSHA256", cast(Provider) null)
            .entry.name) == iae ~ "missing provider");
    assert(message(() => getService("NoSuchEngine", "x", "BC").entry.name) == nspe ~ "no such provider: BC");
}
