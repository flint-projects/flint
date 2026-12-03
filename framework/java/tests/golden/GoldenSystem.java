// Writes the golden file that framework/java/tests/system_test.d compares: System.arraycopy over int, char, byte,
// long, boolean and Object arrays (overlap, every bounds failure in HotSpot's order) and System.getProperty for the
// platform properties Flint answers. Each line is `step<TAB>result`, the result being the value or `!`, the
// exception's simple class name, `: ` and its message; a newline prints as `\n`.
//   javac GoldenSystem.java && java GoldenSystem system.tsv
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

public class GoldenSystem {
    interface Step { Object run() throws Exception; }

    static final List<String> lines = new ArrayList<>();

    static void row(String step, Step f) {
        String out;
        try { out = String.valueOf(f.run()); }
        catch (Exception e) { out = "!" + e.getClass().getSimpleName() + ": " + e.getMessage(); }
        lines.add(step + "\t" + out.replace("\n", "\\n"));
    }

    public static void main(String[] a) throws Exception {
        row("int copy", () -> { int[] s = {1, 2, 3, 4, 5}, d = new int[5]; System.arraycopy(s, 1, d, 2, 3); return Arrays.toString(d); });
        row("int overlap right", () -> { int[] s = {1, 2, 3, 4, 5}; System.arraycopy(s, 0, s, 1, 4); return Arrays.toString(s); });
        row("int overlap left", () -> { int[] s = {1, 2, 3, 4, 5}; System.arraycopy(s, 1, s, 0, 4); return Arrays.toString(s); });
        row("int zero length at end", () -> { int[] s = {1, 2, 3}; System.arraycopy(s, 3, s, 3, 0); return Arrays.toString(s); });
        row("int source index", () -> { System.arraycopy(new int[3], -1, new int[3], 0, 1); return "ok"; });
        row("int destination index", () -> { System.arraycopy(new int[3], 0, new int[4], -2, 1); return "ok"; });
        row("int negative length", () -> { System.arraycopy(new int[3], 0, new int[3], 0, -1); return "ok"; });
        row("int all negative", () -> { System.arraycopy(new int[3], -1, new int[3], -1, -1); return "ok"; });
        row("int last source", () -> { System.arraycopy(new int[3], 2, new int[9], 0, 2); return "ok"; });
        row("int last destination", () -> { System.arraycopy(new int[9], 0, new int[3], 2, 2); return "ok"; });
        row("int both past", () -> { System.arraycopy(new int[3], 2, new int[3], 2, 5); return "ok"; });
        row("int huge", () -> { System.arraycopy(new int[3], Integer.MAX_VALUE, new int[3], 0, Integer.MAX_VALUE); return "ok"; });
        row("char copy", () -> { char[] s = "hello".toCharArray(), d = new char[5]; System.arraycopy(s, 0, d, 0, 5); return new String(d); });
        row("char last", () -> { System.arraycopy(new char[2], 0, new char[4], 3, 2); return "ok"; });
        row("byte last", () -> { System.arraycopy(new byte[2], 1, new byte[4], 0, 2); return "ok"; });
        row("long dest", () -> { System.arraycopy(new long[2], 0, new long[1], -1, 1); return "ok"; });
        row("boolean source", () -> { System.arraycopy(new boolean[2], -3, new boolean[1], 0, 1); return "ok"; });
        row("short last", () -> { System.arraycopy(new short[5], 0, new short[1], 0, 2); return "ok"; });
        row("double copy", () -> { double[] s = {1.5, 2.5}, d = new double[3]; System.arraycopy(s, 0, d, 1, 2); return Arrays.toString(d); });
        row("float source", () -> { System.arraycopy(new float[2], 5, new float[9], 0, 0); return "ok"; });
        row("object copy", () -> { String[] s = {"a", "b", "c"}, d = new String[3]; System.arraycopy(s, 0, d, 0, 3); return Arrays.toString(d); });
        row("object last", () -> { System.arraycopy(new Object[1], 0, new Object[3], 2, 2); return "ok"; });
        row("object source", () -> { System.arraycopy(new Object[1], -1, new Object[3], 0, 0); return "ok"; });

        for (String key : new String[] {"line.separator", "file.separator", "path.separator", "os.name", "os.arch",
                "java.io.tmpdir", "file.encoding", "java.specification.version", "flint.no.such.property"})
            row("getProperty " + key, () -> System.getProperty(key));
        row("getProperty default", () -> System.getProperty("flint.no.such.property", "fallback"));
        row("getProperty default present", () -> System.getProperty("file.separator", "fallback"));
        row("getProperty empty", () -> System.getProperty(""));
        row("getProperty empty default", () -> System.getProperty("", "x"));

        Files.write(Path.of(a[0]), lines, StandardCharsets.UTF_8);
    }
}
