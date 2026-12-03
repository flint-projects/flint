# JDK internals on Flint engines: the engine porter plan

Coordinator, 2026-12-03, with the owner's direction that Codex lanes write the remaining method bodies.

The Go porter (`tools/porter`, `flint-porter`) now generates the JDK's structure mechanically:
- declarations, fields, accessors and constructors;
- exception families and generics (R27);
- new packages, closure probes and byte budgets (ADR-036);
- the bodies its rules can translate (B1–B32), each verified against the pinned Temurin.

It also verifies bodies that lanes write by hand, with the same oracle; the lane procedure is in `tools/port-spring/README.md`.

What remains is the code no rule can translate, because OpenJDK implements it on JVM internals, not on the public API. This page maps those internals to Flint's engines, and adds one porter mechanism, **engine bindings**, so that calls into them become translatable once a binding exists.

## Where the bodies stop

Measured with `flint-porter --body-yield --unlock` on main, 2026-12-03, over the 2,292 bodies of deferred JDK types whose members otherwise declare. First refusal per body:

| Refusal | Bodies | Resolved by |
|---|---|---|
| calls a member that's still pending | 373 | Lanes finish whole types in unlock order (the per-type ranking: `DecimalFormatSymbols` 22, `ForkJoinPool` 14, `NumberFormat` 12, `RandomAccessFile` 11, `HijrahChronology` 11, `SSLParameters` 11). |
| generic type / type variable (`E`, `T`, `V`) | 245 + 131 + 42 + 9 | Mostly the erased collections and references: hand-designed erased engines (rule 3), below. |
| unmapped callee or constructor | 327 | Partly the lanes' public API work; partly the engine bindings below (`System`, `Thread`, `Clock`, `Reader`, `Objects`, `Arrays`, `SelectorProvider`, `Cipher`, `ReentrantLock`). |
| unresolved JDK-internal type | about 70 | Engine bindings (table below). |
| instance call on an unresolved receiver; R5/R23 signature | 205 + 143 | Porter rules, and fall out as types land. |

## The engines

Each JDK-internal subsystem either becomes a Flint engine binding, or the body is excluded with a reason.

| JDK internal (what OpenJDK bodies call) | Public API waiting on it | Flint engine | Binding |
|---|---|---|---|
| Provider lookup: `sun.security.jca.GetInstance`, `Security.getImpl`, `Provider`/`ProviderProperty`, `ServiceLoader` | `getInstance(...)` of `MessageDigest`, `Signature`, `KeyPairGenerator`, `Cipher`, `Mac`, `KeyManagerFactory`, `SSLContext`, `TrustManagerFactory`, `AlgorithmParameters*`, `CertPath*` (about 60 bodies) | `engine-security` + the pinned OpenSSL (TLS-only build, ADR-031). A build-time algorithm table, no runtime ServiceLoader (AGENTS.md). | `security.algorithm(name)` → an engine handle; `getInstance` bodies become table lookups. |
| Locale services: `LocaleProviderAdapter`, `LocaleServiceProviderPool`, `Locale.Category` | `DateFormat`/`NumberFormat`/`BreakIterator`/`Collator.getInstance`, `getAvailableLocales`, `Currency.getDisplayName`, `DecimalFormatSymbols` | CLDR data leaves (`.data` modules, generated tables, rule 4), with root and English first (D-JDK-11). | `locale.provider(category, Locale)` → table-backed symbols. |
| Concurrency internals: `ForkJoinPool.WorkQueue`, `CompletableFuture` `Completion`/`AltResult`, `DelayedExecutor`, `Executors.Delegated*` | `ForkJoinPool`, `CompletableFuture`, `Executors`, `CountedCompleter` | `engine-reactor` fibers + the bounded offload pool; `flint:conc` (`ProcessWord`/`ProcessSlot`, not `core.atomic`). | Executor and scheduler facades map onto fiber spawn and offload submit; completions onto `TaskWaker`. |
| Threads and monitors: `Thread`, `LockSupport` park/unpark, `ReentrantLock`, `Object.wait/notify` | `Thread`, `locks.*`, the `synchronized` bodies (B27), piped streams | Fibers (Thread = fiber facade), `flint:conc` park words | `Thread.currentThread` → fiber; park and unpark → `TaskWaker`. |
| Time sources: `Clock` internals, `TickClock`, `System.currentTimeMillis/nanoTime`, `VM.getNanoTimeAdjustment` | `Clock`, `Instant.now`, `System` time | `flint:os` clocks (CLOCK_REALTIME / MONOTONIC) | `os.clock.*` |
| File and channel I/O: `FileChannelImpl`, `sun.nio.ch` selectors, `FileDescriptor`, `RandomAccessFile` natives, `SelectorProvider`, `AsynchronousChannelProvider` | `FileInputStream`, `RandomAccessFile`, `FileChannel`, `Selector`, `SocketChannel`, `Files` | `flint:os` files + `engine-reactor` (epoll / io_uring) | `os.file.*`; `reactor.channel.*` |
| System and runtime: `System.arraycopy`, properties, `Runtime.exec`, `ProcessHandle` | `System`, `Runtime`, `Process` | druntime + `flint:os` process | `arraycopy` → slice copy with Java's checks (B31 helper); properties → `flint:config`. |
| References and GC: `ReferenceQueue`, `Cleaner`, `PhantomReference` | `java.lang.ref.*`, `WeakHashMap` | The D GC's weak references (sol-boot's design) | `gc.weak.*` |
| Encoding helpers: `sun.security.util.DerValue`, `HexDumpEncoder`, `sun.nio.cs` | `PolicyQualifierInfo`, `X509*`, charsets | OpenSSL ASN.1 (`d2i`/`i2d`) for DER; Flint's existing charset engine | `security.der.*`; `charset.*` |
| Unsafe and VarHandle intrinsics | atomics, buffers | `flint:conc` atomics; D intrinsics (`@IntrinsicCandidate` maps to `core.bitop`/`core.math`) | Direct |
| Reflection, class loading, serialization, SecurityManager, JFR, JMX | — | None: excluded by scope (jdk-port.md) | Rows excluded with the scope reason. |

## Engine bindings: the porter mechanism

A binding table, `api/port-plan/engine-bindings.json`, maps a JDK-internal call shape to a Flint engine call. Example: `sun.security.jca.GetInstance.getInstance(String type, Class<?> c, String algorithm)` binds to `flint.engine.security.algorithms.lookup!T(algorithm)`, with its argument mapping and exception mapping (`NoSuchAlgorithmException`).
- The body translator treats a bound internal call like a mapped callee (B12). A body that only lacked the binding then translates, and the Temurin oracle verifies it like any other body.
- A binding is added only together with the engine function it names, its unittests, and the closure probe and budget of the leaf that first retains it.
- Engine code itself is hand-written. The lane or engine owner writes it as normal Flint engine code (`nothrow @nogc` where Java allows, rules 4–7), never as a translation of `sun.*`. Engines follow AGENTS.md: no new cryptographic algorithm, the pinned OpenSSL and zlib only.

## Who does what

| Work | Owner | How |
|---|---|---|
| Engine bindings mechanism in the porter (table, B12 resolution, docs) | coordinator, Go porter | One porter change. A binding without its engine function is refused. |
| Security provider engine (`engine-security` table, OpenSSL handles) | sol-security | The binding rows for every `getInstance` family. |
| Locale data leaves (CLDR root + en), locale provider binding | sol-jdk-time-text, sol-template | Generated data leaves with a checked-in generator. |
| Concurrency: executors, ForkJoinPool facade, CompletableFuture on fibers and the offload pool | sol-jdk-concurrent-io, sol-observability | Engine facades; the erased engines for the concurrent collections. |
| Threads, monitors, park/unpark, `Thread` facade | sol-boot, sol-observability | Over `flint:conc` and fibers. |
| File and channel I/O over `flint:os` and `engine-reactor` | sol-data, sol-jackson, sol-test | `os.file`/`reactor.channel` bindings. |
| Erased collection engines (TreeMap, ConcurrentHashMap family, LinkedList, Vector, Reference types) | sol-jdk-core, sol-ai | Rule 3 engines; R27 declares the façades once the engine exists. |
| All other remaining bodies | every JDK lane | The JDK lane procedure, in the porter's per-type unlock order. Each body is oracle-verified. |

## Order

1. Land the porter's engine bindings mechanism. Bindings start empty.
2. Lanes resume on Codex with this split: each lane takes its packages' types from the unlock ranking (`.flint/unlock.unlock.json`, `"types"`), writes bodies, and runs the one-command pipeline. Each lane's first engine binding comes first in its queue, because each binding unlocks a whole family (`getInstance` alone is about 60 bodies).
3. The coordinator reruns the whole-JDK pipeline after each landing wave. Newly mapped bases and bindings unlock more generated types and bodies automatically, and the unlock ranking is regenerated for the next wave.
4. Done means:
   - every in-scope JDK element is ported, adapted (with a rule), or excluded (with a reason);
   - every body is translated or hand-written, and oracle-verified;
   - every leaf is probed and budgeted;
   - the porter gate is green.
