/++
The JVM's boot and carrier-blocking hooks the compiled JDK asks about (ADR-038 engines): `jdk.internal.misc.VM`'s
initialization level and `jdk.internal.misc.Blocker`'s compensation brackets.

These exist only for the JVM, so each binds to the simplest behaviour that is correct for a Flint program:
- **Boot level.** A compiled program runs after Flint's startup has finished: there is no class-loading phase in
  which `System` is half-initialized. `VM.initLevel()` is `SYSTEM_BOOTED` (4), `VM.isBooted()` and
  `VM.isModuleSystemInited()` are true. Code the JDK guards with them (for example the `Blocker` and property
  paths) takes its booted branch, as it does on a running JVM.
- **Blocker.** On the JVM, `Blocker.begin()` lets a virtual thread's carrier pool add a compensating carrier while
  the thread blocks in a file operation, and `end` releases it; a platform thread gets 0 and `end(0)` does nothing.
  Flint's fibers block their carrier the same way a platform thread does (engine-reactor offloads blocking work at
  its own boundary), so `begin` is always 0 and `end` is a no-op: the platform-thread path of the JDK's code.

All of them are `pure nothrow @nogc` constants; the bindings carry those attributes, so a compiled body that brackets
a read with `Blocker.begin()`/`end` keeps its own.
+/
module flint.engine.aot.vmstate;

@safe:

/// `jdk.internal.misc.VM.SYSTEM_BOOTED`, the last initialization level.
enum int systemBooted = 4;

/// `VM.initLevel()`: always `SYSTEM_BOOTED` in a compiled program.
int vmInitLevel() pure nothrow @nogc
{
    return systemBooted;
}

/// `VM.isBooted()`: true.
bool vmIsBooted() pure nothrow @nogc
{
    return true;
}

/// `VM.isModuleSystemInited()`: true (the module system's level is below `SYSTEM_BOOTED`).
bool vmIsModuleSystemInited() pure nothrow @nogc
{
    return true;
}

/// `Blocker.begin()` and `Blocker.begin(blocking)`: 0, the value a platform thread gets (no compensation).
long blockerBegin() pure nothrow @nogc
{
    return 0;
}

/// ditto
long blockerBegin(bool blocking) pure nothrow @nogc
{
    return 0;
}

/// `Blocker.end(compensateReturn)`: nothing to release for 0, the only value `blockerBegin` gives.
void blockerEnd(long compensateReturn) pure nothrow @nogc
{
}

unittest
{
    // The values the JDK's booted branches expect, and a begin/end bracket that leaves nothing behind.
    static assert(vmInitLevel() == 4 && vmIsBooted() && vmIsModuleSystemInited());
    const comp = blockerBegin();
    assert(comp == 0 && blockerBegin(true) == 0 && blockerBegin(false) == 0);
    blockerEnd(comp);
}
