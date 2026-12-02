// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module flint.java.nativethreadlifecycleprobe;

import core.atomic : atomicLoad, atomicStore;
import flint.java.nativethreadlifecycle : InterruptWait, nativeThreadJoin, nativeThreadSpawn;

@safe:

int main()
{
    auto alive = new shared(uint)(1);
    auto joinWord = new shared(uint)(0);
    auto ran = new shared(uint)(0);
    void delegate() @safe nothrow work = () { atomicStore(*ran, 1); };
    void delegate() @safe nothrow finish = () { atomicStore(*alive, 0); };
    if (!nativeThreadSpawn(new Object, work, finish, joinWord))
        return 1;
    nativeThreadJoin(alive, joinWord, 0, InterruptWait.init);
    return atomicLoad(*ran) == 1 ? 0 : 1;
}
