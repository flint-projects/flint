// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/++
The JCA provider engine: build-time service lookup over `algorithmdata`'s table.

It stands in for `sun.security.jca.GetInstance`, `ProviderList` and `Provider.getService` of the JDK
(docs/spring/phase2/jdk-engines.md, "Provider lookup"). There is no runtime registration, ServiceLoader or
class-name construction (AGENTS.md): a lookup returns a table row, and each facade's `getInstance` builds the
OpenSSL-backed SPI that row's `Kind` names. Names compare as Temurin's `ServiceKey` does, after
`toUpperCase(Locale.ENGLISH)`, so aliases, OIDs and `OID.` prefixes resolve exactly as on the JDK.

Every function is `pure nothrow @nogc`: the Java messages are built by the facades, which own the exceptions.
+/
module flint.java.security.internal.algorithms;

public import flint.java.security.internal.algorithmdata : Algorithm, Kind, ProviderId, ServiceType;
import flint.java.security.internal.algorithmdata : algorithms, providerFacts, serviceStart, serviceTypeNames;

@safe:
pure nothrow @nogc:

/// The first service of `type`, in provider preference order, whose standard name or an alias equals `name` as
/// `Provider.getService` compares it. Null when no provider has it.
immutable(Algorithm)* lookup(ServiceType type, scope const(char)[] name)
{
    foreach (ref entry; servicesOf(type))
        if (matches(entry, name))
            return &entry;
    return null;
}

/// The service of `type` named `name` that `provider` offers, or null.
immutable(Algorithm)* lookup(ServiceType type, ProviderId provider, scope const(char)[] name)
{
    foreach (ref entry; servicesOf(type))
        if (entry.provider == provider && matches(entry, name))
            return &entry;
    return null;
}

/// The table rows of one engine class, in provider preference order.
immutable(Algorithm)[] servicesOf(ServiceType type)
{
    return algorithms[serviceStart[type] .. serviceStart[type + 1]];
}

/// Every table row, sorted by engine class, provider preference and name.
immutable(Algorithm)[] allServices()
{
    return algorithms;
}

/// The installed provider named `name`. Provider names compare exactly, as `ProviderList.getProvider` does.
bool findProvider(scope const(char)[] name, out ProviderId provider)
{
    foreach (index, facts; providerFacts)
    {
        if (facts[0] == name)
        {
            provider = cast(ProviderId) index;
            return true;
        }
    }
    return false;
}

/// `Provider.getName()` of an installed provider.
string providerName(ProviderId provider)
{
    return providerFacts[provider][0];
}

/// `Provider.getVersionStr()` of an installed provider.
string providerVersion(ProviderId provider)
{
    return providerFacts[provider][1];
}

/// `Provider.getInfo()` of an installed provider.
string providerInfo(ProviderId provider)
{
    return providerFacts[provider][2];
}

/// The JCA engine class name of `type`, such as "MessageDigest".
string serviceName(ServiceType type)
{
    return serviceTypeNames[type];
}

/// The engine class whose JCA name is `name`, compared as `Provider.getService` compares types (exactly).
bool findService(scope const(char)[] name, out ServiceType type)
{
    foreach (index, known; serviceTypeNames)
    {
        if (known == name)
        {
            type = cast(ServiceType) index;
            return true;
        }
    }
    return false;
}

/// `Provider.Service.getAttribute(name)`: the value of the attribute whose name equals `name` ignoring ASCII case,
/// or null. Attribute names are ASCII, as the JDK's `UString` keys compare them.
string attribute(ref immutable Algorithm entry, scope const(char)[] name)
{
    string rest = entry.attributes;
    while (rest.length != 0)
    {
        size_t end;
        while (end < rest.length && rest[end] != '\n')
            end++;
        const line = rest[0 .. end];
        size_t equals;
        while (equals < line.length && line[equals] != '=')
            equals++;
        if (equals < line.length && equalsAsciiIgnoreCase(line[0 .. equals], name))
            return line[equals + 1 .. $];
        rest = end < rest.length ? rest[end + 1 .. $] : null;
    }
    return null;
}

/// Each alias of `entry`, in the table's sorted order.
struct Aliases
{
pure nothrow @nogc:
    private string rest;

    bool empty() const
    {
        return rest.length == 0;
    }

    string front() const
    {
        size_t end;
        while (end < rest.length && rest[end] != ',')
            end++;
        return rest[0 .. end];
    }

    void popFront()
    {
        size_t end;
        while (end < rest.length && rest[end] != ',')
            end++;
        rest = end < rest.length ? rest[end + 1 .. $] : null;
    }
}

/// ditto
Aliases aliasesOf(ref immutable Algorithm entry)
{
    return Aliases(entry.aliases);
}

/// Whether `entry`'s standard name or one of its aliases equals `name` after Java's English upper-casing.
bool matches(ref immutable Algorithm entry, scope const(char)[] name)
{
    if (equalsUpper(name, entry.name))
        return true;
    foreach (alias_; aliasesOf(entry))
        if (equalsUpper(name, alias_))
            return true;
    return false;
}

/++
Whether `input.toUpperCase(Locale.ENGLISH)` equals `ascii.toUpperCase(Locale.ENGLISH)`, for an ASCII `ascii`.

Besides ASCII letters, exactly ten code points upper-case to ASCII text in Java 21 (checked over every code point on
the pinned Temurin): U+00DF to "SS", U+0131 to "I", U+017F to "S", and the Latin ligatures U+FB00 to U+FB06. Any
other non-ASCII code point, and invalid UTF-8, can't match an ASCII name.
+/
bool equalsUpper(scope const(char)[] input, scope const(char)[] ascii)
{
    size_t at;
    size_t index;
    while (index < input.length)
    {
        const lead = cast(ubyte) input[index];
        if (lead < 0x80)
        {
            if (at >= ascii.length || upper(cast(char) lead) != upper(ascii[at]))
                return false;
            at++;
            index++;
            continue;
        }
        string expansion;
        if (!expandUpper(input, index, expansion))
            return false;
        foreach (ch; expansion)
        {
            if (at >= ascii.length || ch != upper(ascii[at]))
                return false;
            at++;
        }
    }
    return at == ascii.length;
}

// Decodes the non-ASCII code point at input[index] and, when it upper-cases to ASCII, sets its expansion and
// advances index past it.
private bool expandUpper(scope const(char)[] input, ref size_t index, out string expansion)
{
    const lead = cast(ubyte) input[index];
    if (lead >= 0xC2 && lead <= 0xDF && index + 1 < input.length)
    {
        const cp = ((lead & 0x1F) << 6) | (cast(ubyte) input[index + 1] & 0x3F);
        if ((cast(ubyte) input[index + 1] & 0xC0) != 0x80)
            return false;
        index += 2;
        switch (cp)
        {
        case 0x00DF:
            expansion = "SS";
            return true;
        case 0x0131:
            expansion = "I";
            return true;
        case 0x017F:
            expansion = "S";
            return true;
        default:
            return false;
        }
    }
    if (lead == 0xEF && index + 2 < input.length && cast(ubyte) input[index + 1] == 0xAC)
    {
        const last = cast(ubyte) input[index + 2];
        static immutable string[7] ligatures = ["FF", "FI", "FL", "FFI", "FFL", "ST", "ST"];
        if (last < 0x80 || last > 0x86)
            return false;
        index += 3;
        expansion = ligatures[last - 0x80];
        return true;
    }
    return false;
}

private char upper(char ch)
{
    return ch >= 'a' && ch <= 'z' ? cast(char)(ch - ('a' - 'A')) : ch;
}

private bool equalsAsciiIgnoreCase(scope const(char)[] left, scope const(char)[] right)
{
    if (left.length != right.length)
        return false;
    foreach (index, ch; left)
        if (upper(ch) != upper(right[index]))
            return false;
    return true;
}

@("algorithms: standard names, aliases and OIDs resolve as Temurin's ServiceKey")
unittest
{
    auto sha = lookup(ServiceType.messageDigest, "sha-256");
    assert(sha !is null && sha.name == "SHA-256" && sha.provider == ProviderId.sun);
    assert(lookup(ServiceType.messageDigest, "SHA") is lookup(ServiceType.messageDigest, "SHA-1"));
    assert(lookup(ServiceType.messageDigest, "OID.2.16.840.1.101.3.4.2.1") is sha);
    assert(lookup(ServiceType.messageDigest, "2.16.840.1.101.3.4.2.1") is sha);
    assert(lookup(ServiceType.messageDigest, "SHA-256 ") is null);
    assert(lookup(ServiceType.messageDigest, "MD2") is null);
    assert(lookup(ServiceType.mac, "hmacsha256").name == "HmacSHA256");
    assert(lookup(ServiceType.mac, "1.2.840.113549.2.9").name == "HmacSHA256");
    assert(lookup(ServiceType.signature, "sha256withrsa").provider == ProviderId.sunRsaSign);
    assert(lookup(ServiceType.signature, "PSS").name == "RSASSA-PSS");
    assert(lookup(ServiceType.keyPairGenerator, "EC").defaultKeySize == 384);
    assert(lookup(ServiceType.keyPairGenerator, "RSA").defaultKeySize == 3072);
    assert(lookup(ServiceType.keyGenerator, "AES").defaultKeySize == 256);
    assert(lookup(ServiceType.keyGenerator, "HmacSHA1").defaultKeySize == 512);
    assert(lookup(ServiceType.cipher, "aes/gcm/nopadding").kind == Kind.aesGcm);
    assert(lookup(ServiceType.sslContext, "TLS") is null);
    assert(lookup(ServiceType.messageDigest, "") is null);
}

@("algorithms: provider-qualified lookups and provider names")
unittest
{
    ProviderId provider;
    assert(findProvider("SunJCE", provider) && provider == ProviderId.sunJCE);
    assert(!findProvider("sunjce", provider));
    assert(findProvider("XMLDSig", provider) && providerName(provider) == "XMLDSig");
    assert(lookup(ServiceType.mac, ProviderId.sunJCE, "HmacSHA256") !is null);
    assert(lookup(ServiceType.mac, ProviderId.sun, "HmacSHA256") is null);
    assert(providerVersion(ProviderId.sunEC) == "21");
    assert(providerInfo(ProviderId.sunRsaSign) == "Sun RSA signature provider");
    ServiceType type;
    assert(findService("KeyFactory", type) && type == ServiceType.keyFactory && serviceName(type) == "KeyFactory");
    assert(!findService("keyfactory", type));
}

@("algorithms: Java's English upper-casing of non-ASCII input")
unittest
{
    assert(lookup(ServiceType.signature, "RSAßA-Pß").name == "RSASSA-PSS");
    assert(lookup(ServiceType.messageDigest, "ſha-256").name == "SHA-256");
    assert(lookup(ServiceType.keyGenerator, "HmacſHA256").name == "HmacSHA256");
    assert(equalsUpper("ı", "i"));
    assert(equalsUpper("ﬃ", "ffi"));
    assert(!equalsUpper("é", "E"));
    assert(!equalsUpper("\xC3", "S"));
    assert(!equalsUpper("\xEF\xAC", "S"));
}

@("algorithms: service attributes and aliases")
unittest
{
    auto aes = lookup(ServiceType.cipher, "AES");
    assert(attribute(*aes, "supportedpaddings") == "NOPADDING|PKCS5PADDING");
    assert(attribute(*aes, "SupportedKeyFormats") == "RAW");
    assert(attribute(*aes, "KeySize") is null);
    size_t count;
    foreach (alias_; aliasesOf(*lookup(ServiceType.messageDigest, "SHA-1")))
        count++;
    assert(count == 4);
    foreach (ref entry; allServices())
        assert(lookup(entry.type, entry.provider, entry.name) is &entry);
}
