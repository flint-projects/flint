package g2;

/** A package-private class: no code outside g2 can name it. */
class Square implements Shape {
    final double side;

    Square(double side) {
        this.side = side;
    }

    public double area() {
        return side * side;
    }
}
