// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
//
// Writes flint:java-locale's opt-in time-zone name data (source/flint/java/util/internal/locale/data/zonenames.d)
// from the pinned Temurin 21.0.13+9: the zone strings DateFormatSymbols.getZoneStrings() returns (Java's
// TimeZoneNameUtility.getZoneStrings, seven names a row) for the locales whose dates Flint keeps, root and English.
//
// It runs the same probe twice. A runtime without jdk.localedata (--limit-modules java.base) gives what the engine
// answers until an application registers locale data (D-JDK-12): there every locale gets either the English or the
// root table, by its language, which the generator checks for every available locale. The full runtime gives what
// it answers with the complete set or a language partition registered: the locales whose zone strings are exactly
// the English or the root table are listed; every other locale's names are not kept (UnsupportedOperationException).
// The data is CLDR's (Unicode-DFS-2016, Temurin's legal/java.base/cldr.md); this generator is original code.
//
//   javac -d /tmp/gen GenZoneNames.java
//   java -cp /tmp/gen GenZoneNames <framework/java-locale>
// The program starts the java.base run itself (the same java with --limit-modules java.base). Format the written
// module with dfmt afterwards (--config at the repository root).
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.text.DateFormatSymbols;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Locale;
import java.util.Map;
import java.util.TreeSet;

public class GenZoneNames {
    // The key of a locale as the engine builds it from LocaleId: language, script, region and variant.
    static String key(Locale l) {
        return l.getLanguage() + "-" + l.getScript() + "-" + l.getCountry() + "-" + l.getVariant();
    }

    // One line per locale: its key, then the zone strings as escaped rows.
    static String dump(Locale l) {
        StringBuilder out = new StringBuilder(key(l));
        for (String[] row : DateFormatSymbols.getInstance(l).getZoneStrings()) {
            out.append('\t');
            for (int i = 0; i < row.length; i++) {
                if (row[i] == null) {
                    throw new IllegalStateException("null zone name for " + l + " " + row[0]);
                }
                out.append(i == 0 ? "" : "\u0001").append(row[i]);
            }
            if (row.length != 7) {
                throw new IllegalStateException("zone row of " + row.length + " names");
            }
        }
        return out.toString();
    }

    static List<Locale> locales() {
        List<Locale> all = new ArrayList<>(Arrays.asList(Locale.getAvailableLocales()));
        all.add(Locale.ROOT);
        all.add(Locale.forLanguageTag("en-ZZ"));
        all.add(Locale.forLanguageTag("xx"));
        all.add(Locale.forLanguageTag("zz-Latn-ZZ"));
        return all;
    }

    public static void main(String[] args) throws Exception {
        if (args.length == 2 && args[0].equals("--dump")) {
            for (String tag : Files.readAllLines(Path.of(args[1]))) {
                System.out.println(dump(Locale.forLanguageTag(tag)));
            }
            return;
        }
        Path out = Path.of(args[0]).resolve("source/flint/java/util/internal/locale/data/zonenames.d");
        String java = Path.of(System.getProperty("java.home"), "bin", "java").toString();
        Path tags = Files.createTempFile("zonenames", ".txt");
        List<String> tagLines = new ArrayList<>();
        for (Locale l : locales()) {
            tagLines.add(l.toLanguageTag());
        }
        Files.write(tags, tagLines);
        Process base = new ProcessBuilder(java, "--limit-modules", "java.base", "-cp",
            System.getProperty("java.class.path"), "GenZoneNames", "--dump", tags.toString())
            .redirectErrorStream(true).start();
        Map<String, String> baseRows = new LinkedHashMap<>();
        try (BufferedReader in = new BufferedReader(new InputStreamReader(base.getInputStream(), StandardCharsets.UTF_8))) {
            for (String line; (line = in.readLine()) != null;) {
                int tab = line.indexOf('\t');
                baseRows.put(line.substring(0, tab < 0 ? line.length() : tab), tab < 0 ? "" : line.substring(tab + 1));
            }
        }
        if (base.waitFor() != 0) {
            throw new IllegalStateException("java.base run failed");
        }
        Files.delete(tags);
        String english = baseRows.get("en---");
        String root = baseRows.get("---");
        String jre = null;
        // java.base: a locale gets English's table, root's, or (where Java picks the COMPAT adapter) the JRE's.
        TreeSet<String> baseEnglish = new TreeSet<>();
        TreeSet<String> baseJre = new TreeSet<>();
        for (Map.Entry<String, String> e : baseRows.entrySet()) {
            String value = e.getValue();
            if (value.equals(english)) {
                if (!e.getKey().startsWith("en-")) {
                    baseEnglish.add(e.getKey());
                }
            } else if (!value.equals(root)) {
                if (jre == null) {
                    jre = value;
                } else if (!jre.equals(value)) {
                    throw new IllegalStateException("a fourth java.base table for " + e.getKey());
                }
                baseJre.add(e.getKey());
            } else if (e.getKey().startsWith("en-")) {
                throw new IllegalStateException("an English locale with root's names: " + e.getKey());
            }
        }
        TreeSet<String> completeEnglish = new TreeSet<>();
        TreeSet<String> completeRoot = new TreeSet<>();
        TreeSet<String> completeJre = new TreeSet<>();
        for (Locale l : locales()) {
            String rows = dump(l);
            String value = rows.indexOf('\t') < 0 ? "" : rows.substring(rows.indexOf('\t') + 1);
            if (value.equals(english)) {
                completeEnglish.add(key(l));
            } else if (value.equals(root)) {
                completeRoot.add(key(l));
            } else if (value.equals(jre)) {
                completeJre.add(key(l));
            }
        }
        // The string pool: every distinct string of both tables, in first-use order.
        Map<String, Integer> pool = new LinkedHashMap<>();
        List<int[]> englishRows = rows(english, pool);
        List<int[]> rootRows = rows(root, pool);
        List<int[]> jreRows = rows(jre, pool);
        StringBuilder d = new StringBuilder();
        d.append("// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0\n");
        d.append("// Copyright 2026 The Flint authors\n");
        d.append("// Generated by framework/java-locale/tools/GenZoneNames.java from temurin-jdk-21.0.13+9. Do not edit.\n\n");
        d.append("/// Time-zone display names (`DateFormatSymbols.getZoneStrings`, seven names a row) for CLDR root and\n");
        d.append("/// English and the COMPAT adapter, opt-in at composition (`flint.java.locale.timezones`, D-JDK-14).\n");
        d.append("/// CLDR 43 and JRE data (Unicode-DFS-2016, Temurin's legal/java.base/cldr.md).\n");
        d.append("module flint.java.util.internal.locale.data.zonenames;\n\n");
        d.append("import flint.java.util.internal.locale.data.layout : joined;\n\n@safe:\n\n");
        d.append("/// Every distinct name and zone ID, concatenated; name `i` is `text[offsets[i] .. offsets[i + 1]]`.\n");
        d.append("immutable string text = joined(\n        [\n");
        StringBuilder all = new StringBuilder();
        List<Integer> offsets = new ArrayList<>();
        for (String s : pool.keySet()) {
            offsets.add(utf8Length(all.toString()));
            all.append(s);
        }
        offsets.add(utf8Length(all.toString()));
        appendLiteral(d, all.toString());
        d.append("\n]);\n\n/// Where each name starts in `text`, and where the last one ends.\n");
        d.append("immutable uint[").append(offsets.size()).append("] offsets = [\n");
        appendNumbers(d, offsets);
        d.append("];\n\n");
        appendRows(d, "english", "The English table (java.base's `en`), rows of name indexes.", englishRows);
        appendRows(d, "root", "The root table (java.base's CLDR root), rows of name indexes.", rootRows);
        appendRows(d, "jre", "The COMPAT adapter's table (java.base's JRE TimeZoneNames), rows of name indexes.", jreRows);
        appendKeys(d, "baseEnglish", "Without locale data: the locales (language-script-region-variant) besides "
            + "language `en`'s whose\n/// zone strings are the English table.", baseEnglish);
        appendKeys(d, "baseJre", "Without locale data: the locales whose zone strings are the COMPAT table.", baseJre);
        appendKeys(d, "completeEnglish", "With locale data registered: the locales (language-script-region-variant) whose "
            + "zone strings\n/// are the English table.", completeEnglish);
        appendKeys(d, "completeRoot", "With locale data registered: the locales whose zone strings are the root table.",
            completeRoot);
        appendKeys(d, "completeJre", "With locale data registered: the locales whose zone strings are the COMPAT table.",
            completeJre);
        Files.writeString(out, d.toString(), StandardCharsets.UTF_8);
        System.out.println("english rows " + englishRows.size() + ", root rows " + rootRows.size() + ", jre rows "
            + jreRows.size() + ", base English " + baseEnglish + ", base JRE " + baseJre + ", names "
            + pool.size() + ", text bytes " + utf8Length(all.toString()) + ", complete English " + completeEnglish.size()
            + ", complete root " + completeRoot.size() + ", complete JRE " + completeJre);
        System.out.println("deepHashCode nn " + Arrays.deepHashCode(DateFormatSymbols.getInstance(Locale.forLanguageTag("nn")).getZoneStrings()) + " en " + Arrays.deepHashCode(DateFormatSymbols.getInstance(Locale.ENGLISH)
            .getZoneStrings()) + " root " + Arrays.deepHashCode(DateFormatSymbols.getInstance(Locale.ROOT).getZoneStrings())
            + " hashCode en " + DateFormatSymbols.getInstance(Locale.ENGLISH).hashCode() + " root "
            + DateFormatSymbols.getInstance(Locale.ROOT).hashCode());
    }

    static List<int[]> rows(String value, Map<String, Integer> pool) {
        List<int[]> result = new ArrayList<>();
        for (String row : value.split("\t")) {
            String[] names = row.split("\u0001", -1);
            int[] indexes = new int[names.length];
            for (int i = 0; i < names.length; i++) {
                indexes[i] = pool.computeIfAbsent(names[i], k -> pool.size());
            }
            result.add(indexes);
        }
        return result;
    }

    static int utf8Length(String s) {
        return s.getBytes(StandardCharsets.UTF_8).length;
    }

    static void appendLiteral(StringBuilder d, String text) {
        StringBuilder line = new StringBuilder();
        for (int i = 0; i < text.length();) {
            int c = text.codePointAt(i);
            i += Character.charCount(c);
            String piece = c == '"' || c == '\\' ? "\\" + (char) c : c < 0x20 ? String.format("\\x%02X", c)
                : c < 0x7f ? String.valueOf((char) c) : c <= 0xFFFF ? String.format("\\u%04X", c)
                : String.format("\\U%08X", c);
            if (line.length() + piece.length() > 100) {
                d.append("    \"").append(line).append("\",\n");
                line.setLength(0);
            }
            line.append(piece);
        }
        d.append("    \"").append(line).append("\",");
    }

    static void appendNumbers(StringBuilder d, List<Integer> numbers) {
        StringBuilder line = new StringBuilder("   ");
        for (int n : numbers) {
            String item = " " + grouped(n) + ",";
            if (line.length() + item.length() > 116) {
                d.append(line).append('\n');
                line = new StringBuilder("   ");
            }
            line.append(item);
        }
        d.append(line).append('\n');
    }

    // D-Scanner's readable number constants: underscores every three digits from 10,000.
    static String grouped(int n) {
        String digits = Integer.toString(n);
        if (n < 10000) {
            return digits;
        }
        StringBuilder out = new StringBuilder();
        for (int i = 0; i < digits.length(); i++) {
            if (i > 0 && (digits.length() - i) % 3 == 0) {
                out.append('_');
            }
            out.append(digits.charAt(i));
        }
        return out.toString();
    }

    static void appendRows(StringBuilder d, String name, String doc, List<int[]> rows) {
        d.append("/// ").append(doc).append("\n");
        d.append("immutable ushort[7][").append(rows.size()).append("] ").append(name).append(" = [\n");
        for (int[] r : rows) {
            d.append("    [");
            for (int i = 0; i < r.length; i++) {
                d.append(i == 0 ? "" : ", ").append(grouped(r[i]));
            }
            d.append("],\n");
        }
        d.append("];\n\n");
    }

    static void appendKeys(StringBuilder d, String name, String doc, TreeSet<String> keys) {
        d.append("/// ").append(doc).append(" Sorted.\n");
        d.append("immutable string[").append(keys.size()).append("] ").append(name).append(" = [\n");
        StringBuilder line = new StringBuilder("   ");
        for (String k : keys) {
            String item = " \"" + k + "\",";
            if (line.length() + item.length() > 116) {
                d.append(line).append('\n');
                line = new StringBuilder("   ");
            }
            line.append(item);
        }
        d.append(line).append("\n];\n");
    }
}
