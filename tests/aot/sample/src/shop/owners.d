/// Components with constructor injection, lifecycle callbacks and advice.
module shop.owners;

import flint.beans.factory : DisposableBean;
import flint.cache.annotation : CacheEvict, Cacheable, Caching;
import flint.jakarta.annotation : PostConstruct, PreDestroy;
import flint.scheduling.annotation : Async;
import flint.stereotype : Repository, Service;
import flint.transaction.annotation : Transactional;

@safe:

/// Owner names by id.
@Repository class OwnerStore : DisposableBean
{
    /// Lifecycle events, in order.
    string[] events;

    /// The owner's name.
    string find(long id)
    {
        return id == 1 ? "Ada" : "Grace";
    }

    /// Records the destroy callback.
    override void destroy()
    {
        events ~= "store destroyed";
    }
}

/// Owner use cases; advised by the transaction and cache interceptors.
@Service class OwnerService
{
    private OwnerStore store;
    /// Calls that reached the target.
    int calls;
    /// Whether @PostConstruct ran.
    bool ready;

    /// Constructor injection.
    this(OwnerStore store)
    {
        this.store = store;
    }

    /// Runs after injection.
    @PostConstruct void start()
    {
        ready = true;
    }

    /// Runs at shutdown.
    @PreDestroy void stop()
    {
        store.events ~= "service stopped";
    }

    /// Advised: read-only transaction and the "owners" cache, keyed by a compiled SpEL expression.
    @Transactional(readOnly: true) @Cacheable("owners", key: "#id * 2") string findName(long id)
    {
        calls++;
        return store.find(id);
    }

    /// Grouped cache operations (@Caching): each nested operation's SpEL compiles under its group and position.
    @Caching(cacheable: [Cacheable("owners", key: "#id"), Cacheable("owner-names", key: "#id + 1")],
            evict: [CacheEvict(value: ["owner-sets"], condition: "#id > 0")])
    string findCached(long id)
    {
        return store.find(id);
    }

    /// Advised: the "owner-sets" cache keyed by its array argument (SimpleKeyGenerator compares it element by
    /// element, so the generator registers the array's descriptor).
    @Cacheable("owner-sets") string findNames(long[] ids)
    {
        string names;
        foreach (id; ids)
            names ~= (names.length ? "," : "") ~ store.find(id);
        return names;
    }

    /// Advised with a nested array: each level gets its descriptor (int[][] and int[]), for element-wise keys.
    @Cacheable("owner-grid") size_t countCells(int[][] grid)
    {
        size_t cells;
        foreach (row; grid)
            cells += row.length;
        return cells;
    }

    /// Whether @PostConstruct ran; read through a method, since a proxy's own fields are never initialized.
    bool isReady()
    {
        return ready;
    }

    /// Calls that reached the target.
    int callCount()
    {
        return calls;
    }

    /// Calls `findName` on itself: Spring runs no advice for self-invocation.
    string describe(long id)
    {
        return "owner " ~ findName(id);
    }

    /// Fire-and-forget notification.
    @Async void notifyOwner(long id)
    {
        calls += 100;
    }
}
