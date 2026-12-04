// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
/++
The default `SelectorProvider` (sun.nio.ch's `DefaultSelectorProvider`, `SelectorImpl`, `SelectionKeyImpl` and
`PipeImpl` in their place): a selector over `flint.engine.reactor.poller` and a pipe over `flint.os.pipe`.

A key's interest set goes to the poller when it changes, not at the next selection, and registering never waits for a
selection in progress; a cancelled key leaves the poller and its channel at the next selection, as Java's. Closing
wakes a selection in progress and waits for it to return. The ready set of a key already in the selected-key set gains the
new operations; any other selected key gets its ready set replaced and joins the set.
+/
module flint.java.nio.channels.spi.internal.pollselector;

import flint.engine.reactor.poller : PollEvent, Poller;
import flint.java.nio.bytebuffer : ByteBuffer;
import flint.java.nio.channels.pipe : Pipe;
import flint.java.nio.channels.selectablechannel : SelectableChannel;
import flint.java.nio.channels.selectionkey : SelectionKey;
import flint.java.nio.channels.selector : Selector;
import flint.java.nio.channels.spi.abstractselectablechannel : AbstractSelectableChannel;
import flint.java.nio.channels.spi.abstractselectionkey : AbstractSelectionKey;
import flint.java.nio.channels.spi.abstractselector : AbstractSelector;
import flint.java.nio.channels.spi.selectorprovider : SelectorProvider;
import flint.java.util.set : Set;

@safe:

/// The default provider.
final class DefaultSelectorProvider : SelectorProvider
{
    /// A new OS pipe.
    override Pipe openPipe()
    {
        return new FdPipe(this);
    }

    /// A new poller-backed selector.
    override AbstractSelector openSelector()
    {
        return new PollSelector(this);
    }
}

/// A channel the default selector can watch: its descriptor.
interface PollChannel
{
    /// The descriptor to watch, or -1 once closed.
    int pollDescriptor();
}

/// The default selector.
final class PollSelector : AbstractSelector
{
    import flint.java.util.hashset : HashSet;

    private Poller poller_;
    private HashSet!SelectionKey keys_;
    private HashSet!SelectionKey selected_;
    private PollKey[] byToken_;
    // selectLock_ serializes selections and close (Java's synchronized (this)); keysLock_ guards the key table and
    // the poller's registrations, so register and interestOps never wait for a selection in progress.
    private Object selectLock_;
    private Object keysLock_;

    this(SelectorProvider provider)
    {
        import flint.java.io.ioexception : IOException;

        super(provider);
        auto opened = Poller.open();
        if (!opened.ok)
            throw new IOException(opened.error.message);
        poller_ = opened.value;
        keys_ = new HashSet!SelectionKey;
        selected_ = new HashSet!SelectionKey;
        selectLock_ = new Object;
        keysLock_ = new Object;
    }

    override Set!SelectionKey keys()
    {
        import flint.java.util.collections : Collections;

        ensureOpen();
        return Collections.unmodifiableSet!SelectionKey(keys_);
    }

    override Set!SelectionKey selectedKeys()
    {
        ensureOpen();
        return selected_;
    }

    override int selectNow()
    {
        return doSelect(0);
    }

    override int select(long timeout)
    {
        import flint.java.lang.illegalargumentexception : IllegalArgumentException;

        if (timeout < 0)
            throw new IllegalArgumentException("Negative timeout");
        return doSelect(timeout == 0 ? -1 : timeout);
    }

    override int select()
    {
        return doSelect(-1);
    }

    override Selector wakeup()
    {
        poller_.wakeup();
        return this;
    }

    protected override void wakeOnInterrupt() nothrow @nogc
    {
        poller_.wakeup();
    }

    protected override SelectionKey register(AbstractSelectableChannel ch, int ops, Object att)
    {
        import flint.java.nio.channels.illegalselectorexception : IllegalSelectorException;

        if (cast(PollChannel) ch is null)
            throw new IllegalSelectorException;
        ensureOpen();
        PollKey key;
        synchronized (keysLock_)
        {
            key = new PollKey(ch, this, byToken_.length + 1);
            byToken_ ~= key;
            keys_.add(key);
        }
        key.attach(att);
        key.interestOps(ops);
        return key;
    }

    protected override void implCloseSelector()
    {
        poller_.wakeup();
        synchronized (selectLock_)
            synchronized (keysLock_)
            {
                foreach (key; keys_.toArray())
                {
                    auto k = cast(PollKey) key;
                    unwatch(k);
                    deregister(k);
                }
                keys_.clear();
                selected_.clear();
                byToken_ = null;
                poller_.close();
            }
    }

    // Java's SelectorImpl.lockAndDoSelect: drop the cancelled keys, wait, update the selected keys.
    private int doSelect(long timeoutMillis)
    {
        import flint.java.io.ioexception : IOException;

        ensureOpen();
        synchronized (selectLock_)
        {
            processDeregisterQueue();
            PollEvent[64] events;
            size_t count;
            {
                begin();
                scope (exit)
                    end();
                auto waited = poller_.wait(events[], timeoutMillis);
                if (!waited.ok)
                    throw new IOException(waited.error.message);
                count = waited.value;
            }
            processDeregisterQueue();
            int updated;
            foreach (event; events[0 .. count])
                updated += processReady(event);
            return updated;
        }
    }

    private int processReady(PollEvent event)
    {
        PollKey key;
        synchronized (keysLock_)
            if (event.token != 0 && event.token <= byToken_.length)
                key = byToken_[event.token - 1];
        if (key is null || !key.isValid())
            return 0;
        int ops;
        if (event.readable && (key.interest_ & SelectionKey.OP_READ) != 0)
            ops |= SelectionKey.OP_READ;
        if (event.writable && (key.interest_ & SelectionKey.OP_WRITE) != 0)
            ops |= SelectionKey.OP_WRITE;
        if (ops == 0)
            return 0;
        if (selected_.contains(key))
        {
            if ((key.ready_ | ops) == key.ready_)
                return 0;
            key.ready_ |= ops;
            return 1;
        }
        key.ready_ = ops;
        selected_.add(key);
        return 1;
    }

    private void processDeregisterQueue()
    {
        auto cancelled = cancelledKeys();
        SelectionKey[] keys;
        synchronized (cast(Object) cancelled)
        {
            keys = cancelled.toArray();
            cancelled.clear();
        }
        foreach (key; keys)
        {
            auto k = cast(PollKey) key;
            synchronized (keysLock_)
            {
                unwatch(k);
                keys_.remove(key);
                byToken_[k.token_ - 1] = null;
            }
            selected_.remove(key);
            deregister(k);
        }
    }

    // A key's interest changed: tell the poller.
    package(flint.java.nio.channels) void watch(PollKey key, int ops)
    {
        import flint.java.io.ioexception : IOException;
        import flint.java.nio.channels.closedselectorexception : ClosedSelectorException;

        synchronized (keysLock_)
        {
            if (!isOpen())
                throw new ClosedSelectorException;
            const fd = (cast(PollChannel) key.channel_).pollDescriptor();
            const read = (ops & SelectionKey.OP_READ) != 0, write = (ops & SelectionKey.OP_WRITE) != 0;
            const wasRead = (key.watched_ & SelectionKey.OP_READ) != 0;
            const wasWrite = (key.watched_ & SelectionKey.OP_WRITE) != 0;
            if (fd >= 0)
            {
                const status = poller_.watch(fd, key.token_, wasRead, wasWrite, read, write);
                if (status != status.ok)
                    throw new IOException("could not watch the channel");
            }
            key.watched_ = ops & (SelectionKey.OP_READ | SelectionKey.OP_WRITE);
        }
    }

    private void unwatch(PollKey key)
    {
        const fd = (cast(PollChannel) key.channel_).pollDescriptor();
        if (fd >= 0 && key.watched_ != 0)
            poller_.watch(fd, key.token_, (key.watched_ & SelectionKey.OP_READ) != 0,
                    (key.watched_ & SelectionKey.OP_WRITE) != 0, false, false);
        key.watched_ = 0;
    }

    private void ensureOpen()
    {
        import flint.java.nio.channels.closedselectorexception : ClosedSelectorException;

        if (!isOpen())
            throw new ClosedSelectorException;
    }
}

/// The default selector's key.
final class PollKey : AbstractSelectionKey
{
    private SelectableChannel channel_;
    private PollSelector selector_;
    private size_t token_;
    private int interest_;
    private int ready_;
    private int watched_;

    this(SelectableChannel channel, PollSelector selector, size_t token)
    {
        channel_ = channel;
        selector_ = selector;
        token_ = token;
    }

    override SelectableChannel channel()
    {
        return channel_;
    }

    override Selector selector()
    {
        return selector_;
    }

    override int interestOps()
    {
        ensureValid();
        return interest_;
    }

    override SelectionKey interestOps(int ops)
    {
        import flint.java.lang.illegalargumentexception : IllegalArgumentException;

        ensureValid();
        if ((ops & ~channel_.validOps()) != 0)
            throw new IllegalArgumentException;
        selector_.watch(this, ops);
        interest_ = ops;
        return this;
    }

    override int readyOps()
    {
        ensureValid();
        return ready_;
    }

    private void ensureValid()
    {
        import flint.java.nio.channels.cancelledkeyexception : CancelledKeyException;

        if (!isValid())
            throw new CancelledKeyException;
    }
}

/// The default pipe: an OS pipe whose ends are blocking until configured otherwise.
final class FdPipe : Pipe
{
    private FdSource source_;
    private FdSink sink_;

    this(SelectorProvider provider)
    {
        import flint.java.io.ioexception : IOException;
        import flint.os.pipe : openPipePair;
        import flint.os.spawn : errorText;

        int reader, writer;
        if (const failure = openPipePair(reader, writer))
            throw new IOException(errorText(failure));
        source_ = new FdSource(provider, reader);
        sink_ = new FdSink(provider, writer);
    }

    override SourceChannel source()
    {
        return source_;
    }

    override SinkChannel sink()
    {
        return sink_;
    }
}

/// The readable end of the default pipe.
final class FdSource : Pipe.SourceChannel, PollChannel
{
    private int fd_;

    this(SelectorProvider provider, int fd)
    {
        super(provider);
        fd_ = fd;
    }

    int pollDescriptor()
    {
        return isOpen() ? fd_ : -1;
    }

    /// Read into `dst`'s remaining space: the count, 0 when non-blocking and nothing is queued, -1 at the end.
    override int read(ByteBuffer dst)
    {
        import flint.java.io.ioexception : IOException;
        import flint.java.nio.channels.closedchannelexception : ClosedChannelException;
        import flint.os.file : readFile;
        import flint.os.pipe : wouldBlock;
        import flint.os.spawn : errorText;

        if (!isOpen())
            throw new ClosedChannelException;
        const want = dst.remaining();
        if (want == 0)
            return 0;
        auto bytes = new ubyte[want];
        const outcome = readFile(fd_, bytes);
        if (outcome.failed)
        {
            if (wouldBlock(outcome.error))
                return 0;
            throw new IOException(errorText(outcome.error));
        }
        if (outcome.value == 0)
            return -1;
        dst.put(cast(const(byte)[]) bytes[0 .. cast(size_t) outcome.value]);
        return cast(int) outcome.value;
    }

    override long read(ByteBuffer[] dsts, int offset, int length)
    {
        long total;
        foreach (dst; dsts[offset .. offset + length])
        {
            if (!dst.hasRemaining())
                continue;
            const n = read(dst);
            if (n < 0)
                return total == 0 ? -1 : total;
            total += n;
            if (dst.hasRemaining())
                break;
        }
        return total;
    }

    override long read(ByteBuffer[] dsts)
    {
        return read(dsts, 0, cast(int) dsts.length);
    }

    protected override void implCloseSelectableChannel()
    {
        import flint.os.file : closeFile;

        closeFile(fd_);
    }

    protected override void implConfigureBlocking(bool block)
    {
        import flint.java.io.ioexception : IOException;
        import flint.os.pipe : setBlocking;
        import flint.os.spawn : errorText;

        if (const failure = setBlocking(fd_, block))
            throw new IOException(errorText(failure));
    }
}

/// The writable end of the default pipe.
final class FdSink : Pipe.SinkChannel, PollChannel
{
    private int fd_;

    this(SelectorProvider provider, int fd)
    {
        super(provider);
        fd_ = fd;
    }

    int pollDescriptor()
    {
        return isOpen() ? fd_ : -1;
    }

    /// Write `src`'s remaining bytes: the count written, 0 when non-blocking and the pipe is full.
    override int write(ByteBuffer src)
    {
        import flint.java.io.ioexception : IOException;
        import flint.java.nio.channels.closedchannelexception : ClosedChannelException;
        import flint.os.file : writeFile;
        import flint.os.pipe : wouldBlock;
        import flint.os.spawn : errorText;

        if (!isOpen())
            throw new ClosedChannelException;
        const have = src.remaining();
        if (have == 0)
            return 0;
        auto bytes = new byte[have];
        const start = src.position();
        src.get(bytes);
        const outcome = writeFile(fd_, cast(const(ubyte)[]) bytes);
        if (outcome.failed)
        {
            src.position(start);
            if (wouldBlock(outcome.error))
                return 0;
            throw new IOException(errorText(outcome.error));
        }
        src.position(start + cast(int) outcome.value);
        return cast(int) outcome.value;
    }

    override long write(ByteBuffer[] srcs, int offset, int length)
    {
        long total;
        foreach (src; srcs[offset .. offset + length])
        {
            if (!src.hasRemaining())
                continue;
            total += write(src);
            if (src.hasRemaining())
                break;
        }
        return total;
    }

    override long write(ByteBuffer[] srcs)
    {
        return write(srcs, 0, cast(int) srcs.length);
    }

    protected override void implCloseSelectableChannel()
    {
        import flint.os.file : closeFile;

        closeFile(fd_);
    }

    protected override void implConfigureBlocking(bool block)
    {
        import flint.java.io.ioexception : IOException;
        import flint.os.pipe : setBlocking;
        import flint.os.spawn : errorText;

        if (const failure = setBlocking(fd_, block))
            throw new IOException(errorText(failure));
    }
}
