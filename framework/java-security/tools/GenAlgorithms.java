// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
//
// Writes framework/java-security/source/flint/java/security/internal/algorithmdata.d: the build-time algorithm table
// behind every JCA getInstance in flint:java-security, flint:java-crypto and flint:java-net-ssl (AGENTS.md: no
// runtime ServiceLoader, no class-name construction).
//
// The names, aliases, attributes and provider order come from the pinned Temurin's providers, so a lookup accepts
// exactly what Temurin's GetInstance accepts and reports the same provider. Only the services the pinned OpenSSL
// (TLS-only build, ADR-031) implements are written: BACKED below maps each one to its engine kind and the OpenSSL
// name it uses. Every other name is absent, and getInstance throws NoSuchAlgorithmException with Java's message.
// Default key sizes are measured on Temurin, so a default-initialized generator matches the JDK.
//
//   java framework/java-security/tools/GenAlgorithms.java framework/java-security/source/flint/java/security/internal/algorithmdata.d
//
// Run it with the pinned Temurin (~/.flint/cache/api/temurin-jdk-21.0.13+9/bin/java), then format the output with
// dfmt (the repository's .editorconfig). The table is pure data in .rodata: no module constructor builds it.
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyPair;
import java.security.KeyPairGenerator;
import java.security.Provider;
import java.security.Security;
import java.security.interfaces.ECKey;
import java.security.interfaces.RSAKey;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;
import java.util.TreeMap;
import java.util.TreeSet;
import javax.crypto.KeyGenerator;

public class GenAlgorithms {
    // Temurin's installed providers, in its preference order: a named-provider lookup tells an unknown provider
    // (NoSuchProviderException) from a known one without the service (NoSuchAlgorithmException).
    static final String[] PROVIDERS = {"SUN", "SunRsaSign", "SunEC", "SunJSSE", "SunJCE", "SunJGSS", "SunSASL",
        "XMLDSig", "SunPCSC", "JdkLDAP", "JdkSASL", "SunPKCS11"};
    static final String[] PROVIDER_IDS = {"sun", "sunRsaSign", "sunEC", "sunJSSE", "sunJCE", "sunJGSS", "sunSASL",
        "xmlDSig", "sunPCSC", "jdkLDAP", "jdkSASL", "sunPKCS11"};

    // The JCA engine classes, in the D enum's order.
    static final String[] SERVICES = {"AlgorithmParameterGenerator", "AlgorithmParameters", "CertPathBuilder",
        "CertPathValidator", "CertStore", "CertificateFactory", "Cipher", "KeyAgreement", "KeyFactory",
        "KeyGenerator", "KeyManagerFactory", "KeyPairGenerator", "KeyStore", "Mac", "MessageDigest",
        "SSLContext", "SecretKeyFactory", "SecureRandom", "Signature", "TrustManagerFactory"};

    // The engine kinds, in the D enum's order.
    static final String[] KINDS = {"digest", "random", "hmac", "secretKey", "pbkdf2", "aes", "aesGcm", "chacha20",
        "chacha20Poly1305", "rsaCipher", "rsa", "rsaPss", "ec", "edDsa", "xdh", "rsaSignature", "rsaPssSignature",
        "ecdsa", "ecdsaP1363", "edDsaSignature", "ecdh", "xdhAgreement", "ivParameters", "gcmParameters",
        "chacha20Poly1305Parameters"};

    // OpenSSL's digest names for the Java digest names Flint backs.
    static final Map<String, String> DIGESTS = new LinkedHashMap<>();
    static {
        DIGESTS.put("MD5", "MD5");
        DIGESTS.put("SHA-1", "SHA1");
        DIGESTS.put("SHA-224", "SHA2-224");
        DIGESTS.put("SHA-256", "SHA2-256");
        DIGESTS.put("SHA-384", "SHA2-384");
        DIGESTS.put("SHA-512", "SHA2-512");
        DIGESTS.put("SHA-512/224", "SHA2-512/224");
        DIGESTS.put("SHA-512/256", "SHA2-512/256");
        DIGESTS.put("SHA3-224", "SHA3-224");
        DIGESTS.put("SHA3-256", "SHA3-256");
        DIGESTS.put("SHA3-384", "SHA3-384");
        DIGESTS.put("SHA3-512", "SHA3-512");
    }

    // "Type.Algorithm" -> {kind, OpenSSL name}: the services the pinned OpenSSL implements. Left out on purpose:
    // everything ADR-031's build removes (DES, DESede, RC2, RC4, Blowfish, DSA, MD2), the password-based ciphers and
    // MACs (PBEWith*, HmacPBE*), SHAKE as a fixed-length MessageDigest, AES key wrap, ML-DSA, ML-KEM, HSS/LMS,
    // DiffieHellman, and the services that need a Flint engine beyond OpenSSL calls (KeyStore, CertificateFactory,
    // CertPath*, CertStore, the JSSE factories and SSLContext).
    static final Map<String, String[]> BACKED = new LinkedHashMap<>();
    static void backed(String service, String algorithm, String kind, String nativeName) {
        if (!List.of(KINDS).contains(kind)) {
            throw new IllegalStateException(kind);
        }
        BACKED.put(service + "." + algorithm, new String[] {kind, nativeName});
    }
    static {
        for (Map.Entry<String, String> d : DIGESTS.entrySet()) {
            String java = d.getKey();
            String bare = java.replace("-", "");                    // SHA-256 -> SHA256, SHA3-256 -> SHA3256
            String hmacName = java.startsWith("SHA3") ? java : bare; // HmacSHA3-256, HmacSHA256, HmacSHA512/224
            backed("MessageDigest", java, "digest", d.getValue());
            backed("Mac", "Hmac" + hmacName, "hmac", d.getValue());
            backed("KeyGenerator", "Hmac" + hmacName, "secretKey", d.getValue());
            if (!java.equals("MD5") && !java.startsWith("SHA3")) {
                backed("SecretKeyFactory", "PBKDF2WithHmac" + hmacName, "pbkdf2", d.getValue());
            }
            String signatureDigest = java.startsWith("SHA3") ? java : bare;
            if (!java.equals("SHA-512/224") && !java.equals("SHA-512/256") && !java.equals("MD5")) {
                backed("Signature", signatureDigest + "withECDSA", "ecdsa", d.getValue());
                backed("Signature", signatureDigest + "withECDSAinP1363Format", "ecdsaP1363", d.getValue());
            }
            backed("Signature", signatureDigest + "withRSA", "rsaSignature", d.getValue());
        }
        for (String name : new String[] {"DRBG", "NativePRNG", "NativePRNGBlocking", "NativePRNGNonBlocking"}) {
            backed("SecureRandom", name, "random", "");
        }
        backed("Signature", "NONEwithRSA", "rsaSignature", "");
        backed("Signature", "NONEwithECDSA", "ecdsa", "");
        backed("Signature", "NONEwithECDSAinP1363Format", "ecdsaP1363", "");
        backed("Signature", "RSASSA-PSS", "rsaPssSignature", "");
        backed("Signature", "EdDSA", "edDsaSignature", "");
        backed("Signature", "Ed25519", "edDsaSignature", "ED25519");
        backed("Signature", "Ed448", "edDsaSignature", "ED448");
        for (String service : new String[] {"KeyPairGenerator", "KeyFactory"}) {
            backed(service, "RSA", "rsa", "RSA");
            backed(service, "RSASSA-PSS", "rsaPss", "RSA-PSS");
            backed(service, "EC", "ec", "EC");
            backed(service, "EdDSA", "edDsa", "");
            backed(service, "Ed25519", "edDsa", "ED25519");
            backed(service, "Ed448", "edDsa", "ED448");
            backed(service, "XDH", "xdh", "");
            backed(service, "X25519", "xdh", "X25519");
            backed(service, "X448", "xdh", "X448");
        }
        backed("KeyAgreement", "ECDH", "ecdh", "EC");
        backed("KeyAgreement", "XDH", "xdhAgreement", "");
        backed("KeyAgreement", "X25519", "xdhAgreement", "X25519");
        backed("KeyAgreement", "X448", "xdhAgreement", "X448");
        backed("KeyGenerator", "AES", "secretKey", "AES");
        backed("KeyGenerator", "ChaCha20", "secretKey", "ChaCha20");
        backed("Cipher", "AES", "aes", "");
        backed("Cipher", "AES/GCM/NoPadding", "aesGcm", "");
        for (String size : new String[] {"128", "192", "256"}) {
            for (String mode : new String[] {"ECB", "CBC", "CFB", "OFB"}) {
                backed("Cipher", "AES_" + size + "/" + mode + "/NoPadding", "aes", size);
            }
            backed("Cipher", "AES_" + size + "/GCM/NoPadding", "aesGcm", size);
        }
        backed("Cipher", "ChaCha20", "chacha20", "");
        backed("Cipher", "ChaCha20-Poly1305", "chacha20Poly1305", "");
        backed("Cipher", "RSA", "rsaCipher", "");
        // SunJCE's parameters of the ciphers above; flint:java-crypto implements them (OAEP's are not backed yet).
        backed("AlgorithmParameters", "AES", "ivParameters", "");
        backed("AlgorithmParameters", "GCM", "gcmParameters", "");
        backed("AlgorithmParameters", "ChaCha20-Poly1305", "chacha20Poly1305Parameters", "");
    }

    // Attribute values Flint's backing narrows: the modes and paddings OpenSSL implements for AES and RSA.
    static final Map<String, String> NARROWED = Map.of(
        "Cipher.AES SupportedModes", "ECB|CBC|CTR|CFB|OFB|CFB8|CFB128|OFB128",
        "Cipher.AES SupportedPaddings", "NOPADDING|PKCS5PADDING",
        "Cipher.RSA SupportedPaddings", "NOPADDING|PKCS1PADDING|OAEPPADDING|OAEPWITHSHA1ANDMGF1PADDING"
            + "|OAEPWITHSHA-1ANDMGF1PADDING|OAEPWITHSHA-224ANDMGF1PADDING|OAEPWITHSHA-256ANDMGF1PADDING"
            + "|OAEPWITHSHA-384ANDMGF1PADDING|OAEPWITHSHA-512ANDMGF1PADDING|OAEPWITHSHA-512/224ANDMGF1PADDING"
            + "|OAEPWITHSHA-512/256ANDMGF1PADDING");

    record Row(int service, int provider, String kind, int keySize, String name, String aliases, String nativeName,
            String attributes) {}

    // The D enum member of a JCA type name: MessageDigest -> messageDigest, SSLContext -> sslContext.
    static String member(String service) {
        return service.equals("SSLContext") ? "sslContext"
            : Character.toLowerCase(service.charAt(0)) + service.substring(1);
    }

    public static void main(String[] args) throws Exception {
        Provider[] installed = Security.getProviders();
        if (installed.length != PROVIDERS.length) {
            throw new IllegalStateException("Temurin's provider list changed");
        }
        for (int p = 0; p < PROVIDERS.length; p++) {
            if (!installed[p].getName().equals(PROVIDERS[p])) {
                throw new IllegalStateException("Temurin's provider list changed at " + p);
            }
        }
        List<Row> rows = new ArrayList<>();
        TreeSet<String> missing = new TreeSet<>(BACKED.keySet());
        for (int p = 0; p < PROVIDERS.length; p++) {
            Provider provider = Security.getProvider(PROVIDERS[p]);
            for (Provider.Service s : provider.getServices()) {
                String key = s.getType() + "." + s.getAlgorithm();
                String[] backing = BACKED.get(key);
                if (backing == null) {
                    continue;
                }
                missing.remove(key);
                int service = List.of(SERVICES).indexOf(s.getType());
                TreeSet<String> aliases = new TreeSet<>();
                TreeMap<String, String> attributes = new TreeMap<>();
                String aliasPrefix = "Alg.Alias." + s.getType() + ".";
                for (Object k : provider.keySet()) {
                    String ks = k.toString();
                    if (ks.startsWith(aliasPrefix) && provider.getProperty(ks).equals(s.getAlgorithm())) {
                        aliases.add(ks.substring(aliasPrefix.length()));
                    }
                    if (ks.startsWith(key + " ")) {
                        String narrowed = NARROWED.get(ks);
                        attributes.put(ks.substring(key.length() + 1), narrowed != null ? narrowed
                                : provider.getProperty(ks));
                    }
                }
                StringBuilder attributeText = new StringBuilder();
                for (Map.Entry<String, String> a : attributes.entrySet()) {
                    attributeText.append(attributeText.length() == 0 ? "" : "\n").append(a.getKey()).append('=')
                        .append(a.getValue());
                }
                rows.add(new Row(service, p, backing[0], defaultKeySize(s.getType(), s.getAlgorithm()),
                    s.getAlgorithm(), String.join(",", aliases), backing[1], attributeText.toString()));
            }
        }
        if (!missing.isEmpty()) {
            throw new IllegalStateException("Temurin has no service for " + missing);
        }
        rows.sort((a, b) -> a.service != b.service ? Integer.compare(a.service, b.service)
            : a.provider != b.provider ? Integer.compare(a.provider, b.provider) : a.name.compareTo(b.name));
        Files.writeString(Path.of(args[0]), render(rows), StandardCharsets.UTF_8);
    }

    // The key size a default-initialized generator produces on Temurin, in bits (0 when the service has none).
    static int defaultKeySize(String service, String algorithm) throws Exception {
        if (service.equals("KeyGenerator")) {
            return KeyGenerator.getInstance(algorithm).generateKey().getEncoded().length * 8;
        }
        if (service.equals("KeyPairGenerator") && (algorithm.equals("RSA") || algorithm.equals("RSASSA-PSS"))) {
            KeyPair pair = KeyPairGenerator.getInstance(algorithm).generateKeyPair();
            return ((RSAKey) pair.getPublic()).getModulus().bitLength();
        }
        if (service.equals("KeyPairGenerator") && algorithm.equals("EC")) {
            KeyPair pair = KeyPairGenerator.getInstance(algorithm).generateKeyPair();
            return ((ECKey) pair.getPublic()).getParams().getCurve().getField().getFieldSize();
        }
        return 0;
    }

    static String literal(String s) {
        StringBuilder out = new StringBuilder("\"");
        for (char c : s.toCharArray()) {
            if (c == '\n') {
                out.append("\\n");
            } else if (c == '"' || c == '\\') {
                out.append('\\').append(c);
            } else if (c < 0x20 || c > 0x7e) {
                throw new IllegalStateException("non-ASCII table text: " + s);
            } else {
                out.append(c);
            }
        }
        out.append('"');
        // Long values become "..." ~ "..." pieces on their own lines, so the table stays within 120 columns.
        String text = out.toString();
        StringBuilder wrapped = new StringBuilder();
        while (text.length() > 92) {
            int cut = 90;
            while (text.charAt(cut - 1) == '\\') {
                cut--;
            }
            wrapped.append(text, 0, cut).append("\" ~\n            \"");
            text = text.substring(cut);
        }
        return wrapped.append(text).toString();
    }

    static String render(List<Row> rows) {
        StringBuilder out = new StringBuilder();
        out.append("// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0\n");
        out.append("// Copyright 2026 The Flint authors\n");
        out.append("// Generated by framework/java-security/tools/GenAlgorithms.java from temurin-jdk-21.0.13+9. "
            + "Do not edit.\n\n");
        out.append("/// The build-time JCA algorithm table: Temurin's standard names, aliases and attributes of the "
            + "services the\n/// pinned OpenSSL implements, sorted by service, provider preference and name.\n");
        out.append("module flint.java.security.internal.algorithmdata;\n\n@safe:\n\n");
        out.append("/// The JCA engine classes (`Provider.Service.getType()`).\nenum ServiceType : ubyte\n{\n");
        for (String s : SERVICES) {
            out.append("    ").append(member(s)).append(",\n");
        }
        out.append("}\n\n/// The JCA type names of `ServiceType`, by ordinal.\n");
        out.append("immutable string[ServiceType.max + 1] serviceTypeNames = [\n");
        for (String s : SERVICES) {
            out.append("    ").append(literal(s)).append(",\n");
        }
        out.append("];\n\n/// Temurin's installed providers, in preference order.\nenum ProviderId : ubyte\n{\n");
        for (String p : PROVIDER_IDS) {
            out.append("    ").append(p).append(",\n");
        }
        out.append("}\n\n/// Each provider's name, version string and info, by ordinal.\n");
        out.append("immutable string[3][ProviderId.max + 1] providerFacts = [\n");
        for (String name : PROVIDERS) {
            Provider p = Security.getProvider(name);
            out.append("    [").append(literal(p.getName())).append(", ").append(literal(p.getVersionStr()))
                .append(", ").append(literal(p.getInfo())).append("],\n");
        }
        out.append("];\n\n/// How the engine implements a service over OpenSSL.\nenum Kind : ubyte\n{\n");
        for (String k : KINDS) {
            out.append("    ").append(k).append(",\n");
        }
        out.append("}\n\n/// One service of the table.\nstruct Algorithm\n{\n");
        out.append("    ServiceType type; /// The engine class.\n");
        out.append("    ProviderId provider; /// The provider Temurin reports.\n");
        out.append("    Kind kind; /// The engine implementation.\n");
        out.append("    ushort defaultKeySize; /// Temurin's default key size in bits, or 0.\n");
        out.append("    string name; /// The standard name.\n");
        out.append("    string aliases; /// Comma-separated aliases, OIDs included.\n");
        out.append("    string nativeName; /// The OpenSSL algorithm the kind uses, or empty.\n");
        out.append("    string attributes; /// Newline-separated `name=value` attributes.\n");
        out.append("}\n\n/// The services, sorted by `ServiceType`, then provider preference, then name.\n");
        // The rows are laid out here, one field per line where they are long: dfmt would join split literals.
        out.append("// dfmt off\nimmutable Algorithm[] algorithms = [\n");
        int[] starts = new int[SERVICES.length + 1];
        int index = 0;
        for (int s = 0; s <= SERVICES.length; s++) {
            while (index < rows.size() && rows.get(index).service < s) {
                index++;
            }
            starts[s] = index;
        }
        for (Row r : rows) {
            String service = SERVICES[r.service];
            out.append("    Algorithm(ServiceType.").append(member(service)).append(", ProviderId.")
                .append(PROVIDER_IDS[r.provider]).append(", Kind.").append(r.kind).append(", ").append(r.keySize)
                .append(",\n        ").append(literal(r.name)).append(",\n        ").append(literal(r.aliases))
                .append(",\n        ").append(literal(r.nativeName)).append(",\n        ").append(literal(r.attributes))
                .append("),\n");
        }
        out.append("];\n// dfmt on\n\n/// `algorithms[serviceStart[t] .. serviceStart[t + 1]]` are the services of type `t`.\n");
        out.append("immutable ushort[ServiceType.max + 2] serviceStart = [");
        for (int s = 0; s < starts.length; s++) {
            out.append(s == 0 ? "" : ", ").append(starts[s]);
        }
        out.append("];\n");
        return out.toString();
    }
}
