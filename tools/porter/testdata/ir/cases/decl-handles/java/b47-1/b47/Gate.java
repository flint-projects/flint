// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b47;

import jdk.internal.misc.Unsafe;

/** decl-handles */
public class Gate {
    private volatile int state;
    private volatile long count;
    private volatile Node head;
    private int plain;

    static final class Node {
        volatile int status;

        final int unset(int bits) {
            return U.getAndBitwiseAndInt(this, STATUS, ~bits);
        }

        final void relax(int s) {
            U.putInt(this, STATUS, s);
        }

        private static final long STATUS = U.objectFieldOffset(Node.class, "status");
    }

    public final boolean casState(int expect, int update) {
        return U.compareAndSetInt(this, STATE, expect, update);
    }

    public final int addState(int delta) {
        return U.getAndAddInt(this, STATE, delta);
    }

    public final long addCount(long delta) {
        return U.getAndAddLong(this, COUNT, delta);
    }

    public final long count() {
        return U.getLongOpaque(this, COUNT);
    }

    public final boolean casHead(Node expect, Node update) {
        return U.compareAndSetReference(this, HEAD, expect, update);
    }

    public final void release() {
        U.putIntRelease(this, STATE, 0);
    }

    public final int clear(int bits) {
        return U.getAndBitwiseAndInt(this, STATE, ~bits);
    }

    public final void pause(long nanos) {
        U.park(false, nanos);
    }

    public final boolean casPlain(int expect, int update) {
        return U.compareAndSetInt(this, PLAIN, expect, update);
    }

    public final Node swapHead(Node update) {
        return (Node) U.getAndSetReference(this, HEAD, update);
    }

    public static long offset() {
        return STATE;
    }

    public final void fence() {
        U.loadFence();
    }

    private static final Unsafe U = Unsafe.getUnsafe();
    private static final long STATE = U.objectFieldOffset(Gate.class, "state");
    private static final long COUNT = U.objectFieldOffset(Gate.class, "count");
    private static final long HEAD = U.objectFieldOffset(Gate.class, "head");
    private static final long PLAIN = U.objectFieldOffset(Gate.class, "plain");
}
