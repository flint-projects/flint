// Writes the golden file that framework/java-nio-channels-spi/tests/selector_test.d compares: Selector, SelectionKey,
// SelectableChannel and Pipe over the default provider. Each line is `step<TAB>result`, the result being the value or
// `!`, the exception's simple class name, `: ` and its message.
//   javac GoldenSelector.java && java GoldenSelector selector.tsv
import java.nio.ByteBuffer;
import java.nio.channels.*;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.List;

public class GoldenSelector {
    interface Step { Object run() throws Exception; }

    static final List<String> lines = new ArrayList<>();

    static void row(String step, Step f) {
        String out;
        try { out = String.valueOf(f.run()); }
        catch (Exception e) { out = "!" + e.getClass().getSimpleName() + ": " + e.getMessage(); }
        lines.add(step + "\t" + out);
    }

    static String bytes(ByteBuffer b) {
        b.flip();
        StringBuilder s = new StringBuilder();
        while (b.hasRemaining()) s.append((char) b.get());
        return s.toString();
    }

    public static void main(String[] a) throws Exception {
        Selector sel = Selector.open();
        Pipe pipe = Pipe.open();
        Pipe.SourceChannel src = pipe.source();
        Pipe.SinkChannel snk = pipe.sink();
        Object att = "attached";
        row("open", () -> sel.isOpen());
        row("validOps", () -> src.validOps() + " " + snk.validOps());
        row("blocking", () -> src.isBlocking() + " " + snk.isBlocking());
        row("register blocking", () -> src.register(sel, SelectionKey.OP_READ));
        row("configure", () -> (src.configureBlocking(false) == src) + " " + src.isBlocking());
        snk.configureBlocking(false);
        row("register bad ops", () -> src.register(sel, SelectionKey.OP_WRITE));
        row("registered before", () -> src.isRegistered() + " " + src.keyFor(sel));
        SelectionKey rk = src.register(sel, SelectionKey.OP_READ, att);
        SelectionKey wk = snk.register(sel, 0);
        row("registered", () -> src.isRegistered() + " " + (src.keyFor(sel) == rk) + " " + rk.attachment());
        row("key", () -> (rk.channel() == src) + " " + (rk.selector() == sel) + " " + rk.isValid() + " " + rk.interestOps());
        row("keys", () -> sel.keys().size() + " " + sel.selectedKeys().size());
        row("keys add", () -> sel.keys().add(rk));
        row("selectNow empty", () -> sel.selectNow());
        row("select timeout", () -> sel.select(10));
        row("select negative", () -> sel.select(-1));
        row("wakeup then select", () -> { sel.wakeup(); return sel.select(); });
        row("write", () -> snk.write(ByteBuffer.wrap("hello".getBytes())));
        row("select ready", () -> sel.select(1000));
        row("selected", () -> sel.selectedKeys().size() + " " + sel.selectedKeys().contains(rk) + " " + rk.readyOps() + " " + rk.isReadable() + " " + rk.isWritable());
        row("select again", () -> sel.selectNow());
        row("interest or", () -> wk.interestOpsOr(SelectionKey.OP_WRITE) + " " + wk.interestOps());
        row("select writable", () -> sel.selectNow() + " " + wk.readyOps() + " " + wk.isWritable() + " " + rk.readyOps());
        row("interest and", () -> wk.interestOpsAnd(0) + " " + wk.interestOps());
        row("bad interest", () -> wk.interestOps(SelectionKey.OP_READ));
        row("read", () -> { ByteBuffer b = ByteBuffer.allocate(16); int n = src.read(b); return n + " " + bytes(b); });
        row("read empty", () -> src.read(ByteBuffer.allocate(4)));
        row("selected remove", () -> sel.selectedKeys().remove(rk) + " " + sel.selectedKeys().size());
        row("attach", () -> rk.attach("other") + " " + rk.attachment());
        row("register again", () -> (src.register(sel, SelectionKey.OP_READ, "again") == rk) + " " + rk.attachment());
        row("block registered", () -> src.configureBlocking(true));
        row("cancel", () -> { wk.cancel(); return wk.isValid() + " " + snk.isRegistered(); });
        row("cancelled interest", () -> wk.interestOps());
        row("cancelled ready", () -> wk.readyOps());
        row("after select", () -> sel.selectNow() + " " + sel.keys().size() + " " + snk.isRegistered() + " " + snk.keyFor(sel));
        row("block unregistered", () -> snk.configureBlocking(true).isBlocking());
        row("close sink", () -> { snk.close(); return snk.isOpen(); });
        row("eof select", () -> sel.select(1000) + " " + rk.isReadable());
        row("read eof", () -> src.read(ByteBuffer.allocate(4)));
        row("register closed", () -> snk.register(sel, 0));
        row("close selector", () -> { sel.close(); return sel.isOpen() + " " + rk.isValid() + " " + src.isRegistered(); });
        row("closed select", () -> sel.select());
        row("closed keys", () -> sel.keys());
        row("closed wakeup", () -> sel.wakeup() == sel);
        row("register closed selector", () -> src.register(sel, SelectionKey.OP_READ));
        row("close source", () -> { src.close(); return src.isOpen(); });
        row("read closed", () -> src.read(ByteBuffer.allocate(4)));
        row("configure closed", () -> src.configureBlocking(false));

        Files.write(Path.of(a[0]), lines, StandardCharsets.UTF_8);
    }
}
