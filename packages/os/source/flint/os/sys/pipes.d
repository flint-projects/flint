/// The descriptor-flag change behind `flint.os.pipe.setBlocking`.
module flint.os.sys.pipes;

@safe:

version (Posix)
{
    /// Set or clear O_NONBLOCK on `fd`. 0, or the error number.
    // SAFETY: fcntl reads and writes only the integer flags of the caller's own descriptor.
    @trusted package(flint.os) int setDescriptorBlocking(int fd, bool blocking) nothrow @nogc
    {
        import core.stdc.errno : errno;
        import core.sys.posix.fcntl : F_GETFL, F_SETFL, O_NONBLOCK, fcntl;

        const flags = fcntl(fd, F_GETFL);
        if (flags < 0)
            return errno;
        const wanted = blocking ? flags & ~O_NONBLOCK : flags | O_NONBLOCK;
        if (wanted != flags && fcntl(fd, F_SETFL, wanted) < 0)
            return errno;
        return 0;
    }
}
