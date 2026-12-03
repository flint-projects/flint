// Writes the golden file that framework/java/tests/process_test.d compares: ProcessBuilder's redirects, checks and
// start failures, and Process's streams, exit values, waits and destroy, with POSIX tools (echo, sh, cat, sleep, pwd).
// Each line is `step<TAB>result`, the result being the value or `!`, the exception's simple class name, `: ` and its
// message.
// The scratch directory's path reads <dir>.
//   javac GoldenProcess.java && java GoldenProcess process.tsv <scratch dir>
import java.io.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.TimeUnit;

public class GoldenProcess {
    interface Step { Object run() throws Exception; }

    static final List<String> lines = new ArrayList<>();
    static String scratch = "\u0000";

    static void row(String step, Step f) {
        String out;
        try { out = String.valueOf(f.run()); }
        catch (Exception e) { out = "!" + e.getClass().getSimpleName() + ": " + e.getMessage(); }
        lines.add(step + "\t" + out.replace(scratch, "<dir>"));
    }

    static String all(InputStream in) throws IOException {
        return new String(in.readAllBytes(), StandardCharsets.UTF_8).replace("\n", "\\n");
    }

    public static void main(String[] a) throws Exception {
        String dir = a[1];
        scratch = dir;
        File in = new File(dir, "in.txt");
        Files.writeString(in.toPath(), "from file\n");
        File out = new File(dir, "out.txt");
        File missing = new File(dir, "missing/x.txt");

        // Redirect values
        row("PIPE", () -> ProcessBuilder.Redirect.PIPE + " " + ProcessBuilder.Redirect.PIPE.type() + " " + ProcessBuilder.Redirect.PIPE.file());
        row("INHERIT", () -> ProcessBuilder.Redirect.INHERIT + " " + ProcessBuilder.Redirect.INHERIT.type() + " " + ProcessBuilder.Redirect.INHERIT.file());
        row("DISCARD", () -> ProcessBuilder.Redirect.DISCARD + " " + ProcessBuilder.Redirect.DISCARD.type() + " " + ProcessBuilder.Redirect.DISCARD.file());
        row("from", () -> ProcessBuilder.Redirect.from(new File("/a/b")) + " " + ProcessBuilder.Redirect.from(new File("/a/b")).type());
        row("to", () -> ProcessBuilder.Redirect.to(new File("/a/b")) + " " + ProcessBuilder.Redirect.to(new File("/a/b")).type());
        row("appendTo", () -> ProcessBuilder.Redirect.appendTo(new File("/a/b")) + " " + ProcessBuilder.Redirect.appendTo(new File("/a/b")).file());
        row("from null", () -> ProcessBuilder.Redirect.from(null));
        row("equals to", () -> ProcessBuilder.Redirect.to(new File("/a")).equals(ProcessBuilder.Redirect.to(new File("/a"))));
        row("equals to/append", () -> ProcessBuilder.Redirect.to(new File("/a")).equals(ProcessBuilder.Redirect.appendTo(new File("/a"))));
        row("equals PIPE", () -> ProcessBuilder.Redirect.PIPE.equals(ProcessBuilder.Redirect.PIPE));
        row("equals DISCARD/to null", () -> ProcessBuilder.Redirect.DISCARD.equals(ProcessBuilder.Redirect.to(new File("/dev/null"))));

        // Builder state
        ProcessBuilder pb = new ProcessBuilder("echo", "a");
        row("command", () -> pb.command());
        row("directory", () -> pb.directory());
        row("redirects", () -> pb.redirectInput() + " " + pb.redirectOutput() + " " + pb.redirectError());
        row("redirectErrorStream", () -> pb.redirectErrorStream());
        row("redirectInput to", () -> pb.redirectInput(ProcessBuilder.Redirect.to(out)));
        row("redirectInput append", () -> pb.redirectInput(ProcessBuilder.Redirect.appendTo(out)));
        row("redirectInput DISCARD", () -> pb.redirectInput(ProcessBuilder.Redirect.DISCARD));
        row("redirectOutput from", () -> pb.redirectOutput(ProcessBuilder.Redirect.from(in)));
        row("redirectError from", () -> pb.redirectError(ProcessBuilder.Redirect.from(in)));
        row("inheritIO", () -> { pb.inheritIO(); return pb.redirectInput() + " " + pb.redirectOutput() + " " + pb.redirectError(); });
        row("command list", () -> new ProcessBuilder(new ArrayList<>(List.of("x", "y"))).command());
        row("command(String...)", () -> new ProcessBuilder().command("p", "q").command());
        row("command null list", () -> new ProcessBuilder((List<String>) null));

        // start failures
        row("start empty", () -> new ProcessBuilder().start());
        row("start missing", () -> new ProcessBuilder("/nonexistent/flint-no-such-program").start());
        row("start missing dir", () -> new ProcessBuilder("true").directory(new File("/nonexistent/flint-dir")).start());
        row("start NUL", () -> new ProcessBuilder("tr\0ue").start());
        row("start missing input", () -> new ProcessBuilder("cat").redirectInput(missing).start());
        row("start missing output", () -> new ProcessBuilder("echo").redirectOutput(missing).start());

        // Running processes
        row("echo", () -> { Process p = new ProcessBuilder("echo", "hello", "world").start(); String s = all(p.getInputStream()); return s + " " + p.waitFor() + " " + p.exitValue() + " " + p.isAlive(); });
        row("exit 3", () -> new ProcessBuilder("sh", "-c", "exit 3").start().waitFor());
        row("stderr", () -> { Process p = new ProcessBuilder("sh", "-c", "echo out; echo err 1>&2").start(); return all(p.getInputStream()) + "|" + all(p.getErrorStream()) + "|" + p.waitFor(); });
        row("merged", () -> { Process p = new ProcessBuilder("sh", "-c", "echo out; echo err 1>&2").redirectErrorStream(true).start(); return all(p.getInputStream()) + "|" + all(p.getErrorStream()) + "|" + p.waitFor(); });
        row("stdin", () -> { Process p = new ProcessBuilder("cat").start(); OutputStream o = p.getOutputStream(); o.write("piped\n".getBytes()); o.close(); return all(p.getInputStream()) + " " + p.waitFor(); });
        row("file in, file out", () -> { Process p = new ProcessBuilder("cat").redirectInput(in).redirectOutput(out).start(); int c = p.waitFor(); return c + " " + Files.readString(out.toPath()).replace("\n", "\\n") + " " + p.getInputStream().read() + " " + p.getInputStream().available(); });
        row("append", () -> { int c = new ProcessBuilder("echo", "more").redirectOutput(ProcessBuilder.Redirect.appendTo(out)).start().waitFor(); return c + " " + Files.readString(out.toPath()).replace("\n", "\\n"); });
        row("discard", () -> { Process p = new ProcessBuilder("echo", "gone").redirectOutput(ProcessBuilder.Redirect.DISCARD).start(); return p.waitFor() + " " + p.getInputStream().read(); });
        row("null output stream", () -> { Process p = new ProcessBuilder("true").redirectInput(in).start(); p.waitFor(); p.getOutputStream().write(1); return "wrote"; });
        row("directory", () -> { Process p = new ProcessBuilder("pwd").directory(new File("/")).start(); return all(p.getInputStream()) + " " + p.waitFor(); });
        row("environment", () -> { ProcessBuilder b = new ProcessBuilder("/bin/sh", "-c", "echo \"$FLINT_A:$FLINT_B\""); b.environment().put("FLINT_A", "x"); b.environment().remove("FLINT_B"); Process p = b.start(); return all(p.getInputStream()) + " " + p.waitFor(); });
        row("environment cleared", () -> { ProcessBuilder b = new ProcessBuilder("/bin/sh", "-c", "echo \"[$HOME]\""); b.environment().clear(); Process p = b.start(); return all(p.getInputStream()) + " " + p.waitFor(); });
        row("exitValue running", () -> { Process p = new ProcessBuilder("sleep", "5").start(); try { return p.exitValue(); } finally { p.destroyForcibly().waitFor(); } });
        row("timed wait", () -> { Process p = new ProcessBuilder("sleep", "5").start(); boolean b = p.waitFor(20, TimeUnit.MILLISECONDS); p.destroy(); return b + " " + p.waitFor() + " " + p.isAlive(); });
        row("destroyForcibly", () -> { Process p = new ProcessBuilder("sleep", "5").start(); return (p.destroyForcibly() == p) + " " + p.waitFor(); });
        row("timed wait done", () -> { Process p = new ProcessBuilder("true").start(); p.waitFor(); return p.waitFor(0, TimeUnit.SECONDS) + " " + p.waitFor(-1, TimeUnit.SECONDS); });
        row("supportsNormalTermination", () -> new ProcessBuilder("true").start().supportsNormalTermination());
        row("pid", () -> new ProcessBuilder("true").start().pid() > 0);
        row("toString", () -> { Process p = new ProcessBuilder("sh", "-c", "exit 7").start(); p.waitFor(); return p.toString().replaceAll("pid=[0-9]+", "pid=N"); });
        row("toString running", () -> { Process p = new ProcessBuilder("sleep", "5").start(); String s = p.toString().replaceAll("pid=[0-9]+", "pid=N"); p.destroyForcibly().waitFor(); return s; });
        row("stream after destroy", () -> { Process p = new ProcessBuilder("sleep", "5").start(); p.destroy(); p.waitFor(); return p.getInputStream().read(); });

        Files.write(Path.of(a[0]), lines, StandardCharsets.UTF_8);
    }
}
