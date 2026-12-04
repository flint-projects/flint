package g2;

public enum Kind {
    ROUND, SQUARE;

    Kind next() {
        return values()[(ordinal() + 1) % 2];
    }
}
