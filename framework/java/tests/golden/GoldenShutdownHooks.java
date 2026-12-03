// Writes the golden file that framework/java/tests/runtime_hooks_test.d compares: Runtime.addShutdownHook and
// removeShutdownHook's checks, Thread's daemon flag and Cleaner's argument checks. Each line is `step<TAB>result`,
// the result being the value or `!`, the exception's simple class name, `: ` and its message.
//   javac GoldenShutdownHooks.java && java GoldenShutdownHooks runtime_hooks.tsv
import java.lang.ref.Cleaner;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;

public class GoldenShutdownHooks {
    interface Step { Object run() throws Exception; }

    static final List<String> lines = new ArrayList<>();

    static void row(String step, Step f) {
        String out;
        try { out = String.valueOf(f.run()); }
        catch (Exception e) { out = "!" + e.getClass().getSimpleName() + ": " + e.getMessage(); }
        lines.add(step + "\t" + out);
    }

    public static void main(String[] a) throws Exception {
        Runtime rt = Runtime.getRuntime();
        Thread hook = new Thread(() -> {});
        Thread other = new Thread(() -> {});
        row("add null", () -> { rt.addShutdownHook(null); return "ok"; });
        row("remove null", () -> rt.removeShutdownHook(null));
        row("remove unregistered", () -> rt.removeShutdownHook(hook));
        row("add", () -> { rt.addShutdownHook(hook); return "ok"; });
        row("add again", () -> { rt.addShutdownHook(hook); return "ok"; });
        row("add other", () -> { rt.addShutdownHook(other); return "ok"; });
        row("remove", () -> rt.removeShutdownHook(hook));
        row("remove again", () -> rt.removeShutdownHook(hook));
        row("add after remove", () -> { rt.addShutdownHook(hook); return "ok"; });
        row("remove after re-add", () -> rt.removeShutdownHook(hook));
        row("remove other", () -> rt.removeShutdownHook(other));
        Object gate = new Object();
        Thread running = new Thread(() -> { synchronized (gate) { try { gate.wait(); } catch (InterruptedException e) { } } });
        running.start();
        row("add running", () -> { rt.addShutdownHook(running); return "ok"; });
        synchronized (gate) { gate.notifyAll(); }
        running.join();
        row("add terminated", () -> { rt.addShutdownHook(running); return "ok"; });
        row("remove terminated", () -> rt.removeShutdownHook(running));
        row("add current", () -> { rt.addShutdownHook(Thread.currentThread()); return "ok"; });

        row("main isDaemon", () -> Thread.currentThread().isDaemon());
        Thread t = new Thread(() -> {});
        row("new isDaemon", () -> t.isDaemon());
        row("setDaemon true", () -> { t.setDaemon(true); return t.isDaemon(); });
        row("setDaemon false", () -> { t.setDaemon(false); return t.isDaemon(); });

        Cleaner cleaner = Cleaner.create();
        row("register null obj", () -> cleaner.register(null, () -> {}));
        row("register null action", () -> cleaner.register(new Object(), null));
        row("register both null", () -> cleaner.register(null, null));
        int[] runs = {0};
        Object held = new Object();
        Cleaner.Cleanable c = cleaner.register(held, () -> runs[0]++);
        row("clean", () -> { c.clean(); return runs[0]; });
        row("clean again", () -> { c.clean(); return runs[0]; });

        Files.write(Path.of(a[0]), lines, StandardCharsets.UTF_8);
    }
}
