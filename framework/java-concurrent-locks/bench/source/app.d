// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import core.stdc.stdio : fputc, stdout;
import flint.java.util.concurrent.locks.reentrantlock : ReentrantLock;

@safe:

int main(string[] args)
{
    auto lock = new ReentrantLock(args.length > 1);
    auto ready = lock.newCondition();
    lock.lock();
    lock.lock();
    ready.signal();
    const held = lock.getHoldCount();
    lock.unlock();
    lock.unlock();
    fputc(held == 2 ? '1' : '0', stdout);
    fputc('\n', stdout);
    return held & 127;
}
