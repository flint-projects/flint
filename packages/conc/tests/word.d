/// ProcessWord across threads: the compare-and-set loops of getAndAdd, getAndAddInt, getAndBitwiseAnd and
/// getAndBitwiseOr lose no update, as Java's VarHandle and Unsafe operations don't (B47's rows).
module word;

import core.thread.osthread : Thread; // DMD on Windows resolves Thread only from its declaring module (ADR-026)
import flint.conc.word : ProcessWord;

private shared ProcessWord counter;
private shared ProcessWord wrapped;
private shared ProcessWord bits;

private enum threadCount = 8, rounds = 10_000;

/// A worker that adds `rounds` times, then moves its bit from the low byte to the next one.
private Thread worker(long bit)
{
    return new Thread(() {
        foreach (round; 0 .. rounds)
        {
            counter.getAndAdd(1);
            wrapped.getAndAddInt(1);
        }
        bits.getAndBitwiseOr(bit << 8);
        bits.getAndBitwiseAnd(~bit);
    });
}

@("ProcessWord: concurrent getAndAdd, getAndAddInt and bitwise updates all land")
unittest
{
    wrapped.set(int.max - threadCount * rounds / 2);
    bits.set(0xFF);
    Thread[threadCount] threads;
    foreach (index, ref thread; threads)
    {
        thread = worker(1L << index);
        thread.start();
    }
    foreach (thread; threads)
        thread.join();
    assert(counter.get() == threadCount * rounds);
    // int.max - 40_000 + 80_000 wraps once, at 32 bits, and stays a sign-extended int
    assert(wrapped.get() == cast(int)(int.max - threadCount * rounds / 2 + threadCount * rounds));
    assert(wrapped.get() < 0 && wrapped.get() >= int.min);
    assert(bits.get() == 0xFF00);
}
