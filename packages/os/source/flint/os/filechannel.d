/++
The file-channel engine: opening a path with the JDK's `StandardOpenOption` semantics and mapping a file into memory,
for `java.nio.channels.FileChannel.open` and `map` (`sun.nio.fs.UnixChannelFactory`, `sun.nio.ch.FileChannelImpl`,
`java.nio.MappedMemoryUtils`). `flint:java-nio-channels-file` is the facade (engine bindings `os.filechannel.*`,
docs/spring/phase2/jdk-engines.md). Descriptors it returns are read, written and closed with `flint.os.file`.

Every call but `mapFile` is `nothrow @nogc` and reports failure as the platform error number, which `flint.os.file`'s
`fileErrorText` turns into the JDK's message text.
+/
module flint.os.filechannel;

import flint.os.file : FileOutcome;

@safe:

version (linux)
    version = NativeChannels;
else version (OSX)
    version = NativeChannels;

version (NativeChannels) import flint.os.sys.filechannel : ChannelFlag, adviseWillNeed,
    mapDescriptor, openWithFlags, pagesResident, syncPages, systemPageSize, unlinkPath, unmapRegion;

/// How `openChannel` opens a file: the JDK's `UnixChannelFactory.Flags`, after its defaults and checks.
struct ChannelOptions
{
    /// Open for reading.
    bool read;
    /// Open for writing.
    bool write;
    /// Write at the end of the file.
    bool append;
    /// Truncate an existing file to length 0 (writing only).
    bool truncateExisting;
    /// Create the file when it doesn't exist (writing only).
    bool create;
    /// Create the file, failing when it exists (writing only; wins over `create`).
    bool createNew;
    /// Don't follow a symbolic link in the last name.
    bool noFollowLinks;
    /// Remove the name once the file is open.
    bool deleteOnClose;
    /// Synchronous content and metadata writes.
    bool sync;
    /// Synchronous content writes.
    bool dataSync;
}

/// Why opening or mapping failed, for the JDK's exception choice (`UnixException.translateToIOException`).
enum ChannelFailure : ubyte
{
    /// Any other error: `FileSystemException` with the system's reason.
    other,
    /// EACCES: `AccessDeniedException`.
    accessDenied,
    /// ENOENT: `NoSuchFileException`.
    notFound,
    /// EEXIST: `FileAlreadyExistsException`.
    alreadyExists,
    /// ELOOP: too many symbolic links, or a link refused by `noFollowLinks`.
    loop,
    /// ENOMEM: no address space for a mapping (`OutOfMemoryError("Map failed")`).
    noMemory,
}

/// The kind of failure an error number is.
ChannelFailure channelFailure(int error) pure nothrow @nogc
{
    import core.stdc.errno : EACCES, EEXIST, ELOOP, ENOENT, ENOMEM;

    switch (error)
    {
    case EACCES:
        return ChannelFailure.accessDenied;
    case ENOENT:
        return ChannelFailure.notFound;
    case EEXIST:
        return ChannelFailure.alreadyExists;
    case ELOOP:
        return ChannelFailure.loop;
    case ENOMEM:
        return ChannelFailure.noMemory;
    default:
        return ChannelFailure.other;
    }
}

/++
Open `path` (UTF-8, used as given) as `UnixChannelFactory.open` does: read-write, write-only or read-only; for
writing, `truncateExisting`, `append`, `createNew` (a last name of "." fails with EEXIST, and Linux's EISDIR for an
existing directory is EEXIST too) or `create`; `noFollowLinks` (or `deleteOnClose` without `createNew`) refuses a
symbolic link; `dataSync`, `sync`; new files get `mode` less the umask. With `deleteOnClose` the name is removed once
the file is open, ignoring failure. `value` is the new descriptor, closed with `flint.os.file.closeFile`.
+/
FileOutcome openChannel(scope const(char)[] path, ChannelOptions options, int mode) nothrow @nogc
{
    version (NativeChannels)
    {
        import core.stdc.errno : EEXIST, EISDIR;

        const flags = channelFlags(options);
        if (options.write && options.createNew && path.length != 0 && path[$ - 1] == '.'
                && (path.length == 1 || path[$ - 2] == '/'))
            return FileOutcome(-1, EEXIST);
        auto opened = openWithFlags(path, flags, mode);
        if (opened.error == EISDIR && options.write && options.createNew)
            opened.error = EEXIST;
        if (opened.error != 0)
            return FileOutcome(-1, opened.error);
        if (options.deleteOnClose)
            cast(void) unlinkPath(path);
        return FileOutcome(opened.value);
    }
    else
        return unsupported();
}

version (NativeChannels)
{
    // The ChannelFlag bits for `options`; links are refused under `noFollowLinks`, or `deleteOnClose` without
    // `createNew`.
    private uint channelFlags(ChannelOptions options) pure nothrow @nogc
    {
        static immutable uint[ChannelOptions.tupleof.length] bits = [
            ChannelFlag.read, ChannelFlag.write, ChannelFlag.append, ChannelFlag.truncate,
            ChannelFlag.create, ChannelFlag.createNew, 0, 0, ChannelFlag.sync, ChannelFlag.dataSync,
        ];
        uint flags;
        foreach (i, set; options.tupleof)
            if (set)
                flags |= bits[i];
        if (!options.createNew && (options.noFollowLinks || options.deleteOnClose))
            flags |= ChannelFlag.noFollow;
        return flags;
    }
}

/// Remove the name `path` (`unlink`).
FileOutcome removeFile(scope const(char)[] path) nothrow @nogc
{
    version (NativeChannels)
    {
        const removed = unlinkPath(path);
        return FileOutcome(removed.value, removed.error);
    }
    else
        return unsupported();
}

/// Set the file's length to `length` (`ftruncate`), extending it with zeros or cutting it; the position is kept.
FileOutcome resizeFile(int descriptor, long length) nothrow @nogc
{
    version (NativeChannels)
    {
        import flint.os.sys.files : truncateDescriptor;

        const resized = truncateDescriptor(descriptor, length);
        return FileOutcome(resized.value, resized.error);
    }
    else
        return unsupported();
}

/// The size of a virtual-memory page: mappings start at a multiple of it.
size_t mappingGranularity() nothrow @nogc
{
    version (NativeChannels)
        return systemPageSize();
    else
        return 4096;
}

/// How `mapFile` maps: the JDK's `MAP_RO`, `MAP_RW` and `MAP_PV`.
enum MapProtection : ubyte
{
    /// Read only, sharing the file's pages.
    readOnly,
    /// Read and write, writes going to the file.
    readWrite,
    /// Read and write, writes private to the mapping (copy on write).
    copyOnWrite,
}

/++
A mapping of a file region (the JDK's `FileChannelImpl.Unmapper`): `bytes` from a page boundary, released when the
collector finalizes this object.

Lifetime contract: `bytes` stays valid while this object is reachable. Whoever keeps the slice (or a slice of it)
must keep a reference to this object as well, or call `pin`, after which the mapping is never released.
+/
final class MappedRegion
{
    private ubyte[] whole_;
    private size_t pageSize_;
    private bool pinned_;
    private ubyte touched_;

    private this(ubyte[] whole, size_t pageSize) pure nothrow @nogc
    {
        whole_ = whole;
        pageSize_ = pageSize;
    }

    /// The whole mapping, from the page boundary at or before the mapped position.
    ubyte[] bytes() pure nothrow @nogc
    {
        return whole_;
    }

    /// Keep the mapping until the process ends: a view of `bytes` escapes without a reference to this object.
    void pin() pure nothrow @nogc
    {
        pinned_ = true;
    }

    /// Write `bytes[offset .. offset + length]` back to the file (`msync`, MS_SYNC), from the page holding `offset`.
    FileOutcome sync(size_t offset, size_t length) nothrow @nogc
    {
        version (NativeChannels)
        {
            const pages = pageRange(offset, length);
            const synced = syncPages(whole_[pages.start .. pages.end]);
            return FileOutcome(synced.value, synced.error);
        }
        else
            return unsupported();
    }

    /// Whether every page of `bytes[offset .. offset + length]` is resident (`mincore`): `value` 1 or 0.
    FileOutcome resident(size_t offset, size_t length) nothrow @nogc
    {
        version (NativeChannels)
        {
            const pages = pageRange(offset, length);
            const result = pagesResident(whole_[pages.start .. pages.end], pageSize_);
            return FileOutcome(result.value, result.error);
        }
        else
            return unsupported();
    }

    /// Bring `bytes[offset .. offset + length]` into memory: `madvise(MADV_WILLNEED)`, then read a byte of each
    /// page, as `MappedMemoryUtils.load` does.
    FileOutcome load(size_t offset, size_t length) nothrow @nogc
    {
        version (NativeChannels)
        {
            const pages = pageRange(offset, length);
            const advised = adviseWillNeed(whole_[pages.start .. pages.end]);
            if (advised.error != 0)
                return FileOutcome(-1, advised.error);
            ubyte sum;
            for (size_t at = pages.start; at < pages.end; at += pageSize_)
                sum ^= whole_[at];
            touched_ = sum;
            return FileOutcome(0);
        }
        else
            return unsupported();
    }

    private static struct Pages
    {
        size_t start, end;
    }

    // The page-aligned range covering `[offset, offset + length)`, inside the mapping.
    private Pages pageRange(size_t offset, size_t length) const pure nothrow @nogc
    {
        if (offset > whole_.length)
            offset = whole_.length;
        if (length > whole_.length - offset)
            length = whole_.length - offset;
        return Pages(offset - offset % pageSize_, offset + length);
    }

    ~this() nothrow @nogc
    {
        release();
    }

    // Unmap, unless pinned, and forget the bytes: only the destructor (and this module's tests) call it.
    private void release() scope nothrow @nogc
    {
        version (NativeChannels)
            if (!pinned_)
                unmapRegion(whole_);
        whole_ = null;
    }
}

/++
Map `length` bytes of the file `fd` from offset `position` in `mode` (`FileChannelImpl.mapInternal` after its checks): the
mapping starts at the page boundary at or before `position`, so the bytes at `position` begin at
`position % mappingGranularity()` in `region.bytes`. `length` must be positive. The descriptor may be closed
afterwards.
+/
FileOutcome mapFile(int fd, MapProtection mode, long position, size_t length, out MappedRegion region) nothrow
{
    version (NativeChannels)
    {
        import core.stdc.errno : EINVAL;

        if (length == 0 || position < 0)
            return FileOutcome(-1, EINVAL);
        const pageSize = systemPageSize();
        const pagePosition = cast(size_t)(position % pageSize);
        ubyte[] whole;
        const mapped = mapDescriptor(fd, mode, position - pagePosition, length + pagePosition, whole);
        if (mapped.error != 0)
            return FileOutcome(-1, mapped.error);
        region = new MappedRegion(whole, pageSize);
        return FileOutcome(cast(long) pagePosition);
    }
    else
        return unsupported();
}

version (NativeChannels)
{
}
else
{
    private FileOutcome unsupported() nothrow @nogc
    {
        import core.stdc.errno : ENOSYS;

        return FileOutcome(-1, ENOSYS);
    }
}

version (NativeChannels) version (unittest)
{
    private struct TempPath
    {
        char[64] storage;
        size_t length;

        const(char)[] path() const return
        {
            return storage[0 .. length];
        }
    }

    // A path under /tmp unique to this process and test tag.
    private TempPath tempPath(string tag) nothrow @nogc
    {
        import core.sys.posix.unistd : getpid;

        TempPath temp;
        enum prefix = "/tmp/flint-os-filechannel-";
        temp.storage[0 .. prefix.length] = prefix;
        size_t at = prefix.length;
        temp.storage[at .. at + tag.length] = tag;
        at += tag.length;
        temp.storage[at++] = '-';
        char[12] digits;
        size_t n = digits.length;
        uint pid = cast(uint) getpid();
        do
        {
            digits[--n] = cast(char)('0' + pid % 10);
            pid /= 10;
        }
        while (pid != 0);
        foreach (c; digits[n .. $])
            temp.storage[at++] = c;
        temp.length = at;
        return temp;
    }
}

version (NativeChannels) @("openChannel follows the JDK's create, createNew, truncate and deleteOnClose rules")
unittest
{
    import core.stdc.errno : EEXIST, ENOENT;
    import flint.os.file : closeFile, fileLength, readFile, writeFile;

    const temp = tempPath("open");
    cast(void) removeFile(temp.path);
    scope (exit)
        cast(void) removeFile(temp.path);

    // Reading a missing file: ENOENT. Writing without create: ENOENT.
    auto missing = openChannel(temp.path, ChannelOptions(true), octal666);
    assert(missing.failed && channelFailure(missing.error) == ChannelFailure.notFound);
    missing = openChannel(temp.path, ChannelOptions(false, true), octal666);
    assert(missing.error == ENOENT);

    // createNew makes it, a second createNew fails with EEXIST.
    ChannelOptions fresh = {write: true, createNew: true};
    auto made = openChannel(temp.path, fresh, octal666);
    assert(!made.failed);
    immutable ubyte[4] data = [1, 2, 3, 4];
    assert(writeFile(cast(int) made.value, data[]).value == 4);
    assert(!closeFile(cast(int) made.value).failed);
    const again = openChannel(temp.path, fresh, octal666);
    assert(again.error == EEXIST && channelFailure(again.error) == ChannelFailure.alreadyExists);

    // "." with createNew is EEXIST before any call.
    assert(openChannel(".", fresh, octal666).error == EEXIST);
    assert(openChannel("/tmp/.", fresh, octal666).error == EEXIST);

    // truncateExisting empties it; without write it is ignored.
    ChannelOptions readOnly = {read: true, truncateExisting: true};
    auto reopened = openChannel(temp.path, readOnly, octal666);
    assert(!reopened.failed && fileLength(cast(int) reopened.value).value == 4);
    ubyte[8] buffer;
    assert(readFile(cast(int) reopened.value, buffer[]).value == 4 && buffer[0 .. 4] == data[]);
    assert(!closeFile(cast(int) reopened.value).failed);
    ChannelOptions truncating = {write: true, truncateExisting: true};
    reopened = openChannel(temp.path, truncating, octal666);
    assert(!reopened.failed && fileLength(cast(int) reopened.value).value == 0);
    assert(!closeFile(cast(int) reopened.value).failed);

    // deleteOnClose removes the name once open; the descriptor still works.
    ChannelOptions deleting = {read: true, write: true, deleteOnClose: true};
    const doomed = openChannel(temp.path, deleting, octal666);
    assert(!doomed.failed);
    assert(openChannel(temp.path, ChannelOptions(true), octal666).error == ENOENT);
    assert(writeFile(cast(int) doomed.value, data[]).value == 4);
    assert(!closeFile(cast(int) doomed.value).failed);

    // A NUL in the path is refused before the call; an over-long path is ENAMETOOLONG.
    assert(openChannel("a\0b", ChannelOptions(true), octal666).failed);
    char[5000] longPath = 'x';
    assert(openChannel(longPath[], ChannelOptions(true), octal666).failed);
}

version (NativeChannels) @("noFollowLinks refuses a symbolic link with ELOOP")
unittest
{
    import core.stdc.errno : ELOOP;
    import flint.os.file : closeFile;
    import flint.os.sys.filechannel : makeTestLink;

    const target = tempPath("target");
    const link = tempPath("link");
    cast(void) removeFile(target.path);
    cast(void) removeFile(link.path);
    scope (exit)
    {
        cast(void) removeFile(link.path);
        cast(void) removeFile(target.path);
    }
    ChannelOptions create = {write: true, create: true};
    const made = openChannel(target.path, create, octal666);
    assert(!made.failed);
    assert(!closeFile(cast(int) made.value).failed);
    assert(makeTestLink(target.path, link.path) == 0);
    const followed = openChannel(link.path, ChannelOptions(true), octal666);
    assert(!followed.failed);
    assert(!closeFile(cast(int) followed.value).failed);
    ChannelOptions noFollow = {read: true, noFollowLinks: true};
    const refused = openChannel(link.path, noFollow, octal666);
    assert(refused.error == ELOOP && channelFailure(refused.error) == ChannelFailure.loop);
}

version (NativeChannels) @("a mapping reads and writes the file, syncs, loads, and is released or pinned")
unittest
{
    import core.memory : GC;
    import flint.os.file : closeFile, readFileAt, setFileLength, writeFileAt;

    const temp = tempPath("map");
    cast(void) removeFile(temp.path);
    scope (exit)
        cast(void) removeFile(temp.path);
    ChannelOptions rw = {read: true, write: true, create: true};
    const opened = openChannel(temp.path, rw, octal666);
    assert(!opened.failed);
    const fd = cast(int) opened.value;
    scope (exit)
        cast(void) closeFile(fd);
    const page = mappingGranularity();
    assert(page >= 4096 && (page & (page - 1)) == 0);
    assert(!setFileLength(fd, page + 100).failed);
    immutable ubyte[3] abc = ['a', 'b', 'c'];
    assert(writeFileAt(fd, abc[], page + 10).value == 3);

    // A mapping at an unaligned position starts at its page; the offset into `bytes` is the page position.
    MappedRegion region;
    const mapped = mapFile(fd, MapProtection.readWrite, page + 10, 50, region);
    assert(!mapped.failed && mapped.value == 10 && region.bytes.length == 60);
    assert(region.bytes[10 .. 13] == abc[]);
    region.bytes[13] = 'd';
    assert(!region.sync(13, 1).failed);
    ubyte[1] back;
    assert(readFileAt(fd, back[], page + 13).value == 1 && back[0] == 'd');
    assert(!region.load(0, 60).failed);
    const loaded = region.resident(0, 60);
    assert(!loaded.failed && loaded.value == 1);

    // Copy on write never reaches the file; read-only reads it.
    MappedRegion privateCopy;
    assert(!mapFile(fd, MapProtection.copyOnWrite, 0, page + 100, privateCopy).failed);
    privateCopy.bytes[page + 10] = 'z';
    assert(readFileAt(fd, back[], page + 10).value == 1 && back[0] == 'a');
    MappedRegion readOnly;
    assert(!mapFile(fd, MapProtection.readOnly, page, 20, readOnly).failed);
    assert(cast(const(char)[]) readOnly.bytes[10 .. 14] == "abcd");

    // Negative cases: no length, a negative position, a bad descriptor.
    MappedRegion none;
    assert(mapFile(fd, MapProtection.readOnly, 0, 0, none).failed && none is null);
    assert(mapFile(fd, MapProtection.readOnly, -1, 10, none).failed && none is null);
    assert(mapFile(-1, MapProtection.readOnly, 0, 10, none).failed && none is null);

    // A pinned region survives collection; unreferenced ones are unmapped by their destructor.
    readOnly.pin();
    auto kept = readOnly.bytes;
    readOnly.release();
    assert(kept[10] == 'a' && readOnly.bytes is null);
    privateCopy.release();
    assert(privateCopy.bytes is null);
    region = null;
    GC.collect();
}

version (NativeChannels) version (unittest) private enum int octal666 = 6 * 64 + 6 * 8 + 6;
