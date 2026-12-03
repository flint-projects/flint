// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
//
// Writes the goldens of flint:java-text's locale-sensitive formats from the pinned Temurin 21.0.13+9:
// tests/golden/numberformat.tsv and dateformat.tsv with the full runtime, and tests/golden/base/ with
// --limit-modules java.base (the "base" argument), matching flint:java-locale's two data sets (D-JDK-12).
//
//   javac -d OUT framework/java-text/tools/GenLocaleFormats.java
//   java -cp OUT GenLocaleFormats .                               (full runtime)
//   java --limit-modules java.base -cp OUT GenLocaleFormats . base
//
// The locales are flint:java-locale's corpus (framework/java-locale/tests/golden/corpus.txt) for numbers and the
// rows of its dates goldens (the root and English date locales) for dates. Strings are escaped as that package's
// goldens are: \\, \t, \n, | as \p inside arrays, \N for null.

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.text.DateFormat;
import java.text.NumberFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.TimeZone;

public class GenLocaleFormats {
    static final double[] DOUBLES = {1234567.891, -1234.5, 0.5, 1.0005, -0.0001, 2.5, 3.5, 1e20, 123456789012.3456,
        1.0E-7, Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY, -0.0};
    static final long[] LONGS = {0, -9876543210L, Long.MIN_VALUE, 1234};
    static final double[] INTEGERS = {1234567.891, -1234.5, 2.5, 3.5, -0.0001};
    // 2024-03-05T14:07:09.123Z (a Tuesday afternoon) and 2001-07-04T03:15:06Z (a Wednesday morning).
    static final Date FIRST = new Date(1709647629123L);
    static final Date SECOND = new Date(994216506000L);
    static final int[][] DATE_TIMES = {{0, 0}, {1, 1}, {2, 2}, {3, 3}, {0, 3}, {3, 0}};

    public static void main(String[] args) throws Exception {
        Path root = Path.of(args[0]);
        boolean base = args.length > 1 && args[1].equals("base");
        if (base == ModuleLayer.boot().findModule("jdk.localedata").isPresent())
            throw new IllegalStateException(base ? "run the base set with --limit-modules java.base"
                : "run the full set with jdk.localedata");
        TimeZone.setDefault(TimeZone.getTimeZone("UTC"));
        Path locale = root.resolve("framework/java-locale/tests/golden");
        Path out = root.resolve("framework/java-text/tests/golden" + (base ? "/base" : ""));
        Files.createDirectories(out);
        List<String> corpus = Files.readAllLines(locale.resolve("corpus.txt"));
        write(out.resolve("numberformat.tsv"), numbers(corpus));
        List<String> dateTags = new ArrayList<>();
        for (String line : Files.readAllLines(locale.resolve((base ? "base/" : "") + "dates.tsv")))
            if (!line.startsWith("#"))
                dateTags.add(line.substring(0, line.indexOf('\t')));
        write(out.resolve("dateformat.tsv"), dates(dateTags));
    }

    static String numbers(List<String> corpus) {
        StringBuilder b = new StringBuilder("# tag\tgetInstance format(double) of " + DOUBLES.length
            + " values\tgetInstance format(long) of " + LONGS.length + " values\tgetIntegerInstance format(double) of " + INTEGERS.length + " values\n");
        for (String tag : corpus) {
            Locale l = locale(tag);
            NumberFormat number = NumberFormat.getInstance(l);
            NumberFormat integer = NumberFormat.getIntegerInstance(l);
            String[] doubles = new String[DOUBLES.length];
            String[] longs = new String[LONGS.length];
            String[] integers = new String[INTEGERS.length];
            for (int i = 0; i < DOUBLES.length; i++)
                doubles[i] = number.format(DOUBLES[i]);
            for (int i = 0; i < INTEGERS.length; i++)
                integers[i] = integer.format(INTEGERS[i]);
            for (int i = 0; i < LONGS.length; i++)
                longs[i] = number.format(LONGS[i]);
            // A numbering system outside the BMP: Java writes lone surrogates, which UTF-8 cannot hold.
            if (surrogate(doubles[0]))
                b.append(tag).append("\t\\N\t\\N\t\\N\n");
            else
                b.append(tag).append('\t').append(join(doubles)).append('\t').append(join(longs)).append('\t')
                    .append(join(integers)).append('\n');
        }
        return b.toString();
    }

    static String dates(List<String> tags) {
        StringBuilder b = new StringBuilder("# tag\tdate F L M S\ttime F L M S\tdate-time FF LL MM SS FS SF"
            + " (of 2024-03-05T14:07:09.123Z)\tdate F L M S\ttime F L M S (of 2001-07-04T03:15:06Z)\n");
        for (String tag : tags) {
            Locale l = locale(tag);
            b.append(tag);
            for (Date d : new Date[] {FIRST, SECOND}) {
                String[] date = new String[4];
                String[] time = new String[4];
                for (int s = 0; s < 4; s++) {
                    date[s] = DateFormat.getDateInstance(s, l).format(d);
                    time[s] = DateFormat.getTimeInstance(s, l).format(d);
                }
                b.append('\t').append(join(date)).append('\t').append(join(time));
                if (d == FIRST) {
                    String[] dateTime = new String[DATE_TIMES.length];
                    for (int i = 0; i < DATE_TIMES.length; i++)
                        dateTime[i] = DateFormat.getDateTimeInstance(DATE_TIMES[i][0], DATE_TIMES[i][1], l).format(d);
                    b.append('\t').append(join(dateTime));
                }
            }
            b.append('\n');
        }
        return b.toString();
    }

    static boolean surrogate(String s) {
        for (char c : s.toCharArray())
            if (Character.isSurrogate(c))
                return true;
        return false;
    }

    static Locale locale(String tag) {
        if (tag.startsWith("@")) {
            String[] parts = (tag.substring(1) + "_ _ ").split("_", -1);
            return Locale.of(parts[0], parts[1].trim(), parts[2].trim());
        }
        return tag.isEmpty() ? Locale.ROOT : Locale.forLanguageTag(tag);
    }

    static String esc(String s) {
        if (s == null)
            return "\\N";
        return s.replace("\\", "\\\\").replace("\t", "\\t").replace("\n", "\\n");
    }

    static String join(String[] items) {
        StringBuilder b = new StringBuilder();
        for (int i = 0; i < items.length; i++) {
            if (i > 0)
                b.append('|');
            b.append(esc(items[i]).replace("|", "\\p"));
        }
        return b.toString();
    }

    static void write(Path path, String text) throws Exception {
        Files.writeString(path, text, StandardCharsets.UTF_8);
    }
}
