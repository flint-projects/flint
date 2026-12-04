# Porting the Java standard library to D (pay only for what you use)

The owner decided on 2026-11-26 to port the parts of the Java SE standard library that Spring code and Spring applications use. It's a one-time tax that every later port draws on. Four gpt-6.2-sol lanes do it (sol-jdk-*), under [porting-guide.md](porting-guide.md) and the rules on this page. Those rules are stricter than a normal module's, because every Flint application links this code.

**Compiled code (ADR-038, owner decision 2026-12-04).** The library `flint-porter compile-library` emits follows Java
for `Object` and the boxes: `java.lang.Object` is the compiled root class `Object_` that every compiled class extends,
and the boxed classes are compiled classes whose `valueOf` and `xxxValue` carry boxing and unboxing (R5 and R23 for
compiled code, in api-mapping.md). `Any` and `Nullable!T` stay only at engine boundaries. compiler-ir.md §1.16 has
the mode.

## Target and licence

- **API:** Java SE 21, the release `flint:java` already uses for its Unicode tables. Later additions (Java 25) are added only when Spring v7.1.0 or Boot v4.2.0 code calls them. Names follow rulebook R1: `java.util.HashMap` becomes `flint.java.util.HashMap`.
- **flint.java is ported from OpenJDK (owner, 2026-11-26 04:30Z).** Every `flint:java*` package is GPL-2.0-only WITH Classpath-exception-2.0, like OpenJDK, and declares that licence in its `dub.sdl`, with its own LICENSE and NOTICE (checked by the structural gate, 5650649a). Port OpenJDK implementations and jtreg tests from source, keeping each file's header and adding "Modified by the Flint authors". Spring and Apache-2.0 code use these packages freely, because the Classpath Exception covers linking. Never mix Apache-2.0-derived files into a `flint:java*` package.
- **Apache Harmony is not used.** Its few derived files have been replaced by OpenJDK ports or original code. Don't port new Harmony code or tests.
- **Unicode and IANA tz data** are data under their own licences. Generate them into tables with a checked-in generator, as `framework/java/tools/GenCharacter.java` already does.
- **Tests:**
  - OpenJDK's jtreg tests where they apply, **but only files that carry the Classpath exception.** Many jtreg test files are GPL-2.0-only without it, and the owner's licence rule forbids plain GPL in the repository. Don't copy or port those files. Running them unmodified against the pinned Temurin oracle is fine, because they stay outside the repository. Cover the same behaviour with original tests written from the specification, and record the deferred upstream test with its reason in the inventory. (Coordinator, 2026-11-26 16:30Z, from sol-jpa's CRC32 finding.)
  - original tests written against the specification;
  - Spring's own tests that exercise these classes.

  Original tests are reported as Flint tests.

## Scope

**In scope:**
- **`java.lang`:** boxed types with parse and format, `Math`, `StrictMath`, `StringBuilder`, `Character`, `CharSequence`, `Comparable`, `Iterable`, `AutoCloseable`, `Runnable`, `Thread` facades over fibers, `ThreadLocal` over `FiberLocal`, and the exception hierarchy. No reflection.
- **`java.util`:**
  - every collection, with live views where Java has them;
  - `Arrays`, `Collections`, `Objects`, `Optional*`, `Iterator`, `Spliterator`;
  - `BitSet`, `EnumMap`, `EnumSet`, `PriorityQueue`, `ArrayDeque`, `TreeMap`, `TreeSet`, `IdentityHashMap`, `WeakHashMap` (GC weak references);
  - `StringJoiner`, `UUID`, `Base64`, `HexFormat`, `Random`, `SplittableRandom`, `Locale` (data-driven, root plus English first), `Properties`, `Scanner`, `Formatter`;
  - `java.util.function` and `java.util.stream`, as a range facade with Java's names (R10).
- **`java.util.concurrent`:**
  - `ConcurrentHashMap`, `ConcurrentLinkedQueue`, the blocking queues, `CopyOnWrite*`;
  - atomics and `locks`;
  - `ExecutorService` and `ScheduledExecutorService` on fibers and the offload pool;
  - `CompletableFuture`, `CountDownLatch`, `Semaphore`, `TimeUnit`.
- **`java.time`:** the whole package, with tzdb as a separate data module, plus `java.time.format`.
- **`java.text`:** `NumberFormat`, `DecimalFormat`, `MessageFormat`, `ChoiceFormat`, `SimpleDateFormat`, `BreakIterator` (basic) and `Normalizer`.
- **`java.math`:** `BigInteger`, `BigDecimal`, `MathContext`, `RoundingMode`.
- **`java.util.regex`:** Java-semantics `Pattern` and `Matcher`, as a D engine. `std.regex` stays banned.
- **`java.io` and `java.nio`:**
  - streams, readers and writers, the buffered and byte-array variants, `PrintStream`, `PrintWriter`;
  - `java.nio.charset`, `ByteBuffer` and friends, and `java.nio.file` (`Path`, `Paths`, `Files`) over `flint:os`.
- **`java.net`:** `URI`, `URL` (parsing only), `URLEncoder`, `URLDecoder`, `InetAddress` and `InetSocketAddress` (resolution through the engines).
- **`java.security` and `javax.crypto`:** `MessageDigest`, `SecureRandom`, `Mac`, `KeyGenerator` and the cipher facades, **only as thin wrappers over the pinned OpenSSL.** No new cryptographic algorithm (`AGENTS.md`).
- **`java.util.zip`:** `CRC32`, `Deflater`, `Inflater` and the GZIP streams, over the pinned zlib.

**Excluded** (classified `excluded` with these reasons):
- UI and desktop: AWT, Swing, JavaFX, `java.awt.*`, `javax.swing.*`, `java.applet`, `javax.imageio`, `javax.print`, `javax.sound`. Flint's desktop engines replace them.
- Runtime reflection and class loading: `java.lang.reflect` (beyond what descriptors cover), `ClassLoader`, `java.lang.invoke` (runtime), `java.lang.instrument`, `java.lang.module`, `ServiceLoader` (Flint wires services at build time).
- Java serialization: `java.io.Serializable` machinery, `ObjectInputStream`, `ObjectOutputStream`.
- The rest of the JVM-only stack:
  - RMI, CORBA, JNDI, JMX (`java.lang.management`, `javax.management`), JFR;
  - `SecurityManager` and the policy APIs;
  - `javax.script`, `javax.tools`, `java.compiler`;
  - JVM-specific `sun.*` and `jdk.*` internals.
- `java.util.logging`: SLF4J and Flint's logging cover it.
- `java.sql`: already ported in `flint:java` for JDBC; it is extended only where `framework/jdbc` needs it.

## The pay-for-what-you-use rules

These exist because of what Phase 1 and the first Phase 2 slices measured:
- importing `flint.java.lang` cost about 440 template instances (sol-jpa);
- `std.uni` and `core.time.dur` dragged 300–450 KB of Phobos (`std.net.curl`, `std.socket`, regex, zip) into every probe (framework-core, S-9);
- one call to `equalsIgnoreCase` linked 21 KB of case tables into gs-rest.

Every JDK module must satisfy all eight rules.

1. **One leaf module per type family,** for example `flint.java.util.hashmap` or `flint.java.time.localdate`.
   - The package module (`flint.java.util`) only publicly imports its leaves, so Java-style imports keep working.
   - Framework and engine code imports the leaves, never the package module.
   - A leaf imports only the leaves it really uses.
2. **Separate DUB packages per area:** `flint:java` (lang and the core util interfaces), `flint:java-collections`, `flint:java-util` (UUID, Base64, HexFormat and other small java.util value types that are not collections), `flint:java-concurrent`, `flint:java-time`, `flint:java-text`, `flint:java-math`, `flint:java-regex`, `flint:java-io`, `flint:java-net`, `flint:java-security`.
   - A module depends only on the packages it uses.
   - Dependencies run one way: `flint:java` sits at the bottom, and nothing in it imports another `flint:java-*` package.
   - `flint:java-util` owns the `flint:conc` dependency for UUID entropy. Import its utility leaves directly so `flint:java` can remain below them.
3. **Erased engine, thin typed facade** [B-1]:
   - generic collections are one non-template engine per shape, driven by a small descriptor (size, hash, equals, copy);
   - `HashMap!(K, V)` is a facade of a few lines;
   - a new element type must add almost no code;
   - **naming a façade analyses no bodies**: its non-virtual members with bodies are `()`-templates, except where an
     argument may need a literal conversion IFTI doesn't make (a scalar instance keeps a function). The compiler's
     pass O4 applies this to every generic type it compiles and splits a class's type-free members into an
     `Erased<Name>` engine by plan (`"optimize": {"O4": true}`); `api/compiler/facades.json` records the hand-written
     façades' choices (compiler-ir.md 4.4).
4. **Big data is reached only from the functions that need it.** Unicode, tz, locale and case tables live in their own data leaves.
   - Common functions take an ASCII or fast path that never references the tables. `equalsIgnoreCase` on ASCII must not link the case tables.
   - Tables are immutable `static immutable` data in `.rodata`, compact (packed runs, not 16-byte entries), built by a checked-in generator.
   - No module constructors that build tables.
   - Locale data beyond what a java.base-only Java runtime has (CLDR and COMPAT root and English) is opt-in at composition: the application's composition root registers it, all of it (`flint.java.locale.all.registerAllLocales()`) or one language family at a time (`flint.java.locale.languages`), and until then the engine answers as Java without `jdk.localedata` does (D-JDK-12, coordinator decision on E2, 2026-12-03). A registered family answers exactly for its languages' locales; every other locale keeps the java.base answer.
5. **No heavy Phobos.** `std.format`, `std.conv`, `std.uni`, `std.regex`, `std.socket`, `std.net`, `std.process`, `std.file`, `std.path`, `std.datetime`, `std.json`, `std.parallelism` and `std.concurrency` are banned in `flint:java*`. So are `core.time.dur!"..."` instantiations at run time; use compile-time constants.
6. **Engines are `nothrow @nogc` where Java's contract allows it.** User-visible objects are GC objects. Exceptions are thrown only at the Java boundary, with no backtrace for control-flow exceptions [R-11].
7. **Request-path behaviour is allocation-tested.** A collection operation that Java performs without allocating (`get`, `containsKey`, iteration of a `List`) allocates nothing in Flint.
8. **Fidelity over shortcuts.** Where Java specifies behaviour, Flint matches it:
   - iteration order;
   - live views;
   - `ConcurrentModificationException` on detectable misuse;
   - `HashMap` resize semantics where they're observable;
   - `BigDecimal` scale rules;
   - `String.format` conversions;
   - regex flags.

   The existing `flint:java` deviations (insertion-ordered `HashMap`, snapshot views) are fixed, or justified with a measured reason in the rulebook.

   **Boxed values in translated bodies (rulebook B35, api-mapping.md "Body forms").** A body the compiler translates
   keeps Java's boxing semantics on R5's `Nullable!T`: boxing wraps the value, and unboxing a `null` throws
   `NullPointerException` through `flint.java.internal.nullcheck`, never `Nullable.get`'s assertion. Identity of
   boxed values (`==` on two `Integer`s) has no D counterpart and stays refused. ADR-037 Phase B, B4.

   **Statements in translated bodies (rulebook B36–B42, api-mapping.md "Body forms").** The compiler's statement
   forms keep Java's order and exceptions: a null check Java makes in a conditionally evaluated operand or a loop
   condition is made there (B36), not hoisted; a for-each over an array evaluates the array once (B37); labelled
   `break` and `continue` leave the same loop or switch (B38); a multi-catch is one clause per class (B39); String and
   enum switches and arrow cases keep Java's fall-through rules (B40–B42). Where D can't express Java's behaviour (a
   `char`, `float` or `double` array's default element, a jump out of `finally`, a lock held as R23's `Any`, a static
   `synchronized` method) the body stays refused. A null String selector or array differs as R26 documents.
   ADR-037 Phase B, B6.

   **Generic bodies (rulebook B43–B44, api-mapping.md R27 and "Body forms").** A body over a type variable is the
   template's own D code: its locals are typed by the template parameter or a mapped generic type's instance (B43), a
   generic `new` names the inferred instance (B44), and calls through generic types keep javac's resolution. Java's
   erasure has no D counterpart where it would be observable: an unchecked cast, `instanceof` a parameterized type and
   a type variable stored into R23's `Any[]` stay refused. An override of a collection base's element member takes the
   type parameter where Java says `Object` (R27's element signatures). ADR-037 Phase B, B7.

   **Java forms in translated bodies (rulebook B48–B57, api-mapping.md "Body forms").** J2ObjC's algorithms for
   Java's remaining forms, re-implemented on the FIR, keep Java's semantics: an inner class reaches its enclosing
   instance through D's `this.outer` (B48); a local or anonymous class is a `static final` class with the same explicit
   capture fields (B49); a lambda or method reference is a `static final` class implementing the
   interface, which copies each captured value into a field and holds the enclosing instance as `outer_`, so it never
   captures a D frame (B50); a switch expression assigns a variable before its statement, and a pattern switch is an
   if-chain over B25's tests with Java's `NullPointerException` for a null selector (B51, B52); a for-each over an
   Iterable calls Java's `iterator()`, `hasNext()` and `next()` (B53); try-with-resources closes each resource on
   every exit and adds a failing close to the primary exception's suppressed list (B54); `break` out of a labelled
   block is a `goto` past it (B55); a boxed variable's `+=` and `++` unbox, operate and box again with the null check
   (B56); a varargs call packs its trailing arguments into an array the callee may keep (B57). Where D can't express
   Java's behaviour (a local class used beyond its creation, a bound method reference's receiver evaluated at creation, Object
   varargs, a pattern switch with constant labels) the body stays refused. ADR-037 Phase B, the Java forms J1–J4.

   **Arrays are R26's (coordinator, 2026-12-03).** R26 covers every array: in D `[]` is null, so a body can't
   reliably tell an empty array from `null`, and a `null` array argument counts as empty. Where Java gives the two
   different outcomes, that is a listed deviation (D-JDK-20 names the bodies), and the Temurin oracle records both
   cases but replays only the empty ones whose outcome agrees with `null`'s.

   **Volatile fields (rulebook B46, coordinator decision 4).** A `volatile` instance field is private flint:conc
   storage (`ProcessWord`, or `ProcessSlot!(T)` once its cap is decided), and each read and write is a sequentially
   consistent atomic load or store, as JLS 17.4 requires; read-modify-write forms stay refused. Hand code in the type
   (`port:body`, `port:hand`) uses the same accessors. ADR-037 Phase B.

   **VarHandle and Unsafe accessors (rulebook R29 and B47, coordinator decision 4's follow-up).** A `static final`
   handle (`Unsafe.getUnsafe()`, a field offset, a `findVarHandle` VarHandle) has no declaration (R29). Each call on
   one is an engine binding row (`api/port-plan/engine-bindings.json`, `"on"`) to the matching operation of the
   volatile field's own flint:conc storage: `ProcessWord` (`get`, `set`, `compareAndSet`, `getAndSet`, `getAndAdd`,
   `getAndAddInt`, `getAndBitwiseAnd`, `getAndBitwiseOr`) or `ProcessSlot`, never `core.atomic` (about 77 DMD
   template instances per operation). Memory order only gets stronger (O8): a weak compare-and-set is the strong one;
   opaque, acquire and release accesses are sequentially consistent on a word and acquire/release on a slot. `park` and
   `unpark` go to the Parker engine (`flint.java.util.concurrent.locks.internal.parking`). Hand code in such types uses
   the same storage operations. ADR-037 Phase B.

## The link-closure gate (built first)

Rules 1, 4 and 5 are enforced by a check, not by review. `sol-jdk-core` builds it as its first deliverable, with m7 reviewing the tool and framework-core reviewing the `flint:java` side.
- **What it checks:** for each JDK leaf, a probe program that uses only that leaf's public API, built with the release profile (O3 and Oz, ThinLTO, as `measure_builds` builds probes). Its **linker map** must contain:
  - no symbol from a banned Phobos family;
  - no symbol from a `flint.java*` leaf that isn't in the leaf's declared closure;
  - no data table that isn't declared for that leaf.
- **The declared closure** lists the leaves and data each probe may pull in. New probe records live in separate files so lanes can add them independently.
- **Wiring:** a step in the module definition of done for every `flint:java*` package, plus a structural-gate check for the banned imports.
- **Size measurement:** loadable section bytes using the same ELF calculation as the package budget. The count includes `.bss` and excludes per-thread `.tbss` (decisions.md, 2026-11-26 01:20Z and 02:47Z).
- **Budgets** (`jdk-leaf-rule`, decisions.md 2026-11-26 01:45Z): each leaf has its own budget, set at the measured value plus 10% and only shrinking afterwards. A package budget is the sum of its leaves; adding a leaf raises it by exactly that leaf's budget, with the trailer `Budget-Raise-Approved: jdk-leaf-rule`.

The link-closure step checks each executable probe of a leaf listed in
`leaf-budgets.json`. It compares the incremental loadable bytes to the cap
in both O3 and Oz. The default baseline is the minimal control used in the
closure report. A cap measured against a different baseline names its
repository-relative D control source in `control`. It counts DMD templates
from one invocation on the leaf source and its exact probe. Existing caps
that use two invocations specify `"template_compile": "separate"`.
The DMD invocation uses the native provider versions resolved by DUB.
The JSON report includes all observations and any overruns. An overrun
fails the standalone audit and the definition-of-done link-closure step.

Run `python3 tools/gates.py --module framework/java --definition-of-done --step link-closure` on the Linux ELF
runner. The audit uses `dub`, `dmd`, `ldc2`, `readelf` and `nm`. For investigation, run
`python3 tools/jdk_link_closure.py --package java --evidence <directory>` to retain linker maps and build logs.
GNU ld's archive records identify the referring object and symbol for retained Phobos families when available.
On venus, run both commands under the measurement queue's hold wrapper.

Add each new record under `closure-probes/<D leaf module>/<probe-name>.json` in its package directory.
The fully qualified D module names the leaf, and the file stem is the probe name. The JSON object has a
package-relative `source` under `closure/` or `bench/`, a `leaves` list of other modules the probe may retain,
and a `data` list. The probe's own leaf is implicit.

Existing `closure.json` files use schema `flint.jdk-closure/1` and map each leaf to named records under
`probes`. The gate reads both layouts and requires each leaf and probe name pair and each source fixture
to be unique in a package. When moving a record to its own file, remove the old entry in the same commit
and keep its leaf and probe name so its closure history stays intact.
A fixture may declare its own module in the JDK namespace to exercise package access. The audit excludes
that declaration's two compiler-generated module metadata records. Fixture helper code and other metadata
still go through ordinary symbol attribution. A fixture module name must differ from all registered JDK modules.

An abstract class with no public constructor or factory can share a concrete subclass's existing probe in the
same DUB package. Its record has one field, `covered_by`, with `leaf`, `probe`, `abstract_type` and
`concrete_type`. The class names are unqualified names from the two leaves. The concrete fixture imports
only its own leaf and lists the abstract leaf in `leaves`. A separate compiler witness verifies the class
declarations, constructor and factory restrictions, and inheritance. The concrete ELF must retain symbols
for both classes in O3 and Oz. Its report records the covered operation and the retained symbol.
Keep package-only behavior cases in the package's tests.

Put new table-only modules under a `.data` component so the gate can identify their symbols. Write separate
probes for common operations and operations that intentionally need optional data. Use runtime input to exercise
the operation.

The initial JDK packages' existing violations are recorded in
[`framework/java/closure-baseline.json`](../../../framework/java/closure-baseline.json). The structural and
link-closure checks reject new violations and require stale entries to be removed. Retained code, tables and
banned Phobos have separate diagnostics. The release check fails with any violation still present.

**Module records count in bytes under a leaf budget** ([ADR-036](../../adr/ADR-036-jdk-closure-byte-budgets.md),
owner, 2026-12-02). LDC compiles a package's sources in one batch, so the package's shared ModuleInfo references
land in its first-sorted object. A probe that links that object retains sibling modules' records, reported as
`undeclared module records <module>`.
- **Budgeted leaf:** for a probe whose leaf has a row in its package's `leaf-budgets.json`, these records are not
  violations. Their bytes are already in the probe's `incremental_linked_bytes`, which the budget caps in O3 and Oz.
  The report lists them per profile under `budgeted_module_records`, and under `module_records` in the budget.
- **Still violations:** undeclared leaves (any code from another JDK module), banned Phobos and undeclared data
  tables fail under a budget exactly as before.
- **No budget:** a probe whose leaf has no budget row keeps the old rule. Its module records are violations,
  and a new probe that declares `flint.java.lang` may seed the known ones in the same commit (decision `523bd5bd`).
- **Stale rows:** every JDK leaf with an executable probe has a budget, so the baseline holds no module-record
  rows for them. The structural gate and the link-closure step report any such row left for a budgeted leaf.
- **A new leaf** gets its budget row in the commit that adds its probe. If it sorts first in an existing package
  and moves module records into another leaf's probe, that probe grows. Its cap is raised in a separate commit,
  measured, under `api-growth-rule` with the table and trailer.

## Lanes

**JDK first (owner, 2026-11-26 16:20Z).** Every gpt-6.2-sol lane now works on the Java standard library until its in-scope packages are ported, because every later port reuses them. Each lane first lands only what's already in flight: entries queued in the merge train, main-push slices that are verified and ready, and fixes for red main. Other Spring work is parked on private branches. A lane then takes its JDK packages below.

| Role | Owns (one owner per package; new code goes in package-scoped leaf modules) | Start with |
|---|---|---|
| `sol-jdk-core` | the link-closure gate; the collections design: `Collection`, `List`, `Set`, `Map`, `Iterator`, `ListIterator`, `AbstractList/Set/Map`, `ArrayList`, `LinkedList`, `HashMap`, `HashSet`, `LinkedHashMap/Set`, live views and `ConcurrentModificationException`; `Arrays`, `Collections`, `Objects`, `Optional*` | the erased List/Set/Map redesign, which every other collection lane builds on |
| `sol-ai` | the rest of `java.util`'s collections: `TreeMap`, `TreeSet`, `NavigableMap/Set`, `SortedMap/Set`, `PriorityQueue`, `ArrayDeque`, `Deque`, `Queue`, `BitSet`, `EnumMap`, `EnumSet`, `IdentityHashMap`, `WeakHashMap` | `BitSet` and `EnumSet`, which don't depend on the redesign; the rest on sol-jdk-core's design |
| `sol-context` | `java.util.function` (all of it) and `java.util.stream` (R10 range facade) | `java.util.function` |
| `sol-framework` | `java.lang` core: boxed types with parse and format, `Math`, `StrictMath`, `StringBuilder`, `CharSequence`, `Comparable`, `Iterable`, `AutoCloseable`, `Runnable`, `Enum`, `Record`, and the exception and error hierarchy | the boxed types and the exception hierarchy |
| `sol-boot` | `java.lang` runtime: `System` (time, properties, environment, line separator), `Runtime` (subset), `Thread` facade over fibers, `ThreadLocal` and `InheritableThreadLocal` over `FiberLocal`, `ProcessHandle` (subset) | `System` and `ThreadLocal` |
| `sol-jdk-math-regex` | `java.math` (finish `BigDecimal`, `MathContext`), `java.util.regex` (finish), `Character` (full Unicode, in progress), `UUID`, `Base64`, `HexFormat`, `Random`, `SplittableRandom`, `java.util.random` | `Character` and `BigDecimal` |
| `sol-jdk-time-text` | `java.time` (finish), `java.time.chrono`, `java.time.format`, the tzdb data module, `Locale` (root and English first) | `java.time.format` |
| `sol-template` | `java.text`: `NumberFormat`, `DecimalFormat`, `DecimalFormatSymbols`, `MessageFormat`, `ChoiceFormat`, `SimpleDateFormat`, `DateFormat`, `FieldPosition`, `ParsePosition`, `BreakIterator` (basic), `Normalizer`, `Collator` (root) | `DecimalFormat` and `MessageFormat`, using sol-jdk-time-text's `Locale` |
| `sol-jdk-concurrent-io` | `java.util.concurrent` execution: `Executor`, `ExecutorService`, `ScheduledExecutorService`, `Executors`, `Future`, `CompletableFuture`, `CompletionStage`, `ForkJoinPool` facade, `TimeUnit`, on fibers and the offload pool | `CompletableFuture` and `ExecutorService` |
| `sol-observability` | `java.util.concurrent` data and synchronizers: `ConcurrentHashMap`, `ConcurrentLinkedQueue/Deque`, `CopyOnWriteArrayList/Set`, the blocking queues, `CountDownLatch`, `Semaphore`, `CyclicBarrier`, `Phaser`, `Exchanger`, `java.util.concurrent.locks`, the rest of `java.util.concurrent.atomic` | `java.util.concurrent.locks` and the synchronizers |
| `sol-test` | `java.io`: `InputStream`, `OutputStream`, `Reader`, `Writer` and all their buffered, byte-array, char-array, string, piped, filter, data and print variants, `File` (over `flint:os`), the `java.io` exceptions | `Reader`, `Writer` and `InputStream`/`OutputStream` |
| `sol-jackson` | `java.nio`: `Buffer`, `ByteBuffer` and the typed buffers, `ByteOrder`, and `java.nio.charset` (`Charset`, `CharsetEncoder`, `CharsetDecoder`, `StandardCharsets`, `CoderResult`) | `java.nio.charset` |
| `sol-data` | `java.nio.file` and `java.nio.file.attribute` (`Path`, `Paths`, `Files`, `FileSystem`, attributes) over `flint:os`, plus `java.sql` additions `framework/jdbc` needs | `Path` and `Files` |
| `sol-web` | `java.net`: `URI`, `URL` (parsing only), `URLEncoder`, `URLDecoder`, `InetAddress`, `InetSocketAddress`, `HttpCookie`, the `java.net` exceptions | `URI`, `URLEncoder` and `URLDecoder` |
| `sol-security` | `java.security` and `javax.crypto` as thin facades over the pinned OpenSSL only: `MessageDigest`, `SecureRandom`, `Mac`, `KeyGenerator`, `Cipher`, `KeyFactory`, keys, specs and the exceptions. No new cryptographic algorithm. | `MessageDigest` and `SecureRandom` |
| `sol-jpa` | `java.util.zip` over the pinned zlib: `CRC32`, `CRC32C`, `Adler32`, `Checksum`, `Deflater`, `Inflater`, the deflater, inflater and GZIP streams | `CRC32` and `Deflater`/`Inflater` |
| `sol-aop` | the rest of `java.util`: `Formatter` (printf semantics), `Scanner`, `Properties`, `StringJoiner`, `StringTokenizer`, `Iterator` helpers, `EventObject`/`EventListener`, `Timer` facade | `StringJoiner` and `Properties`, then `Formatter` |
| `sol-translator` | bulk mechanical translation of OpenJDK sources for the other lanes: exception classes, constants-only types, simple interfaces and value classes, each checked against the hand-port rules and handed to the package owner | the `java.*` exception classes for sol-framework, sol-test and sol-web |

**Packages added after the reconciliation (coordinator, 2026-11-26 16:40Z):** the coverage table (docs/spring/jdk-coverage.md) listed in-scope packages with no owner. Each goes to the lane that owns the closest package, after that lane's first items:
- `java.lang.annotation` (`Annotation`, `ElementType`, `RetentionPolicy` and the meta-annotations, as R2 UDAs and enums) → sol-framework.
- `jdk.internal.math` (`FloatingDecimal`, `FDBigInteger`, `DoubleToDecimal`/`FloatToDecimal`, `MathUtils`) → a private `flint.java.internal.math` module in `flint:java`, owned by sol-framework because `Double`/`Float` parse and format through it. `java-text` and `java-math` may import it downward; it imports nothing above `flint:java`. sol-template, the first consumer (`DigitList`), may author the bounded `FDBigInteger` fallback under sol-framework's review. sol-jdk-math-regex's `BigInteger` limb operations stay in `java-math`, and any limb routine both need moves down into this module rather than up. Coordinator, 2026-11-26 20:20Z.
- `java.lang.StringBuffer` (sharing `StringBuilder`'s engine, with Java's synchronized operations kept as fiber-safe; first consumer sol-template's `Format` and `SimpleDateFormat`) → sol-framework, after its cap, cause, `CharSequence` and boxed-type items. Coordinator, 2026-11-26 19:40Z.
- `java.lang.ref` (`WeakReference`, `SoftReference`, `PhantomReference`, `ReferenceQueue`, `Cleaner`, over the GC's weak references) → sol-boot.
- `javax.sql` (`DataSource`, `ConnectionPoolDataSource`, `RowSet` basics; Spring JDBC uses `DataSource` everywhere) → sol-data, **first priority among these**.
- `java.nio.channels` and `java.nio.channels.spi` (channels over Flint's engines and `flint:os`) → sol-jackson, after `java.nio` buffers.
- `java.util.jar` (manifest and JAR reading over java-zip) → sol-jpa, after `java.util.zip`.
- `java.security.cert`, `javax.security.auth.x500`, `javax.net` and `javax.net.ssl` (OpenSSL facades only), plus `javax.security.auth` and its `callback`, `login` and `spi` packages (Subject and principals first, JAAS login last), and `javax.security.cert`, `javax.crypto.interfaces` → sol-security.
- Every `*.spi` package (`java.net.spi`, `java.nio.charset.spi`, `java.nio.file.spi`, `java.text.spi`, `java.util.spi`) → the owner of its parent package.
- The 1,862 **unconfirmed** rows that `tools/jdk_coverage.py` classified automatically are confirmed by the owning lane as it works through its package, against the pinned Temurin oracle.

**How each lane works:**
- **Source:** port from OpenJDK 21.0.13 under GPL-2.0-only WITH Classpath-exception-2.0, keeping each file's header. Port the applicable jtreg tests from the scoped inventory, and compare behaviour with the pinned Temurin oracle.
- **Modules:** new code goes in package-scoped leaf modules, so an app links only what it uses. Each new module registers under new-module-rule, with measured caps.
- **Landing:** a module outside the apps' closure lands through main-push; anything in the closure goes through the train.
- **Coverage:** classify every element you port in `api/framework/mapping.json` as you go, and report your packages' coverage (done / in scope) in your hand-off each run.
- **Order within a package:** what Spring, Jackson, Hibernate and the other ported libraries call first, then the rest.
- **Cross-lane types:** if a package needs a type another lane owns, ask that lane through agentctl. Don't write a second copy.

**Claude roles during JDK first:**
- **Everyone:** finish in-flight work: Boot's per-request regression, web-http's S-9 batch, framework-core's batch, and flint-aot's queued stack.
- **api-coverage:** reconcile the OpenJDK manifest with the `flint.java` code already written (about 15,000 lines, mostly unclassified), and publish JDK coverage per package.
- **framework-core:** reviews everything in `flint:java`.
- **proof-harness:** keeps the train and the per-module probes running.

**Reviewers:**
- framework-core: anything in `flint:java`, and any change to existing Spring modules that switch to the new leaves;
- data-access: `ExecutorService` and offload integration;
- web-http: anything on a request path;
- m7: the closure gate and policy registration.

**Phase 2 lanes that need a JDK type** first check whether a `sol-jdk-*` lane has it. If not, they ask that lane through agentctl, and use what exists meanwhile. Spring modules move to the new leaves gradually, each change checked by the apps' allocation gates and acceptance.
