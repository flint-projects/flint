module reentrant_lock_probe;

import flint.java.util.concurrent.locks.reentrantlock : ReentrantLock;

@safe:

int main(string[] args)
{
    auto lock = new ReentrantLock(args.length > 1);
    auto ready = lock.newCondition();
    lock.lock();
    ready.signal();
    const held = lock.getHoldCount();
    lock.unlock();
    return held == 1 ? 0 : 1;
}
