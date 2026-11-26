/// Fixture for Flint AOT tests: `org.springframework.cache.annotation`.
module flint.cache.annotation;

import flint.context.annotation : AdviceMode;
import flint.core.annotation : AliasFor;

@safe:

/// `@EnableCaching`.
struct EnableCaching
{
    /// Flint AOT always generates subclass proxies (D-AOP-1).
    bool proxyTargetClass;
    /// Proxy advice is the default; AspectJ weaving is FLINT-E1120.
    AdviceMode mode = AdviceMode.PROXY;
}

/// `@Cacheable`.
struct Cacheable
{
    /// Alias of `cacheNames`.
    @AliasFor("cacheNames")
    string[] value;
    /// Cache names.
    @AliasFor("value")
    string[] cacheNames;
    /// SpEL key.
    string key;

    /// Java's single-value form: `@Cacheable("x")` (aot-contract.md section 2, R2.1).
    static Cacheable opCall(string value, string[] cacheNames = null, string key = null)
    {
        Cacheable result;
        result.value = [value];
        result.cacheNames = cacheNames;
        result.key = key;
        return result;
    }

    /// The array form, and the named-attribute form.
    static Cacheable opCall(string[] value = null, string[] cacheNames = null, string key = null)
    {
        Cacheable result;
        result.value = value;
        result.cacheNames = cacheNames;
        result.key = key;
        return result;
    }
}

/// `@CachePut`.
struct CachePut
{
    /// Alias of `cacheNames`.
    @AliasFor("cacheNames")
    string[] value;
    /// Cache names.
    @AliasFor("value")
    string[] cacheNames;
    /// SpEL key, condition and veto.
    string key;
    /// ditto
    string condition;
    /// ditto
    string unless;
}

/// `@CacheEvict`.
struct CacheEvict
{
    /// Alias of `cacheNames`.
    @AliasFor("cacheNames")
    string[] value;
    /// Cache names.
    @AliasFor("value")
    string[] cacheNames;
    /// SpEL key and condition.
    string key;
    /// ditto
    string condition;
    /// Evict every entry.
    bool allEntries;
}

/// `@Caching`: several cache operations on one method, by kind.
struct Caching
{
    /// The `@Cacheable` operations.
    Cacheable[] cacheable;
    /// The `@CachePut` operations.
    CachePut[] put;
    /// The `@CacheEvict` operations.
    CacheEvict[] evict;
}
