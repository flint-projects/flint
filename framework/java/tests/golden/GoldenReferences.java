// Writes the golden file that framework/java/tests/references_test.d compares: the deterministic behaviour of
// WeakReference, SoftReference, PhantomReference and ReferenceQueue, with every referent strongly held so the
// collector never runs into it. Each line is `step<TAB>result`, the result being the value, a name for a reference
// or referent, or `!`, the exception's simple class name, `: ` and its message.
//   javac GoldenReferences.java && java GoldenReferences references.tsv
import java.lang.ref.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.IdentityHashMap;
import java.util.List;
import java.util.Map;

public class GoldenReferences {
    interface Step { Object run() throws Exception; }

    static final List<String> lines = new ArrayList<>();
    static final Map<Object, String> names = new IdentityHashMap<>();

    static void row(String step, Step f) {
        String out;
        try {
            Object v = f.run();
            out = v != null && names.containsKey(v) ? names.get(v) : String.valueOf(v);
        } catch (Exception e) { out = "!" + e.getClass().getSimpleName() + ": " + e.getMessage(); }
        lines.add(step + "\t" + out);
    }

    static <T> T name(T value, String name) { names.put(value, name); return value; }

    public static void main(String[] a) throws Exception {
        Object o = name(new Object(), "o");
        Object p = name(new Object(), "p");
        ReferenceQueue<Object> q = new ReferenceQueue<>();

        WeakReference<Object> w = name(new WeakReference<>(o), "w");
        row("w.get", () -> w.get());
        row("w.refersTo(o)", () -> w.refersTo(o));
        row("w.refersTo(p)", () -> w.refersTo(p));
        row("w.refersTo(null)", () -> w.refersTo(null));
        row("w.isEnqueued", () -> w.isEnqueued());
        row("w.enqueue no queue", () -> w.enqueue());
        row("w.get after enqueue", () -> w.get());
        row("w.refersTo(null) after enqueue", () -> w.refersTo(null));

        WeakReference<Object> w2 = name(new WeakReference<>(o, q), "w2");
        row("q.poll empty", () -> q.poll());
        row("w2.enqueue", () -> w2.enqueue());
        row("w2.enqueue again", () -> w2.enqueue());
        row("w2.isEnqueued", () -> w2.isEnqueued());
        row("w2.get", () -> w2.get());
        row("q.poll", () -> q.poll());
        row("w2.isEnqueued after poll", () -> w2.isEnqueued());
        row("q.poll again", () -> q.poll());
        row("w2.enqueue after poll", () -> w2.enqueue());

        WeakReference<Object> w3 = name(new WeakReference<>(o, q), "w3");
        row("w3.clear", () -> { w3.clear(); return "ok"; });
        row("w3.get after clear", () -> w3.get());
        row("w3.isEnqueued after clear", () -> w3.isEnqueued());
        row("w3.enqueue after clear", () -> w3.enqueue());
        row("q.poll w3", () -> q.poll());

        PhantomReference<Object> ph = name(new PhantomReference<>(o, q), "ph");
        row("ph.get", () -> ph.get());
        row("ph.refersTo(o)", () -> ph.refersTo(o));
        row("ph.refersTo(null)", () -> ph.refersTo(null));
        row("ph.enqueue", () -> ph.enqueue());
        row("ph.refersTo(o) after enqueue", () -> ph.refersTo(o));
        row("q.remove(10)", () -> q.remove(10));
        PhantomReference<Object> ph0 = name(new PhantomReference<>(o, null), "ph0");
        row("ph0.enqueue null queue", () -> ph0.enqueue());
        row("ph0.isEnqueued", () -> ph0.isEnqueued());

        SoftReference<Object> s = name(new SoftReference<>(p, q), "s");
        row("s.get", () -> s.get());
        row("s.refersTo(p)", () -> s.refersTo(p));
        row("s.isEnqueued", () -> s.isEnqueued());
        SoftReference<Object> s0 = name(new SoftReference<>(p), "s0");
        row("s0.get", () -> s0.get());
        row("s0.enqueue", () -> s0.enqueue());

        WeakReference<Object> n = name(new WeakReference<>(null, q), "n");
        row("n.get", () -> n.get());
        row("n.refersTo(null)", () -> n.refersTo(null));
        row("n.refersTo(o)", () -> n.refersTo(o));
        row("n.enqueue", () -> n.enqueue());
        row("q.poll n", () -> q.poll());

        WeakReference<Object> a1 = name(new WeakReference<>(o, q), "a1");
        WeakReference<Object> a2 = name(new WeakReference<>(o, q), "a2");
        WeakReference<Object> a3 = name(new WeakReference<>(p, q), "a3");
        row("a1.enqueue", () -> a1.enqueue());
        row("a2.enqueue", () -> a2.enqueue());
        row("a3.enqueue", () -> a3.enqueue());
        row("q.poll 1", () -> q.poll());
        row("q.remove() 2", () -> q.remove());
        row("q.remove(5) 3", () -> q.remove(5));
        row("q.poll 4", () -> q.poll());
        row("q.remove(-1)", () -> q.remove(-1));
        row("q.remove(1) empty", () -> q.remove(1));
        row("a1.isEnqueued", () -> a1.isEnqueued());
        row("reachabilityFence", () -> { Reference.reachabilityFence(o); Reference.reachabilityFence(null); return "ok"; });

        Files.write(Path.of(a[0]), lines, StandardCharsets.UTF_8);
    }
}
