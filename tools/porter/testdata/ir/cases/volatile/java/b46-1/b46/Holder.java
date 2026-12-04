// SPDX-License-Identifier: Apache-2.0
// Copyright 2026 The Flint authors
package b46;

/** volatile */
public class Holder {
    private volatile Spi spi;
    private volatile boolean readOnly;
    private volatile int state;
    private volatile long count;
    public Holder(Spi s) {
        this.spi = s;
    }
    public void setSpi(Spi s) {
        spi = s;
    }
    public boolean hasSpi() {
        return spi != null;
    }
    public Spi spi() {
        return spi;
    }
    public void setReadOnly() {
        readOnly = true;
    }
    public boolean isReadOnly() {
        return readOnly;
    }
    public int state() {
        return state;
    }
    public long count() {
        return count;
    }
    public void reset(long c) {
        count = c;
        state = 0;
    }
    public void bump() {
        state++;
    }
    public void add(int n) {
        state += n;
    }
    public boolean mark() {
        return readOnly = true;
    }
    /** B48: an inner class reads and writes the enclosing instance's volatile boolean (this.outer.readOnly) */
    final class Watcher {
        boolean watching() {
            return readOnly;
        }
        void lock() {
            readOnly = true;
        }
    }
}
