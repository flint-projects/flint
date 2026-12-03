// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module flint.java.nativedaemonthreadprobe;

import core.atomic : atomicLoad, atomicStore;
import flint.java.nativedaemonthread : daemonAfterPark, daemonBeforePark, nativeDaemonThreadSpawn;

@safe:

int main()
{
    auto alive = new shared(uint)(1);
    auto joinWord = new shared(uint)(0);
    auto ran = new shared(uint)(0);
    void delegate() @safe nothrow work = () { atomicStore(*ran, 1); };
    void delegate() @safe nothrow finish = () { atomicStore(*alive, 0); };
    if (!nativeDaemonThreadSpawn(new Object, work, finish, joinWord))
        return 1;
    while (atomicLoad(*alive) != 0)
    {
        daemonBeforePark();
        daemonAfterPark();
    }
    return atomicLoad(*ran) == 1 ? 0 : 1;
}
