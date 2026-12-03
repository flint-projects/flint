/*
 * Copyright (c) 1996, 2024, Oracle and/or its affiliates. All rights reserved.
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

// Modified by the Flint authors.
// Ported from openjdk 21.0.13, src/java.base/share/classes/java/security/Provider.java.
module flint.java.security.provider;

import flint.java.lang.javaobject : JavaObject;
import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.security.internal.algorithms : Algorithm, attribute, findProvider, findService,
    lookup, ProviderId, providerInfo, providerName, providerVersion, serviceName, ServiceType;

@safe:

/++
A security provider: a name, a version and a set of services that implement Java security algorithms.

Flint's providers are build-time tables (AGENTS.md: no runtime registration, no class-name construction). The
installed providers are Temurin's, in Temurin's preference order, and offer exactly the services the pinned OpenSSL
implements (`flint.java.security.internal.algorithms`). `Security.getProvider(name)` and every engine class's
`getProvider()` return one of them.

Java's `Provider` extends `Properties`, a mutable `Hashtable`; this one has no property view, and `putService`,
`removeService` and the `Properties` methods aren't ported. A subclass constructs with a name, version and info and
offers no services, so `getInstance(algorithm, provider)` with it throws `NoSuchAlgorithmException`.
+/
abstract class Provider
{
    mixin JavaObject;

    private string name;
    private string versionStr;
    private string info;
    private bool isInstalled;
    private ProviderId id;

    /// Constructs a provider with the specified name, version string and information.
    protected this(string name, string versionStr, string info) pure nothrow @nogc
    {
        this.name = name;
        this.versionStr = versionStr;
        this.info = info;
    }

    // An installed provider: Temurin's facts, and the table's services.
    private this(ProviderId id) pure nothrow @nogc
    {
        this(providerName(id), providerVersion(id), providerInfo(id));
        this.isInstalled = true;
        this.id = id;
    }

    /// The installed provider named `name` (exact comparison), or null: `Security.getProvider(name)`.
    package(flint) static Provider installed(scope const(char)[] name) pure nothrow
    {
        ProviderId found;
        return findProvider(name, found) ? new InstalledProvider(found) : null;
    }

    /// The installed provider `id`.
    package(flint) static Provider installed(ProviderId id) pure nothrow
    {
        return new InstalledProvider(id);
    }

    /// The installed provider this is, when it is one.
    package(flint) bool installedId(out ProviderId id) const pure nothrow @nogc
    {
        id = this.id;
        return isInstalled;
    }

    /// Applies the supplied configuration argument to this provider. Flint's providers take no configuration.
    Provider configure(string configArg)
    {
        throw new UnsupportedOperationException("configure is not supported");
    }

    /// Whether this provider has been configured: always true, as none needs configuration.
    bool isConfigured() const pure nothrow @nogc
    {
        return true;
    }

    /// The name of this provider.
    string getName() const pure nothrow @nogc
    {
        return name;
    }

    /// The version of this provider, parsed from its version string as Java does: the first two dot-separated
    /// parts, without a "-" or "+" suffix, or 0 when that isn't a number.
    double getVersion() const pure nothrow @nogc
    {
        return parseVersion(versionStr);
    }

    /// The version string of this provider.
    string getVersionStr() const pure nothrow @nogc
    {
        return versionStr;
    }

    /// A human-readable description of the provider and its services.
    string getInfo() const pure nothrow @nogc
    {
        return info;
    }

    /// The name and the version string of this provider: "SunJCE version 21".
    override string toString() const pure nothrow
    {
        return name ~ " version " ~ versionStr;
    }

    /// The service of this provider that implements `algorithm` (a standard name or an alias, compared ignoring
    /// case as Java does) of engine class `type`, or null.
    Service getService(string type, string algorithm)
    {
        if (type is null || algorithm is null)
            throw new NullPointerException();
        ServiceType service;
        if (!isInstalled || !findService(type, service))
            return null;
        auto entry = lookup(service, id, algorithm);
        return entry is null ? null : new ProviderService(this, entry);
    }

    /// Providers are equal when they are the same installed provider, or the same object.
    bool equals(scope const Object other) const pure nothrow @nogc
    {
        if (this is other)
            return true;
        auto that = cast(const Provider) other;
        return isInstalled && that !is null && that.isInstalled && that.id == id;
    }

    /// A hash consistent with `equals`.
    int hashCode() const pure nothrow @nogc
    {
        return stringHash(name);
    }

    /// The description of one service; see `ProviderService`.
    alias Service = ProviderService;
}

/++
`Provider.Service`, hoisted to module level (R13) and exposed as `Provider.Service`:
The description of a security algorithm offered by a provider: its engine class (type), standard algorithm
name, aliases and attributes. Services are table rows; `newInstance` (reflection) isn't ported, and each engine
class's `getInstance` constructs the implementation itself.
+/
final class ProviderService
{
    mixin JavaObject;

    private Provider provider;
    private immutable(Algorithm)* entry;

    private this(Provider provider, immutable(Algorithm)* entry) pure nothrow @nogc
    {
        this.provider = provider;
        this.entry = entry;
    }

    /// The engine class of this service, such as "MessageDigest".
    string getType() const pure nothrow @nogc
    {
        return serviceName(entry.type);
    }

    /// The standard name of the algorithm this service implements.
    string getAlgorithm() const pure nothrow @nogc
    {
        return entry.name;
    }

    /// The provider of this service.
    Provider getProvider() pure nothrow @nogc
    {
        return provider;
    }

    /// The value of the attribute named `name` (compared ignoring case), or null.
    string getAttribute(string name) const
    {
        if (name is null)
            throw new NullPointerException();
        return attribute(*entry, name);
    }

    /// Services are equal when they describe the same table row.
    bool equals(scope const Object other) const pure nothrow @nogc
    {
        auto that = cast(const ProviderService) other;
        return that !is null && that.entry is entry;
    }

    /// A hash consistent with `equals`.
    int hashCode() const pure nothrow @nogc
    {
        return stringHash(entry.name) * 31 + entry.type;
    }

    package(flint) immutable(Algorithm)* algorithmEntry() const pure nothrow @nogc
    {
        return entry;
    }
}

/// One of Temurin's installed providers, backed by the build-time table.
private final class InstalledProvider : Provider
{
    this(ProviderId id) pure nothrow @nogc
    {
        super(id);
    }
}

// Java's String.hashCode over an ASCII name.
private int stringHash(scope const(char)[] text) pure nothrow @nogc
{
    int hash;
    foreach (ch; text)
        hash = 31 * hash + ch;
    return hash;
}

// Provider.parseVersionStr: the first two dot-separated parts, cut at '-' or '+', as a decimal number; 0 when that
// isn't one.
private double parseVersion(scope const(char)[] text) pure nothrow @nogc
{
    size_t end;
    size_t dots;
    while (end < text.length && !(text[end] == '.' && ++dots == 2))
        end++;
    text = text[0 .. end];
    foreach (cut; ['-', '+'])
    {
        foreach (index, ch; text)
        {
            if (ch == cut && index > 0)
            {
                text = text[0 .. index];
                break;
            }
        }
    }
    double whole = 0;
    double scale = 0;
    bool digits;
    foreach (ch; text)
    {
        if (ch == '.' && scale == 0)
            scale = 1;
        else if (ch >= '0' && ch <= '9')
        {
            digits = true;
            if (scale == 0)
                whole = whole * 10 + (ch - '0');
            else
            {
                scale /= 10;
                whole += (ch - '0') * scale;
            }
        }
        else
            return 0;
    }
    return digits ? whole : 0;
}

@("Provider: installed providers carry Temurin's facts and table services")
unittest
{
    auto jce = Provider.installed("SunJCE");
    assert(jce !is null && jce.getName() == "SunJCE" && jce.getVersionStr() == "21");
    assert(jce.getVersion() == 21.0 && jce.toString() == "SunJCE version 21");
    assert(jce.isConfigured());
    assert(Provider.installed("sunjce") is null);
    auto mac = jce.getService("Mac", "hmacsha256");
    assert(mac !is null && mac.getAlgorithm() == "HmacSHA256" && mac.getType() == "Mac");
    assert(mac.getProvider() is jce);
    assert(mac.getAttribute("supportedkeyformats") == "RAW");
    assert(mac.getAttribute("Missing") is null);
    assert(jce.getService("Mac", "HmacSHA256x") is null);
    assert(jce.getService("mac", "HmacSHA256") is null);
    assert(jce.getService("MessageDigest", "SHA-256") is null);
    assert(jce == Provider.installed("SunJCE") && jce != Provider.installed("SUN"));
    assert(jce.getService("Mac", "HmacSHA256") == mac);
}

@("Provider: null type or algorithm throws NullPointerException")
unittest
{
    auto sun = Provider.installed("SUN");
    foreach (call; [
        () => sun.getService(null, "SHA-256"), () => sun.getService("MessageDigest", null)
    ])
    {
        bool thrown;
        try
            call();
        catch (NullPointerException)
            thrown = true;
        assert(thrown);
    }
}

@("Provider: Java's version-string parsing")
unittest
{
    assert(parseVersion("21") == 21.0);
    assert(parseVersion("1.2.3") == 1.2);
    assert(parseVersion("17-ea") == 17.0);
    assert(parseVersion("3+1") == 3.0);
    assert(parseVersion("x") == 0);
    assert(parseVersion("") == 0);
}
