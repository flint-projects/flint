package g2;

import java.util.function.Supplier;

/** An open class whose public members are the library's entries (root L1). */
public class Registry {
    private Shape last;
    public Shape exposed;
    private final Object[] cells = new Object[4];
    static final String PREFIX;

    static {
        PREFIX = "g2:";
    }

    public Shape make(boolean round) {
        Shape s = round ? new Circle(1.0) : new Square(2.0);
        last = s;
        return s;
    }

    public double total(Shape given) {
        double a = given.area();
        Shape mine = new Circle(2.0);
        a += mine.area();
        a += helper(mine);
        return a + last.area();
    }

    private double helper(Shape s) {
        if (s instanceof Circle c) {
            return c.area();
        }
        return ((Square) s).area();
    }

    private void unused() {
        cells[0] = "x";
    }

    public String label(Object o) {
        Supplier<String> sup = () -> PREFIX + o;
        return sup.get();
    }

    public int count(String... names) {
        return names.length;
    }

    public int callCount() {
        return count("a", "b");
    }

    public Object first() {
        return cells[0];
    }

    public native long nativeTime();

    public Runnable task(final int n) {
        class Counter implements Runnable {
            int seen;

            public void run() {
                seen += n;
            }
        }
        return new Counter();
    }

    public Shape anon() {
        return new Shape() {
            public double area() {
                return 0;
            }
        };
    }

    public double pairArea(String n) {
        Pair p = new Pair(n, new Circle(3.0));
        return p.shape().area();
    }

    public Kind kind(Point p) {
        return p.x() > 0 ? Kind.ROUND : Kind.SQUARE.next();
    }
}
