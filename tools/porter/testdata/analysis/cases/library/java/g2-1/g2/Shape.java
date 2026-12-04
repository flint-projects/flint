package g2;

/** An open interface: applications may implement it (decision 1). */
public interface Shape {
    double area();

    default String name() {
        return "shape";
    }
}
