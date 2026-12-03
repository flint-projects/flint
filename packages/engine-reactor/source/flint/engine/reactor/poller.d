/++
A standalone readiness poller over the reactor's backend (epoll on Linux, kqueue on macOS) for `java.nio`'s
`Selector`: descriptors registered with a token and read/write interest, a blocking wait with a timeout, and a
doorbell that ends a wait from another thread (`Selector.wakeup`). It runs no loop and no task; the caller's thread
waits in `wait`.
+/
module flint.engine.reactor.poller;

import flint.arena : Error, Result, Status;

@safe:

version (Posix)
{
    import flint.engine.reactor.sys.doorbell : closeDoorbell, Doorbell, drainDoorbell, openDoorbell, ringDoorbell;
    import flint.engine.reactor.sys.readiness : destroyReadiness, openReadiness, poll, Readiness,
        ReadyEvent, setNativeInterest;
    import flint.engine.reactor.types : NativeInterest;

    /// One descriptor's readiness from `Poller.wait`.
    struct PollEvent
    {
        /// The token it was registered with.
        ulong token;
        /// Readable (or at end of file, or failed).
        bool readable;
        /// Writable (or failed).
        bool writable;
    }

    /// A readiness poller; see the module comment. `close` (or the collector, through the destructor) releases it.
    final class Poller
    {
        private Readiness readiness_;
        private Doorbell bell_;

        private this() pure nothrow @nogc
        {
        }

        /// Open a poller with its doorbell.
        static Result!Poller open() nothrow
        {
            auto poller = new Poller;
            auto opened = openReadiness();
            if (!opened.ok)
                return Result!Poller(null, opened.error);
            poller.readiness_ = opened.value;
            if (!openDoorbell(poller.bell_))
            {
                destroyReadiness(poller.readiness_);
                return Result!Poller(null, Error(Status.resourceExhausted, "could not open a doorbell"));
            }
            const added = setNativeInterest(poller.readiness_, poller.bell_.reader, doorbellToken,
                    NativeInterest.none, NativeInterest.read);
            if (added != Status.ok)
            {
                closeDoorbell(poller.bell_);
                destroyReadiness(poller.readiness_);
                return Result!Poller(null, Error(added, "could not watch the doorbell"));
            }
            return Result!Poller(poller);
        }

        /// Whether the poller is open.
        bool isOpen() const pure nothrow @nogc
        {
            return readiness_.valid;
        }

        /++
        Change `fd`'s interest from `previous` to `desired` (both read/write flags); none removes it. `token` (not
        `ulong.max`) comes back in `wait`'s events. A descriptor closed meanwhile is removed without error.
        +/
        Status watch(int fd, ulong token, bool previousRead, bool previousWrite, bool read, bool write) nothrow @nogc
        {
            if (!readiness_.valid)
                return Status.invalidArgument;
            if (token == doorbellToken)
                return Status.invalidArgument;
            return setNativeInterest(readiness_, fd, token, interest(previousRead, previousWrite),
                    interest(read, write));
        }

        /++
        Wait at most `timeoutMillis` (negative: without limit, 0: no wait) for readiness, a `wakeup` or a signal,
        and fill `events`. Returns how many were filled; a wakeup is drained and not reported.
        +/
        Result!size_t wait(scope PollEvent[] events, long timeoutMillis) nothrow @nogc
        {
            if (!readiness_.valid)
                return Result!size_t(0, Error(Status.invalidArgument, "the poller is closed"));
            ReadyEvent[64] ready;
            const capacity = events.length < ready.length ? events.length : ready.length;
            if (capacity == 0)
                return Result!size_t(0, Error(Status.invalidArgument, "no room for events"));
            const ms = timeoutMillis < 0 ? int.max : (timeoutMillis > int.max ? int.max : cast(uint) timeoutMillis);
            auto polled = poll(readiness_, ready[0 .. capacity], cast(uint) ms);
            if (!polled.ok)
                return polled;
            size_t filled;
            foreach (event; ready[0 .. polled.value])
            {
                if (event.token == doorbellToken)
                {
                    drainDoorbell(bell_);
                    continue;
                }
                const readable = (event.directions & 1) != 0 || event.fault;
                const writable = (event.directions & 2) != 0 || event.fault;
                events[filled++] = PollEvent(event.token, readable, writable);
            }
            return Result!size_t(filled);
        }

        /// End a `wait` in progress, or the next one, from any thread.
        void wakeup() nothrow @nogc
        {
            ringDoorbell(bell_);
        }

        /// Release the poller and its doorbell. Idempotent.
        void close() scope nothrow @nogc
        {
            if (!readiness_.valid)
                return;
            destroyReadiness(readiness_);
            closeDoorbell(bell_);
        }

        ~this() nothrow @nogc
        {
            close();
        }
    }

    private enum ulong doorbellToken = ulong.max;

    private NativeInterest interest(bool read, bool write) pure nothrow @nogc
    {
        return cast(NativeInterest)((read ? NativeInterest.read : 0) | (write ? NativeInterest.write : 0));
    }
}
