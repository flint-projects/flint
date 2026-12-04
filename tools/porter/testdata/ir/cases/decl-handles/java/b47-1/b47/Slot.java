// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b47;

import java.lang.invoke.MethodHandles;
import java.lang.invoke.VarHandle;

public class Slot {
    private volatile Item item;
    private volatile int bound;
    private volatile boolean done;

    public boolean offer(Item i) {
        return ITEM.compareAndSet(this, null, i);
    }

    public Item peek() {
        return (Item) ITEM.getAcquire(this);
    }

    public void publish(Item i) {
        ITEM.setRelease(this, i);
    }

    public int grow() {
        return (int) BOUND.getAndAdd(this, 1);
    }

    public boolean finish() {
        return DONE.compareAndSet(this, false, true);
    }

    public boolean isDone() {
        return (boolean) DONE.getVolatile(this);
    }

    public static boolean claim(Slot s, int b) {
        return BOUND.weakCompareAndSet(s, b, b + 1);
    }

    public static int at(int[] a, int i) {
        return (int) AA.getVolatile(a, i);
    }

    private static final VarHandle ITEM;
    private static final VarHandle BOUND;
    private static final VarHandle DONE;
    private static final VarHandle AA = MethodHandles.arrayElementVarHandle(int[].class);

    static {
        try {
            MethodHandles.Lookup l = MethodHandles.lookup();
            ITEM = l.findVarHandle(Slot.class, "item", Item.class);
            BOUND = l.findVarHandle(Slot.class, "bound", int.class);
            DONE = l.findVarHandle(Slot.class, "done", boolean.class);
        } catch (ReflectiveOperationException e) {
            throw new ExceptionInInitializerError(e);
        }
    }
}
