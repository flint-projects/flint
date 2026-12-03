// Writes the golden file that framework/java/tests/clock_test.d compares: Clock's fixed, offset and tick clocks over
// a fixed instant, the system clocks' zones, names, equality and hashes, and the factories' failures. Each line is
// `step<TAB>result`, the result being the value or `!`, the exception's simple class name, `: ` and its message.
//   javac GoldenClock.java && java GoldenClock clock.tsv
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.time.*;
import java.util.ArrayList;
import java.util.List;

public class GoldenClock {
    interface Step { Object run() throws Exception; }

    static final List<String> lines = new ArrayList<>();

    static void row(String step, Step f) {
        String out;
        try { out = String.valueOf(f.run()); }
        catch (Exception e) { out = "!" + e.getClass().getSimpleName() + ": " + e.getMessage(); }
        lines.add(step + "\t" + out);
    }

    public static void main(String[] a) throws Exception {
        Instant at = Instant.parse("2007-12-03T10:15:30.123456789Z");
        ZoneId utc = ZoneOffset.UTC;
        ZoneId plus2 = ZoneId.of("+02:00");
        Clock fixed = Clock.fixed(at, utc);
        row("fixed.instant", () -> fixed.instant());
        row("fixed.millis", () -> fixed.millis());
        row("fixed.getZone", () -> fixed.getZone());
        row("fixed.toString", () -> fixed.toString());
        row("fixed.hashCode", () -> fixed.hashCode());
        row("fixed.equals same", () -> fixed.equals(Clock.fixed(at, utc)));
        row("fixed.equals other zone", () -> fixed.equals(Clock.fixed(at, plus2)));
        row("fixed.withZone same", () -> fixed.withZone(utc) == fixed);
        row("fixed.withZone +02", () -> fixed.withZone(plus2));
        Clock before = Clock.fixed(Instant.parse("1969-12-31T23:59:59.999Z"), plus2);
        row("fixed pre-epoch millis", () -> before.millis());
        row("fixed pre-epoch toString", () -> before);

        Clock offset = Clock.offset(fixed, Duration.ofSeconds(-3600, 500));
        row("offset.instant", () -> offset.instant());
        row("offset.millis", () -> offset.millis());
        row("offset.getZone", () -> offset.getZone());
        row("offset.toString", () -> offset);
        row("offset.hashCode", () -> offset.hashCode());
        row("offset.equals", () -> offset.equals(Clock.offset(Clock.fixed(at, utc), Duration.ofSeconds(-3600, 500))));
        row("offset.withZone", () -> offset.withZone(plus2));
        row("offset zero is base", () -> Clock.offset(fixed, Duration.ZERO) == fixed);
        row("offset null", () -> Clock.offset(null, Duration.ofSeconds(1)));
        row("offset overflow millis", () -> Clock.offset(Clock.fixed(Instant.ofEpochMilli(Long.MAX_VALUE - 5), utc), Duration.ofMillis(10)).millis());

        Clock tick = Clock.tick(fixed, Duration.ofMillis(250));
        row("tick250.instant", () -> tick.instant());
        row("tick250.millis", () -> tick.millis());
        row("tick250.toString", () -> tick);
        row("tick250.hashCode", () -> tick.hashCode());
        row("tick250.equals", () -> tick.equals(Clock.tick(Clock.fixed(at, utc), Duration.ofMillis(250))));
        row("tick250.withZone", () -> tick.withZone(plus2));
        Clock tick100ns = Clock.tick(fixed, Duration.ofNanos(100));
        row("tick100ns.instant", () -> tick100ns.instant());
        row("tick100ns.millis", () -> tick100ns.millis());
        row("tick100ns.toString", () -> tick100ns);
        Clock tickMinutes = Clock.tick(fixed, Duration.ofMinutes(1));
        row("tickMinute.instant", () -> tickMinutes.instant());
        row("tickMinute pre-epoch", () -> Clock.tick(before, Duration.ofSeconds(1)).instant());
        row("tick 1ns is base", () -> Clock.tick(fixed, Duration.ofNanos(1)) == fixed);
        row("tick 0 is base", () -> Clock.tick(fixed, Duration.ZERO) == fixed);
        row("tick negative", () -> Clock.tick(fixed, Duration.ofNanos(-1)));
        row("tick 7ns", () -> Clock.tick(fixed, Duration.ofNanos(7)));
        row("tick 1500us", () -> Clock.tick(fixed, Duration.ofNanos(1_500_000)));
        row("tick null", () -> Clock.tick(null, Duration.ofSeconds(1)));
        row("tick huge", () -> Clock.tick(fixed, Duration.ofSeconds(Long.MAX_VALUE / 1000)));

        row("systemUTC.getZone", () -> Clock.systemUTC().getZone());
        row("systemUTC.toString", () -> Clock.systemUTC());
        row("systemUTC.equals", () -> Clock.systemUTC().equals(Clock.system(utc)));
        row("systemUTC.hashCode", () -> Clock.systemUTC().hashCode());
        row("system +02 toString", () -> Clock.system(plus2));
        row("system +02 hashCode", () -> Clock.system(plus2).hashCode());
        row("system +02 equals utc", () -> Clock.system(plus2).equals(Clock.systemUTC()));
        row("system withZone", () -> Clock.systemUTC().withZone(plus2));
        row("tickSeconds", () -> Clock.tickSeconds(utc));
        row("tickMillis", () -> Clock.tickMillis(plus2));
        row("tickMinutes", () -> Clock.tickMinutes(utc));
        row("tickMinutes.equals", () -> Clock.tickMinutes(utc).equals(Clock.tickMinutes(utc)));
        row("tickMinutes.hashCode", () -> Clock.tickMinutes(utc).hashCode());

        Files.write(Path.of(a[0]), lines, StandardCharsets.UTF_8);
    }
}
