/++
A counting proxy over the running collector, for the per-request allocation gate (policy/request-allocations.json,
owner decision 9a9aefa0).

`install` puts a `CountingGC` in front of whatever collector druntime runs (its default conservative collector in
shipped programs), through druntime's own `gc_setProxy`. Every call is forwarded unchanged; on the way, each thread
counts its allocations, and the bytes the collector itself counts for them: the difference of the collector's
`allocatedInCurrentThread` around each forwarded call, so the bytes equal druntime's by construction. Threads register
on their first allocation and leave in `cleanupThread`, so a test client can read what a server's threads allocated.

With call-site recording on, each counted allocation also keeps its return addresses, which `topSites` symbolizes.
This is test support: nothing installs it unless a test does.
+/
module flint.arena.sys.gc.counting;

@system:

import core.gc.gcinterface : BlkInfo, GC, RangeIterator, RootIterator;
import core.internal.spinlock : SpinLock;
import core.thread.threadbase : ThreadBase;
static import core.memory;

private extern (C) GC gc_getProxy() nothrow @nogc;
private extern (C) void gc_setProxy(GC proxy) nothrow;
private extern (C) void gc_clrProxy() nothrow;

/// Return addresses kept per recorded allocation.
private enum siteDepth = 8;

/// Recorded allocations kept per thread.
private enum siteCapacity = 4_096;

/// Rows each thread records, `siteCapacity` unless `recordCallSites` asks for more (a live-set census records a whole
/// start-up).
private __gshared size_t recordCapacity = siteCapacity;

/// One thread's totals, linked into the registry under `registryLock`.
private struct ThreadCounts
{
    shared ulong count;
    shared ulong bytes;
    ThreadCounts* next;
    ThreadBase owner;
    bool registered;
    size_t recorded;
    /// Recorded allocations, `capacity` rows malloc'd on the first recording: each row's return addresses, then the
    /// allocation's bytes, then its address. The buffer is not a GC root, so recording keeps nothing alive.
    void*[siteDepth + 2]* sites;
    size_t capacity;
}

private ThreadCounts threadCounts; // thread-local by design (policy/safety-policy.json)
private __gshared ThreadCounts* registry;
/// Rows recorded by threads that have exited, kept for a census (malloc'd, under `registryLock`).
private __gshared void*[siteDepth + 2]* retired;
private __gshared size_t retiredCount;
/// The totals of threads that have exited, under `registryLock`: a server's workers exit before a program reports
/// its run (Flint Boot's FLINT_ALLOCATION_REPORT), and a thread that exits between two readings must not take its
/// allocations back.
private __gshared ulong exitedCount, exitedBytes;
private shared SpinLock registryLock = SpinLock(SpinLock.Contention.brief);
private __gshared CountingGC installed;
private shared bool recordSites;

/// Forwards every call to the collector it was installed over, counting allocations per thread.
final class CountingGC : GC
{
    private GC inner;
    /// While druntime copies roots and ranges in `gc_setProxy`/`gc_clrProxy`, they already live in `inner`.
    private bool copying;

    this(GC inner) nothrow @nogc
    {
        this.inner = inner;
    }

    private void counted(size_t before, bool newBlock, void* block = null) nothrow
    {
        import core.atomic : MemoryOrder, atomicLoad, atomicStore;

        if (!threadCounts.registered)
            register();
        const added = inner.allocatedInCurrentThread() - before;
        atomicStore!(MemoryOrder.raw)(threadCounts.bytes, atomicLoad!(MemoryOrder.raw)(threadCounts.bytes) + added);
        if (!newBlock)
            return;
        atomicStore!(MemoryOrder.raw)(threadCounts.count, atomicLoad!(MemoryOrder.raw)(threadCounts.count) + 1);
        if (atomicLoad!(MemoryOrder.raw)(recordSites))
            record(added, block);
    }

    void enable()
    {
        inner.enable();
    }

    void disable()
    {
        inner.disable();
    }

    void collect() nothrow
    {
        inner.collect();
    }

    void minimize() nothrow
    {
        inner.minimize();
    }

    uint getAttr(void* p) nothrow
    {
        return inner.getAttr(p);
    }

    uint setAttr(void* p, uint mask) nothrow
    {
        return inner.setAttr(p, mask);
    }

    uint clrAttr(void* p, uint mask) nothrow
    {
        return inner.clrAttr(p, mask);
    }

    void* malloc(size_t size, uint bits, const TypeInfo ti) nothrow
    {
        const before = inner.allocatedInCurrentThread();
        auto p = inner.malloc(size, bits, ti);
        counted(before, p !is null, p);
        return p;
    }

    BlkInfo qalloc(size_t size, uint bits, const scope TypeInfo ti) nothrow
    {
        const before = inner.allocatedInCurrentThread();
        auto info = inner.qalloc(size, bits, ti);
        counted(before, info.base !is null, info.base);
        return info;
    }

    void* calloc(size_t size, uint bits, const TypeInfo ti) nothrow
    {
        const before = inner.allocatedInCurrentThread();
        auto p = inner.calloc(size, bits, ti);
        counted(before, p !is null, p);
        return p;
    }

    void* realloc(void* p, size_t size, uint bits, const TypeInfo ti) nothrow
    {
        const before = inner.allocatedInCurrentThread();
        auto moved = inner.realloc(p, size, bits, ti);
        counted(before, moved !is null && moved !is p, moved);
        return moved;
    }

    size_t extend(void* p, size_t minsize, size_t maxsize, const TypeInfo ti) nothrow
    {
        const before = inner.allocatedInCurrentThread();
        const extended = inner.extend(p, minsize, maxsize, ti);
        counted(before, false);
        return extended;
    }

    size_t reserve(size_t size) nothrow
    {
        return inner.reserve(size);
    }

    void free(void* p) nothrow @nogc
    {
        inner.free(p);
    }

    void* addrOf(void* p) nothrow @nogc
    {
        return inner.addrOf(p);
    }

    size_t sizeOf(void* p) nothrow @nogc
    {
        return inner.sizeOf(p);
    }

    BlkInfo query(void* p) nothrow
    {
        return inner.query(p);
    }

    // SAFETY: Forwards to the inner collector's @safe statistics; no pointer is involved.
    core.memory.GC.Stats stats() @trusted nothrow @nogc
    {
        return inner.stats();
    }

    // SAFETY: Forwards to the inner collector's @safe profile counters; no pointer is involved.
    core.memory.GC.ProfileStats profileStats() @trusted nothrow @nogc
    {
        return inner.profileStats();
    }

    void addRoot(void* p) nothrow @nogc
    {
        if (!copying)
            inner.addRoot(p);
    }

    void removeRoot(void* p) nothrow @nogc
    {
        if (!copying)
            inner.removeRoot(p);
    }

    @property RootIterator rootIter() @nogc
    {
        return inner.rootIter;
    }

    void addRange(void* p, size_t sz, const TypeInfo ti) nothrow @nogc
    {
        if (!copying)
            inner.addRange(p, sz, ti);
    }

    void removeRange(void* p) nothrow @nogc
    {
        if (!copying)
            inner.removeRange(p);
    }

    @property RangeIterator rangeIter() @nogc
    {
        return inner.rangeIter;
    }

    void runFinalizers(const scope void[] segment) nothrow
    {
        inner.runFinalizers(segment);
    }

    // SAFETY: Forwards to the inner collector's @safe query; no pointer is involved.
    @trusted bool inFinalizer() nothrow @nogc
    {
        return inner.inFinalizer();
    }

    ulong allocatedInCurrentThread() nothrow
    {
        return inner.allocatedInCurrentThread();
    }

    void[] getArrayUsed(void* ptr, bool atomic = false) nothrow
    {
        return inner.getArrayUsed(ptr, atomic);
    }

    // SAFETY: Forwards the caller's slice to the inner collector's @safe operation unchanged.
    @trusted bool expandArrayUsed(void[] slice, size_t newUsed, bool atomic = false) nothrow
    {
        const before = inner.allocatedInCurrentThread();
        const expanded = inner.expandArrayUsed(slice, newUsed, atomic);
        counted(before, false);
        return expanded;
    }

    // SAFETY: Forwards the caller's slice to the inner collector's @safe operation unchanged.
    @trusted size_t reserveArrayCapacity(void[] slice, size_t request, bool atomic = false) nothrow
    {
        return inner.reserveArrayCapacity(slice, request, atomic);
    }

    bool shrinkArrayUsed(void[] slice, size_t existingUsed, bool atomic = false) nothrow
    {
        return inner.shrinkArrayUsed(slice, existingUsed, atomic);
    }

    void initThread(ThreadBase thread) nothrow @nogc
    {
        inner.initThread(thread);
    }

    void cleanupThread(ThreadBase thread) nothrow @nogc
    {
        unregister(thread);
        inner.cleanupThread(thread);
    }
}

/// Link this thread's totals into the registry.
private void register() nothrow @nogc
{
    registryLock.lock();
    scope (exit)
        registryLock.unlock();
    threadCounts.owner = ThreadBase.getThis();
    threadCounts.next = registry;
    registry = &threadCounts;
    threadCounts.registered = true;
}

/// Unlink the totals `owner` registered, before its TLS goes away.
private void unregister(ThreadBase owner) nothrow @nogc
{
    registryLock.lock();
    scope (exit)
        registryLock.unlock();
    for (auto link = &registry; *link !is null; link = &(*link).next)
    {
        if ((*link).owner is owner)
        {
            import core.atomic : MemoryOrder, atomicLoad;

            auto counts = *link;
            exitedCount += atomicLoad!(MemoryOrder.raw)(counts.count);
            exitedBytes += atomicLoad!(MemoryOrder.raw)(counts.bytes);
            *link = counts.next;
            counts.registered = false;
            counts.next = null;
            retire(*counts);
            releaseSites(*counts);
            return;
        }
    }
}

/// Keep an exiting thread's recorded rows for a census; the caller holds the registry lock.
private void retire(ref ThreadCounts counts) nothrow @nogc
{
    import core.stdc.stdlib : crealloc = realloc;
    import core.stdc.string : memcpy;

    if (counts.sites is null || counts.recorded == 0)
        return;
    auto grown = cast(void*[siteDepth + 2]*) crealloc(retired,
            (retiredCount + counts.recorded) * (void*[siteDepth + 2]).sizeof);
    if (grown is null)
        return;
    retired = grown;
    memcpy(retired + retiredCount, counts.sites, counts.recorded * (void*[siteDepth + 2]).sizeof);
    retiredCount += counts.recorded;
}

/// Free the retired rows; the caller holds the registry lock.
private void freeRetired() nothrow @nogc
{
    import core.stdc.stdlib : cfree = free;

    cfree(retired);
    retired = null;
    retiredCount = 0;
}

/// Free a record's call-site buffer.
private void releaseSites(ref ThreadCounts counts) nothrow @nogc
{
    import core.stdc.stdlib : cfree = free;

    cfree(counts.sites);
    counts.sites = null;
    counts.recorded = 0;
}

/// Keep the return addresses of the allocation being counted, past `record` and `counted` (Linux only).
private void record(size_t bytes, void* block) nothrow @nogc
{
    version (linux)
    {
        import core.stdc.stdlib : cmalloc = malloc;
        import core.sys.linux.execinfo : backtrace;

        if (threadCounts.sites is null)
        {
            threadCounts.capacity = recordCapacity;
            threadCounts.sites = cast(void*[siteDepth + 2]*) cmalloc(threadCounts.capacity * (void*[siteDepth + 2])
                    .sizeof);
            if (threadCounts.sites is null)
                return;
        }
        if (threadCounts.recorded >= threadCounts.capacity)
            return;
        void*[siteDepth + 2] raw;
        const found = backtrace(raw.ptr, cast(int) raw.length);
        auto frames = threadCounts.sites[threadCounts.recorded++][];
        frames[] = null;
        foreach (i; 0 .. siteDepth)
            if (i + 2 < found)
                frames[i] = raw[i + 2];
        frames[siteDepth] = cast(void*) bytes;
        frames[siteDepth + 1] = block;
    }
}

/// Put the counting proxy in front of the running collector; false if it is installed already. Call it before
/// starting the threads to be counted.
// SAFETY: druntime's gc_setProxy swaps its instance pointer; the proxy forwards every call to the collector it saved,
// and ignores the roots and ranges druntime copies into it, which that collector already holds.
@trusted bool install() nothrow
{
    if (installed !is null)
        return false;
    auto inner = gc_getProxy();
    installed = new CountingGC(inner); // allocated by the inner collector, before the switch
    installed.copying = true;
    gc_setProxy(installed);
    installed.copying = false;
    return true;
}

/// Remove the counting proxy.
// SAFETY: gc_clrProxy restores druntime's own instance; the proxy ignores the root and range removals it replays.
@trusted void uninstall() nothrow
{
    if (installed is null)
        return;
    installed.copying = true;
    gc_clrProxy();
    installed = null;
    registryLock.lock();
    for (auto counts = registry; counts !is null; counts = counts.next)
        releaseSites(*counts);
    freeRetired();
    exitedCount = exitedBytes = 0;
    registryLock.unlock();
}

/// Whether the counting proxy is installed.
// SAFETY: Reads one __gshared reference.
@trusted bool isInstalled() nothrow @nogc
{
    return installed !is null;
}

/// The allocations and bytes of every registered thread but the caller.
// SAFETY: Walks the registry under its lock; each record stays linked until its thread's cleanupThread unlinks it.
@trusted void otherThreads(out ulong count, out ulong bytes) nothrow @nogc
{
    import core.atomic : MemoryOrder, atomicLoad;

    registryLock.lock();
    scope (exit)
        registryLock.unlock();
    count = exitedCount;
    bytes = exitedBytes;
    for (auto counts = registry; counts !is null; counts = counts.next)
    {
        if (counts is &threadCounts)
            continue;
        count += atomicLoad!(MemoryOrder.raw)(counts.count);
        bytes += atomicLoad!(MemoryOrder.raw)(counts.bytes);
    }
}

/// The calling thread's allocations and bytes.
// SAFETY: Reads the calling thread's own TLS record.
@trusted void thisThread(out ulong count, out ulong bytes) nothrow @nogc
{
    import core.atomic : MemoryOrder, atomicLoad;

    count = atomicLoad!(MemoryOrder.raw)(threadCounts.count);
    bytes = atomicLoad!(MemoryOrder.raw)(threadCounts.bytes);
}

/// Turn call-site recording on (clearing what every thread recorded) or off. Turn it off before `topSites`.
// SAFETY: Resets each linked record's count under the registry lock; the site buffers stay owned by their records.
@trusted void recordCallSites(bool on, size_t capacity = siteCapacity) nothrow @nogc
{
    import core.atomic : atomicStore;

    if (on)
    {
        registryLock.lock();
        for (auto counts = registry; counts !is null; counts = counts.next)
            if (counts.capacity == capacity)
                counts.recorded = 0;
            else
                releaseSites(*counts); // reallocated at the new capacity on the next recording
        recordCapacity = capacity;
        freeRetired();
        registryLock.unlock();
    }
    atomicStore(recordSites, on);
}

/// The `limit` most frequent first frames outside druntime and this module among the allocations other threads
/// recorded, as "count  function" lines.
// SAFETY: Copies the recorded return addresses under the registry lock, then symbolizes copies only.
@trusted string[] topSites(size_t limit, bool includeCaller = false)
{
    size_t[2][string] tally;
    version (linux)
        tallySites(tally, includeCaller);
    string[] lines;
    foreach (name, counts; tally)
        lines ~= rightAligned(counts[0]) ~ rightAligned(counts[1], 11) ~ " B  " ~ name;
    sortDescending(lines);
    return lines.length > limit ? lines[0 .. limit] : lines;
}

/++
The live set by allocation site: of the allocations recorded, those whose block is still allocated (at the same
address, at least as large), tallied by the first frame outside druntime and the counter, as
"bytes B  count  scanned-bytes B  function" lines ordered by bytes. Collect first. Blocks marked NO_SCAN are skipped
by marking; the scanned column is what each collection reads.
+/
// SAFETY: As topSites; the liveness and attribute queries go to the inner collector with recorded addresses only.
@trusted string[] liveSites(size_t limit, bool includeCaller = true)
{
    size_t[3][string] tally;
    version (linux)
        tallyLive(tally, includeCaller);
    string[] lines;
    foreach (name, counts; tally)
        lines ~= rightAligned(counts[1], 11) ~ " B" ~ rightAligned(counts[0],
                7) ~ rightAligned(counts[2], 11) ~ " B  " ~ name;
    sortDescending(lines);
    return lines.length > limit ? lines[0 .. limit] : lines;
}

version (linux) private void tallyLive(ref size_t[3][string] tally, bool includeCaller)
{
    if (!threadCounts.registered)
        register();
    auto rows = recordedRows(includeCaller);
    void*[siteDepth + 2][] live;
    foreach (ref row; rows)
    {
        auto block = row[siteDepth + 1];
        // Still allocated at the same base, or just before it: a large appendable array's pointer is its data, past
        // a prefix of up to 64 bytes. A different block reusing the address is possible but rare in a census.
        if (block is null || installed is null)
            continue;
        const base = installed.inner.addrOf(block);
        if (base is null || block - base > 64)
            continue;
        live ~= row;
    }
    const names = symbolize(executableOffsets(live));
    foreach (ref frames; live)
        foreach (i, frame; frames[0 .. siteDepth])
        {
            string name = names.get(frame, null);
            if (frame is null || runtimeFrame(name))
            {
                // Every recorded frame is druntime's or the counter's: attribute the block to its first resolved one.
                if (i + 1 < siteDepth && frames[i + 1]!is null)
                    continue;
                name = "runtime: " ~ firstResolved(frames[0 .. siteDepth], names);
            }
            auto counts = name in tally;
            if (counts is null)
            {
                tally[name] = [0, 0, 0];
                counts = name in tally;
            }
            const bytes = cast(size_t) frames[siteDepth];
            (*counts)[0] += 1;
            (*counts)[1] += bytes;
            if (!(installed.inner.getAttr(installed.inner.addrOf(frames[siteDepth + 1])) & core
                    .memory.GC.BlkAttr.NO_SCAN))
                (*counts)[2] += bytes;
            break;
        }
}

/// The first frame of a row that symbolized to a name other than the counter's own.
version (linux) private string firstResolved(const(void*)[] frames, const string[const(void)* ] names)
{
    foreach (frame; frames)
    {
        const name = names.get(frame, null);
        if (name.length && name != "??" && !(name.length > 19 && name[0 .. 19] == "flint.arena.sys.gc."))
            return name;
    }
    return "??";
}

/// The same tally ordered by bytes.
// SAFETY: As topSites: symbolizes copies of the recorded addresses.
@trusted string[] topSitesByBytes(size_t limit, bool includeCaller = false)
{
    size_t[2][string] tally;
    version (linux)
        tallySites(tally, includeCaller);
    string[] lines;
    foreach (name, counts; tally)
        lines ~= rightAligned(counts[1], 11) ~ " B" ~ rightAligned(counts[0]) ~ "  " ~ name;
    sortDescending(lines);
    return lines.length > limit ? lines[0 .. limit] : lines;
}

version (linux) private void tallySites(ref size_t[2][string] tally, bool includeCaller)
{
    if (!threadCounts.registered)
        register(); // the helpers allocate; a first registration under the lock would wait on itself
    auto rows = recordedRows(includeCaller);
    const names = symbolize(executableOffsets(rows));
    foreach (ref frames; rows)
        foreach (frame; frames[0 .. siteDepth])
        {
            const name = names.get(frame, null);
            if (frame is null || runtimeFrame(name))
                continue;
            auto counts = name in tally;
            if (counts is null)
            {
                tally[name] = [0, 0];
                counts = name in tally;
            }
            (*counts)[0] += 1;
            (*counts)[1] += cast(size_t) frames[siteDepth];
            break;
        }
}

/// Every other thread's recorded frames, copied out under the registry lock.
version (linux) private void*[siteDepth + 2][] recordedRows(bool includeCaller)
{
    void*[siteDepth + 2][] rows;
    registryLock.lock();
    scope (exit)
        registryLock.unlock();
    for (auto counts = registry; counts !is null; counts = counts.next)
        if ((includeCaller || counts !is &threadCounts) && counts.sites !is null)
            rows ~= counts.sites[0 .. counts.recorded];
    if (retired !is null)
        rows ~= retired[0 .. retiredCount]; // threads that exited while recording
    return rows;
}

/// The address of each distinct frame in the executable itself, as addr2line reads it: relative to the load base of
/// a position-independent executable, absolute in a fixed one, and one byte back, on the call rather than the return.
/// A shared library's frames are left out: their offsets are relative to their own base.
version (linux) private size_t[const(void)* ] executableOffsets(const(void*[siteDepth + 2])[] rows)
{
    import core.sys.linux.dlfcn : Dl_info, dladdr;

    Dl_info self;
    if (dladdr(cast(void*)&register, &self) == 0 || self.dli_fbase is null)
        return null;
    const base = positionIndependent() ? cast(size_t) self.dli_fbase : 0;
    size_t[const(void)* ] offsets;
    foreach (ref frames; rows)
        foreach (frame; frames[0 .. siteDepth])
        {
            Dl_info info;
            if (frame is null || frame in offsets || dladdr(frame, &info) == 0 || info.dli_fbase !is self.dli_fbase)
                continue;
            offsets[frame] = cast(size_t) frame - base - 1;
        }
    return offsets;
}

/// The qualified function name at each address, from one addr2line run over the executable's symbols and DWARF.
/// That works whether or not the link exported dynamic symbols: DMD's does, LDC's does not, so backtrace_symbols
/// cannot name LDC frames. No Phobos: a std.process, std.file, std.conv or std.string reference here would make an
/// application's link take that Phobos member, and with it std.socket and std.net.curl (playbook S-9), because
/// archive members are chosen before link-time optimization drops this test-only code.
version (linux) private string[const(void)* ] symbolize(size_t[const(void)* ] offsets)
{
    import core.demangle : demangle;

    if (offsets.length == 0)
        return null;
    // Not /proc/self/exe: in the child, that names addr2line itself.
    const executable = executablePath();
    if (executable is null)
        return null;
    string[] arguments = ["addr2line", "-f", "-e", executable];
    const(void)*[] order;
    foreach (frame, offset; offsets)
    {
        order ~= frame;
        arguments ~= "0x" ~ hexadecimal(offset);
    }
    const output = runCapturingOutput(arguments);
    if (output is null)
        return null;
    string[const(void)* ] names;
    size_t line;
    size_t start;
    foreach (i; 0 .. output.length + 1) // two lines per address: the function, then file:line
    {
        if (i < output.length && output[i] != '\n')
            continue;
        const text = output[start .. i];
        start = i + 1;
        if (i == output.length && text.length == 0)
            break;
        if (line % 2 == 0 && line / 2 < order.length)
            names[order[line / 2]] = qualifiedName(demangle(stripWhite(text)).idup);
        ++line;
    }
    return names;
}

/// The running executable's path, from /proc/self/exe, or null.
version (linux) private string executablePath()
{
    import core.sys.posix.unistd : readlink;

    char[4096] buffer;
    const length = readlink("/proc/self/exe", buffer.ptr, buffer.length);
    return length <= 0 || length >= buffer.length ? null : buffer[0 .. length].idup;
}

/// Run `arguments` (the program found on PATH) with stdin and stderr on /dev/null and return what it wrote to stdout,
/// or null when it could not start or did not exit with status 0. posix_spawnp, not fork: the child runs no atfork
/// handler and no code of this process before exec.
version (linux) private const(char)[] runCapturingOutput(const string[] arguments)
{
    import core.stdc.errno : EINTR, errno;
    import core.sys.posix.fcntl : O_RDONLY, O_WRONLY;
    import core.sys.posix.spawn : posix_spawn_file_actions_addclose,
        posix_spawn_file_actions_adddup2, posix_spawn_file_actions_addopen,
        posix_spawn_file_actions_destroy, posix_spawn_file_actions_init, posix_spawn_file_actions_t, posix_spawnp;
    import core.sys.posix.sys.types : pid_t;
    import core.sys.posix.sys.wait : WEXITSTATUS, WIFEXITED, waitpid;
    import core.sys.posix.unistd : close, environ, pipe, read;

    const(char)*[] argv;
    foreach (argument; arguments)
        argv ~= (argument ~ '\0').ptr;
    argv ~= null;
    int[2] channel;
    if (pipe(channel) != 0)
        return null;
    posix_spawn_file_actions_t actions;
    posix_spawn_file_actions_init(&actions);
    posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0);
    posix_spawn_file_actions_adddup2(&actions, channel[1], 1);
    posix_spawn_file_actions_addopen(&actions, 2, "/dev/null", O_WRONLY, 0);
    posix_spawn_file_actions_addclose(&actions, channel[0]);
    posix_spawn_file_actions_addclose(&actions, channel[1]);
    pid_t child;
    const spawned = posix_spawnp(&child, argv[0], &actions, null, argv.ptr, environ);
    posix_spawn_file_actions_destroy(&actions);
    close(channel[1]);
    char[] output;
    if (spawned == 0)
    {
        char[4096] buffer;
        for (;;)
        {
            const got = read(channel[0], buffer.ptr, buffer.length);
            if (got > 0)
                output ~= buffer[0 .. got];
            else if (got == 0 || errno != EINTR)
                break;
        }
    }
    close(channel[0]);
    if (spawned != 0)
        return null;
    int status;
    while (waitpid(child, &status, 0) < 0)
        if (errno != EINTR)
            return null;
    return WIFEXITED(status) && WEXITSTATUS(status) == 0 ? (output is null ? "" : output) : null;
}

/// `text` without leading and trailing spaces, tabs and carriage returns.
private const(char)[] stripWhite(const(char)[] text) @safe pure nothrow @nogc
{
    while (text.length && (text[0] == ' ' || text[0] == '\t' || text[0] == '\r'))
        text = text[1 .. $];
    while (text.length && (text[$ - 1] == ' ' || text[$ - 1] == '\t' || text[$ - 1] == '\r'))
        text = text[0 .. $ - 1];
    return text;
}

/// The lowercase hexadecimal digits of `value`, as `to!string(value, 16)` but without std.conv.
private string hexadecimal(size_t value) @safe pure nothrow
{
    char[size_t.sizeof * 2] digits;
    size_t at = digits.length;
    do
    {
        digits[--at] = "0123456789abcdef"[value & 0xF];
        value >>= 4;
    }
    while (value != 0);
    return digits[at .. $].idup;
}

/// The decimal digits of `value`, without std.conv.
private string decimalDigits(size_t value) @safe pure nothrow
{
    char[20] digits;
    size_t at = digits.length;
    do
    {
        digits[--at] = cast(char)('0' + value % 10);
        value /= 10;
    }
    while (value != 0);
    return digits[at .. $].idup;
}

/// The qualified function name of a demangled symbol, without its attributes, return type and parameters: the first
/// top-level word whose text before its parameter list is qualified (`a.b.f(...)`), so a return type such as
/// `immutable(char)[]` is skipped.
private string qualifiedName(string symbol) @safe pure nothrow @nogc
{
    size_t start;
    int depth;
    foreach (i; 0 .. symbol.length + 1)
    {
        const c = i < symbol.length ? symbol[i] : ' ';
        if (c == '(')
            ++depth;
        else if (c == ')')
            --depth;
        else if (c == ' ' && depth == 0)
        {
            const name = functionPart(symbol[start .. i]);
            if (name.length)
                return name;
            start = i + 1;
        }
    }
    return symbol;
}

/// `word` up to its parameter list when that part is a qualified name, else null. A template's argument list
/// (`!(...)`, whose arguments may hold parentheses of their own, as `immutable(char)[]`) is part of the name.
private string functionPart(string word) @safe pure nothrow @nogc
{
    int templateDepth;
    foreach (i, c; word)
    {
        if (c == '(' && (templateDepth > 0 || (i > 0 && word[i - 1] == '!')))
            ++templateDepth;
        else if (c == ')' && templateDepth > 0)
            --templateDepth;
        else if (c == '(')
        {
            foreach (d; word[0 .. i])
                if (d == '.')
                    return word[0 .. i];
            return null;
        }
    }
    return null;
}

/// Whether the running executable is position-independent (ELF type ET_DYN rather than ET_EXEC).
version (linux) private bool positionIndependent()
{
    import core.sys.posix.fcntl : O_RDONLY, open;
    import core.sys.posix.unistd : close, read;

    ubyte[18] header;
    const file = open("/proc/self/exe", O_RDONLY);
    if (file < 0)
        return false;
    const got = read(file, header.ptr, header.length);
    close(file);
    return got == header.length && header[16] == 3;
}

private bool runtimeFrame(const(char)[] name) nothrow @nogc
{
    if (name == "??")
        return true; // unresolved
    foreach (prefix; [
        "core.", "object.", "rt.", "_d_", "gc_", "flint.arena.sys.gc.", "std.array.", "std.conv."
    ])
        if (name.length >= prefix.length && name[0 .. prefix.length] == prefix)
            return true;
    return name.length == 0;
}

private ptrdiff_t indexOf(const(char)[] text, char c) nothrow @nogc
{
    foreach (i, d; text)
        if (d == c)
            return i;
    return -1;
}

private string rightAligned(size_t value, size_t width = 6) @safe pure nothrow
{
    auto text = decimalDigits(value);
    while (text.length < width)
        text = " " ~ text;
    return text;
}

private void sortDescending(string[] lines)
{
    foreach (i; 1 .. lines.length)
        for (auto j = i; j > 0 && lines[j - 1] < lines[j]; --j)
        {
            auto swapped = lines[j];
            lines[j] = lines[j - 1];
            lines[j - 1] = swapped;
        }
}

@("call-site names drop attributes, return types and parameters")
@safe unittest
{
    assert(qualifiedName("nothrow void* flint.arena.sys.gc.counting.CountingGC.malloc(ulong, uint, const(TypeInfo))")
            == "flint.arena.sys.gc.counting.CountingGC.malloc");
    assert(qualifiedName(
            "immutable(char)[] flint.java.lang.String.format(immutable(char)[], Any[])") == "flint.java.lang.String.format");
    assert(qualifiedName("const(flint.http.MediaType)[] flint.web.f!(int).g(int)") == "flint.web.f!(int).g");
    assert(qualifiedName("_d_newarrayT") == "_d_newarrayT");
    // A template argument with parentheses of its own stays in the name.
    assert(qualifiedName("flint.engine.aot.any.Any flint.java.util.HashMap!(immutable(char)[], flint.engine.aot.any."
            ~ "Any).HashMap.store(immutable(char)[], flint.engine.aot.any.Any)")
            == "flint.java.util.HashMap!(immutable(char)[], flint.engine.aot.any.Any).HashMap.store");
    assert(qualifiedName("void flint.a.f!(const(int)*, g!(h(x)))(int)") == "flint.a.f!(const(int)*, g!(h(x)))");
}

@("site-report text helpers print and trim without std.conv or std.string")
@safe unittest
{
    assert(hexadecimal(0) == "0" && hexadecimal(0x1f) == "1f" && hexadecimal(size_t.max) == "ffffffffffffffff");
    assert(decimalDigits(0) == "0" && decimalDigits(1_234_567) == "1234567");
    assert(decimalDigits(size_t.max) == "18446744073709551615");
    assert(stripWhite(" \tname\r ") == "name" && stripWhite(" \r\t") == "" && stripWhite("a b") == "a b");
    assert(rightAligned(42) == "    42" && rightAligned(1_234_567, 3) == "1234567");
}

version (linux) @("addr2line runs through posix_spawnp: output on success, null for a failed or missing program")
unittest
{
    assert(runCapturingOutput(["printf", "one\\ntwo\\n"]) == "one\ntwo\n");
    assert(runCapturingOutput(["true"]) == "");
    assert(runCapturingOutput(["true"]) !is null);
    assert(runCapturingOutput(["false"]) is null);
    assert(runCapturingOutput(["flint-no-such-program-for-this-test"]) is null);
    // stderr goes to /dev/null, so a diagnostic cannot shift addr2line's two lines per address.
    assert(runCapturingOutput(["sh", "-c", "echo out; echo err >&2"]) == "out\n");
}

version (linux) @("the executable's path and ELF type come from /proc/self/exe")
unittest
{
    import core.sys.posix.unistd : access, X_OK;

    const path = executablePath();
    assert(path.length > 1 && path[0] == '/');
    assert(access((path ~ '\0').ptr, X_OK) == 0);
    cast(void) positionIndependent(); // ET_EXEC or ET_DYN: either is valid; the call must not fail or throw.
}
