/++
POSIX calls behind `flint.os.filechannel`: `open(2)` with explicit flags, `unlink(2)`, and the mapping calls (`mmap`,
`munmap`, `msync`, `mincore`, `madvise`). Paths are borrowed and copied into a NUL-terminated local buffer; nothing
here throws or allocates.
+/
module flint.os.sys.filechannel;

@safe:

version (linux)
    version = NativeChannels;
else version (OSX)
    version = NativeChannels;

version (NativeChannels)
{
    import core.stdc.errno : EINTR, EINVAL, ENAMETOOLONG, errno;
    import core.sys.posix.fcntl : O_APPEND, O_CLOEXEC, O_CREAT, O_DSYNC, O_EXCL, O_NOFOLLOW,
        O_RDONLY, O_RDWR, O_SYNC, O_TRUNC, O_WRONLY, open;
    import core.sys.posix.sys.mman : MAP_FAILED, MAP_PRIVATE, MAP_SHARED, MS_SYNC, PROT_READ,
        PROT_WRITE, mmap, msync, munmap;
    import core.sys.posix.sys.types : off_t;
    import core.sys.posix.unistd : _SC_PAGESIZE, sysconf, unlink;
    import flint.os.sys.files : NativeResult;

    version (linux)
        import core.sys.linux.sys.mman : MADV_WILLNEED, madvise, mincore;
    else version (OSX)
    {
        import core.sys.darwin.sys.mman : MADV_WILLNEED, madvise;

        private extern (C) int mincore(const(void)*, size_t, char*) nothrow @nogc;
    }

    // PATH_MAX counts the terminator on both supported POSIX targets.
    version (OSX)
        private enum nativePathCapacity = 1024;
    else
        private enum nativePathCapacity = 4096;

    /// Bits of `openWithFlags`'s `flags`, translated to `open(2)` flags here.
    package(flint.os) enum ChannelFlag : uint
    {
        read = 1,
        write = 2,
        append = 4,
        truncate = 8,
        create = 16,
        createNew = 32,
        noFollow = 64,
        sync = 128,
        dataSync = 256,
    }

    /// `open(2)` of `path` as given (no slash trimming; a directory opens for reading, as the JDK's
    /// `UnixChannelFactory` lets it), with `flags` (`ChannelFlag` bits) and the creation `mode`.
    package(flint.os) NativeResult openWithFlags(scope const(char)[] path, uint flags, int mode) nothrow @nogc
    {
        char[nativePathCapacity] native = void;
        const length = terminate(path, native);
        if (length.error != 0)
            return length;
        return openTerminated(native[0 .. cast(size_t) length.value + 1], nativeFlags(flags), mode);
    }

    /// The `open(2)` flags for `ChannelFlag` bits, with `O_CLOEXEC`.
    package(flint.os) int nativeFlags(uint flags) pure nothrow @nogc
    {
        const read = (flags & ChannelFlag.read) != 0;
        const write = (flags & ChannelFlag.write) != 0;
        int native = read && write ? O_RDWR : write ? O_WRONLY : O_RDONLY;
        if (write)
        {
            if (flags & ChannelFlag.truncate)
                native |= O_TRUNC;
            if (flags & ChannelFlag.append)
                native |= O_APPEND;
            if (flags & ChannelFlag.createNew)
                native |= O_CREAT | O_EXCL;
            else if (flags & ChannelFlag.create)
                native |= O_CREAT;
        }
        if (flags & ChannelFlag.noFollow)
            native |= O_NOFOLLOW;
        if (flags & ChannelFlag.dataSync)
            native |= O_DSYNC;
        if (flags & ChannelFlag.sync)
            native |= O_SYNC;
        return native | O_CLOEXEC;
    }

    /// `unlink(2)` of `path`.
    package(flint.os) NativeResult unlinkPath(scope const(char)[] path) nothrow @nogc
    {
        char[nativePathCapacity] native = void;
        const length = terminate(path, native);
        if (length.error != 0)
            return length;
        return unlinkTerminated(native[0 .. cast(size_t) length.value + 1]);
    }

    // Copy `path` into `native` with a NUL after it; `value` is the path's length. A NUL inside the path is EINVAL,
    // one too long for PATH_MAX ENAMETOOLONG.
    private NativeResult terminate(scope const(char)[] path, ref char[nativePathCapacity] native) pure nothrow @nogc
    {
        if (path.length >= nativePathCapacity)
            return NativeResult(-1, ENAMETOOLONG);
        foreach (i, c; path)
        {
            if (c == '\0')
                return NativeResult(-1, EINVAL);
            native[i] = c;
        }
        native[path.length] = '\0';
        return NativeResult(cast(long) path.length);
    }

    // SAFETY: The slice ends in NUL (checked); open reads it synchronously and keeps no reference.
    private NativeResult openTerminated(scope const(char)[] path, int flags, int mode) @trusted nothrow @nogc
    {
        if (path.length == 0 || path[$ - 1] != '\0')
            return NativeResult(-1, EINVAL);
        int descriptor;
        do
            descriptor = open(path.ptr, flags, mode);
        while (descriptor < 0 && errno == EINTR);
        return descriptor < 0 ? NativeResult(-1, errno) : NativeResult(descriptor);
    }

    // SAFETY: The slice ends in NUL (checked); unlink reads it synchronously and keeps no reference.
    private NativeResult unlinkTerminated(scope const(char)[] path) @trusted nothrow @nogc
    {
        if (path.length == 0 || path[$ - 1] != '\0')
            return NativeResult(-1, EINVAL);
        return unlink(path.ptr) < 0 ? NativeResult(-1, errno) : NativeResult(0);
    }

    /// The size of a virtual-memory page (the JDK's `allocationGranularity` on POSIX).
    // SAFETY: sysconf reads a system constant and touches no caller memory.
    package(flint.os) size_t systemPageSize() @trusted nothrow @nogc
    {
        const size = sysconf(_SC_PAGESIZE);
        return size > 0 ? cast(size_t) size : 4096;
    }

    /++
    `mmap(2)` of `length` bytes of `descriptor` from the page-aligned `offset`: `protection` 0 maps read-only and
    shared, 1 read-write and shared, 2 read-write and private (copy on write). On success `region` is the whole
    mapping.
    +/
    // SAFETY: A successful mmap maps exactly `length` bytes at the returned address, accessible until munmap; the
    // slice covers exactly that range. A read-only mapping is typed writable, but a write to it faults (SIGSEGV)
    // without touching any other memory, as a null dereference does; flint.os.filechannel's callers give it only to
    // read-only buffers. The descriptor may be closed afterwards: the mapping keeps the file.
    package(flint.os) NativeResult mapDescriptor(int descriptor, int protection, long offset,
            size_t length, out ubyte[] region) @trusted nothrow @nogc
    {
        if (length == 0 || offset < 0 || protection < 0 || protection > 2)
            return NativeResult(-1, EINVAL);
        const prot = protection == 0 ? PROT_READ : PROT_READ | PROT_WRITE;
        const flags = protection == 2 ? MAP_PRIVATE : MAP_SHARED;
        void* address = mmap(null, length, prot, flags, descriptor, cast(off_t) offset);
        if (address == MAP_FAILED)
            return NativeResult(-1, errno);
        region = (cast(ubyte*) address)[0 .. length];
        return NativeResult(0);
    }

    // SAFETY: `region` is a whole mapping mapDescriptor returned. The only caller is MappedRegion's destructor, which
    // the collector runs once nothing refers to the region object; flint.os.filechannel requires every holder of the
    // bytes to hold that object, or to pin it, which stops the unmapping. The caller drops the slice afterwards.
    package(flint.os) void unmapRegion(scope ubyte[] region) @trusted nothrow @nogc
    {
        if (region.length != 0)
            munmap(region.ptr, region.length);
    }

    // SAFETY: `pages` is a live, page-aligned part of a mapping (callers align it); msync only writes the pages
    // back to the file and keeps no reference.
    package(flint.os) NativeResult syncPages(scope ubyte[] pages) @trusted nothrow @nogc
    {
        if (pages.length == 0)
            return NativeResult(0);
        return msync(pages.ptr, pages.length, MS_SYNC) < 0 ? NativeResult(-1, errno) : NativeResult(0);
    }

    // SAFETY: `pages` is a live, page-aligned part of a mapping; madvise only hints the kernel about the range.
    package(flint.os) NativeResult adviseWillNeed(scope ubyte[] pages) @trusted nothrow @nogc
    {
        if (pages.length == 0)
            return NativeResult(0);
        return madvise(pages.ptr, pages.length, MADV_WILLNEED) < 0 ? NativeResult(-1, errno) : NativeResult(0);
    }

    /// `mincore(2)` over `pages` (live, page-aligned), in chunks: `value` is 1 when every page is resident, else 0.
    package(flint.os) NativeResult pagesResident(scope ubyte[] pages, size_t pageSize) nothrow @nogc
    {
        enum chunkPages = 1024;
        ubyte[chunkPages] vector = void;
        size_t at;
        while (at < pages.length)
        {
            size_t span = pages.length - at;
            if (span > chunkPages * pageSize)
                span = chunkPages * pageSize;
            const count = (span + pageSize - 1) / pageSize;
            const queried = residency(pages[at .. at + span], vector[0 .. count]);
            if (queried.error != 0)
                return queried;
            foreach (state; vector[0 .. count])
                if ((state & 1) == 0)
                    return NativeResult(0);
            at += span;
        }
        return NativeResult(1);
    }

    version (unittest)
    {
        // SAFETY: test helper; both paths are copied into local NUL-terminated buffers that symlink only reads.
        package(flint.os) int makeTestLink(scope const(char)[] target, scope const(char)[] link) @trusted nothrow @nogc
        {
            import core.sys.posix.unistd : symlink;

            char[nativePathCapacity] nativeTarget = void, nativeLink = void;
            if (terminate(target, nativeTarget).error != 0 || terminate(link, nativeLink).error != 0)
                return -1;
            return symlink(nativeTarget.ptr, nativeLink.ptr);
        }
    }

    // SAFETY: `pages` is a live, page-aligned part of a mapping and `vector` holds one byte per page of it (the
    // caller sizes it); mincore writes only those bytes and keeps no reference.
    private NativeResult residency(scope ubyte[] pages, scope ubyte[] vector) @trusted nothrow @nogc
    {
        version (OSX)
            const result = mincore(pages.ptr, pages.length, cast(char*) vector.ptr);
        else
            const result = mincore(pages.ptr, pages.length, vector.ptr);
        return result < 0 ? NativeResult(-1, errno) : NativeResult(0);
    }
}
