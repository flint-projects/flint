package g2;

/** An open abstract class the library never instantiates: an application's subclass runs its methods. */
public abstract class Base {
    int runs;

    void helper() {
        runs++;
    }

    public final void run() {
        helper();
    }
}
