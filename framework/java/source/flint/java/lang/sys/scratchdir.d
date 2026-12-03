// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/// The working-directory primitives of `flint.java.internal.oraclesandbox`: a fresh private directory under /tmp,
/// entered with chdir and left with fchdir, then removed with everything a replay created in it.
module flint.java.lang.sys.scratchdir;

@safe:

/// A private directory entered by `enterScratch`, and the working directory it replaced.
package(flint) struct Scratch
{
    /// An open descriptor of the replaced working directory, -1 when none is held.
    int previous = -1;
    /// The NUL-terminated path of the private directory.
    char[32] path = 0;
}

private enum pattern = "/tmp/flint-oracle-XXXXXX";

// glibc symbols druntime does not declare for Linux.
private extern (C) @system nothrow @nogc int fchdir(int);
private extern (C) @system nothrow @nogc int unlinkat(int, const scope char*, int);
private extern (C) @system nothrow @nogc int openat(int, const scope char*, int, ...);
private extern (C) @system nothrow @nogc void* fdopendir(int);
private enum atRemoveDir = 0x200;

// SAFETY: mkdtemp, chdir and rmdir only touch `s.path`, a NUL-terminated template in `s`'s fixed buffer; the
// descriptor `open` returns is owned by `s` (closed by leaveScratch, or here when chdir fails).
package(flint) @trusted bool enterScratch(ref Scratch s) nothrow @nogc
{
    import core.sys.posix.fcntl : O_CLOEXEC, O_DIRECTORY, O_RDONLY, open;
    import core.sys.posix.stdlib : mkdtemp;
    import core.sys.posix.unistd : chdir, close, rmdir;

    s.path[0 .. pattern.length] = pattern;
    s.path[pattern.length] = '\0';
    if (mkdtemp(s.path.ptr) is null)
        return false;
    s.previous = open(".", O_RDONLY | O_DIRECTORY | O_CLOEXEC);
    if (s.previous >= 0 && chdir(s.path.ptr) == 0)
        return true;
    if (s.previous >= 0)
        close(s.previous);
    s.previous = -1;
    rmdir(s.path.ptr);
    return false;
}

// SAFETY: fdopendir owns a dup of `dir` until closedir; d_name is NUL-terminated and read before the next readdir;
// subdirectories open relative to `dir` with O_NOFOLLOW (the walk never leaves the tree) and are closed here.
private @trusted void removeEntries(int dir) nothrow @nogc
{
    import core.sys.posix.dirent : DIR, closedir, readdir;
    import core.sys.posix.fcntl : O_CLOEXEC, O_DIRECTORY, O_NOFOLLOW, O_RDONLY;
    import core.sys.posix.unistd : close, dup;

    const copy = dup(dir);
    if (copy < 0)
        return;
    auto stream = cast(DIR*) fdopendir(copy);
    if (stream is null)
    {
        close(copy);
        return;
    }
    for (auto entry = readdir(stream); entry !is null; entry = readdir(stream))
    {
        const name = entry.d_name.ptr;
        if (name[0] == '.' && (name[1] == '\0' || (name[1] == '.' && name[2] == '\0')))
            continue;
        if (unlinkat(dir, name, 0) == 0)
            continue;
        const sub = openat(dir, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
        if (sub >= 0)
        {
            removeEntries(sub);
            close(sub);
        }
        // a subdirectory that can't be emptied stays, and so does the scratch directory that holds it
        if (unlinkat(dir, name, atRemoveDir) != 0)
            continue;
    }
    closedir(stream);
}

// SAFETY: `s.previous` is enterScratch's descriptor, closed exactly once here (then -1); `s.path` is NUL-terminated
// in `s`'s buffer, opened with O_NOFOLLOW, emptied through its own descriptor and then removed.
package(flint) @trusted void leaveScratch(ref Scratch s) nothrow @nogc
{
    import core.sys.posix.fcntl : O_CLOEXEC, O_DIRECTORY, O_NOFOLLOW, O_RDONLY, open;
    import core.sys.posix.unistd : close, rmdir;

    if (s.previous < 0)
        return;
    const restored = fchdir(s.previous) == 0;
    assert(restored, "the oracle sandbox could not return to the previous working directory");
    close(s.previous);
    s.previous = -1;
    const dir = open(s.path.ptr, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (dir >= 0)
    {
        removeEntries(dir);
        close(dir);
    }
    rmdir(s.path.ptr);
}

// SAFETY: every buffer passed to libc is a string literal or `s.path`; each result is checked.
@trusted unittest
{
    import core.stdc.stdio : fclose, fopen;
    import core.sys.posix.sys.stat : mkdir;
    import core.sys.posix.unistd : F_OK, access;

    Scratch s;
    assert(enterScratch(s));
    auto f = fopen("abc", "w");
    assert(f !is null);
    fclose(f);
    assert(mkdir("sub", 493) == 0); // 0755
    f = fopen("sub/inner", "w");
    assert(f !is null);
    fclose(f);
    leaveScratch(s);
    assert(s.previous == -1);
    assert(access("abc", F_OK) != 0); // nothing reached the directory the test runs from
    assert(access(s.path.ptr, F_OK) != 0); // the private directory and its tree are gone
    leaveScratch(s); // leaving again, or without entering, does nothing
    Scratch never;
    leaveScratch(never);
}
