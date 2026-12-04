# Mechanical Spring translator

`flint port-spring` generates a D source candidate and an API mapping fragment for a pinned Java declaration. The owning port lane reviews both files before applying them. The translator matches declarations to `flint api extract` manifests and uses rulebook v2.

The optional C helper builds independently of the Flint CLI. CMake verifies the MIT-licensed tree-sitter runtime and generated Java grammar archives against pinned SHA-256 digests.

```sh
cmake -S tools/port-spring -B .flint/port-spring
cmake --build .flint/port-spring
flint api fetch jakarta-persistence
flint port-spring --project jakarta-persistence --tag 3.2.0 \
  --type jakarta.persistence.FieldResult --module flint.jakarta.persistence \
  --output .flint/field-result
```

The output directory must be new. It receives one D module and `mapping.json` with exact entries for deferred declarations. Identical existing ports are left alone. Changes to existing ports require `--replace-ported`, and the owning lane reviews the proposed replacements. Use `--json` to read both without creating files. Use `--helper` for a helper built at a different path and `--cache` for the same cache override used with `flint api fetch`.

This slice supports public top-level annotations with primitive, string and class-token fields, scalar and array defaults in the supported literal forms, and explicit JDK meta-annotation imports. It moves `value` first, uses `ClassRef` for Java class tokens under R4, and applies R19 to D keyword names. The CLI reports Java `@Inherited` for AOT review. Unsupported types, default expressions and annotation metadata produce a diagnostic before any candidate is written. The slice accepts Apache, MIT and BSD source ports covered by the licence matrix. EPL source translation requires destination-package support.

A custom meta-annotation with no attributes can become a D UDA on the struct. Its exact mapped symbol must already be in the destination D module. The CLI checks the Java import scope and declaration order against the pinned manifest before emitting the markers. Custom metadata with arguments or on annotation members requires a separate translation.

Java `@Deprecated` on an annotation or attribute becomes D `deprecated` on the corresponding struct or field. The warning includes a literal `since` version, a `forRemoval = true` notice, and the replacement hint from the adjacent Javadoc `@deprecated` tag when supplied.

For a class-valued attribute, `void.class` and `X.class` with the exact declared bound `Class<? extends X>` become `ClassRef.init`. The CLI verifies the sentinel against the pinned declaration and names it in the proposed R2/R4 mapping note. Other class literals require a separate translation.

An annotation can use an enum that already maps to its destination D module. The CLI checks the field type and each default against the pinned manifest and uses the exact mapped D symbols for the enum and constants. It resolves fully qualified names, explicit Java type and static imports, and unambiguous on-demand imports from known manifest scopes. R15 enums require a separate translation.

Nested annotation fields and arrays use the same reference lookup and require an exact R2 mapping to the destination module. A zero-argument default uses the nested struct's `.init` when every Java attribute has a default. A single enum constant supplied as `@Nested(CONSTANT)` or `@Nested(value = CONSTANT)` initializes the mapped first field when every other attribute has a default. The CLI resolves the field type using the nested declaration's imports and the constant using the imports at the use site. A required array field uses D's default initialization, and an explicit Java empty array uses `[]`.

Public top-level enums keep Java constant order. The R20 method slice recognizes one public instance method that checks an enum argument with Spring's `Assert.notNull` and returns the lesser ordinal through a conditional expression. It emits a same-module UFCS function whose receiver is named after the enum (`Access cap(Access access, Access maxPermitted)`), or `receiver` when that name is the Java parameter's; a D keyword takes R19's underscore. D rejects a null argument at compile time under R5 and R20. Constants with arguments or class bodies, other method bodies, fields and implemented interfaces require separate translations.

The R8 exception slice accepts a public subclass of Spring's `TransactionUsageException` with one public `String` constructor whose body is exactly `super(message)`. The CLI checks the base class and its constructors against the pinned manifest and existing mapping. It emits a D constructor in `flint.transaction` that preserves the message and caller location. A checked `@SuppressWarnings("serial")` has no effect on the D declaration. Other exception hierarchies and constructor shapes require separate translations.

The R3 marker interface recipe accepts a public top-level interface with an empty body and one parent, Spring's `Ordered`. The CLI resolves the parent through the pinned manifest and requires the exact ported mapping to `flint.core.Ordered`. A DMD and LDC golden verifies that the mapped parent is a D interface and that the generated subtype preserves inheritance.

The R1 constant-holder recipe accepts a public final class with one private empty constructor and public static final `String` fields initialized by supported literals. The draft uses a final D class with a disabled constructor and `enum string` fields. Configuration keys beginning with `spring.` and constant expressions require separate translation rules.

## Generated regions and provenance

The emitted declarations sit in one generated region:

```d
// port:generated port-spring/1 spring-framework@v7.1.0 org.springframework.transaction.InvalidIsolationLevelException sha256:<hex>
class InvalidIsolationLevelException : TransactionUsageException
{ ... }
// port:end
```

The marker records the porter output version (`porterVersion` in `flint_tool.api.portspring`), the pinned upstream and the Java type, so the gate can regenerate the region, and the SHA-256 of the region's text without its `// port:body <element-id>` ... `// port:end-body` regions. A lane fills only those body regions; any other edit fails gate (d) until the porter rule or the type's port plan changes and the region is regenerated. Proposed mapping rows carry `"generated": "port-spring/<N>"` (agreed with api-coverage, 2026-11-27). Bump the version whenever any shape's output changes. A type in a module whose path takes R19's keyword underscore (`flint.ai.template_`) cites R19 on its type row.

## The correctness gate

`python3 tools/gates.py --gate porter` (or `tools/porter_gate.py`) proves the porter against the hand-ported corpus (docs/spring/phase2/porter-plan.md, M1). It builds the Go porter (`tools/porter`) into `.flint/bin/flint-porter` and runs `flint-porter gate` with the same options; every check below runs in Go, concurrently, in about a sixth of the Python gate's time. On 2026-12-02's main the Go gate gave the Python gate's per-type and per-element results and the same 171 failures (the Python gate stays behind `--legacy-python`, deprecated). `flint-porter --helper H --cache C --compare [--only TYPE] [--json F]` is skeleton mode's comparison alone, and `flint-porter gate --only TYPE` runs every shape for those types and reports their baseline entries (development; never a pass):

- **(a) Determinism.** Every corpus type is ported twice, the second time in reverse order under another locale and time zone, and the outputs must match byte for byte. Every committed generated region is regenerated at its recorded request and must match.
- **(b) Corpus reproduction.** Every hand-ported public top-level type with an exact mapped type row is offered to the porter. An accepted declaration must propose no mapping change. It is spliced into a copy of the module that declares the hand port, and `gate/porter_describe.d` prints both declarations' compile-time API on DMD and on LDC: kind, visibility, UDAs, deprecation, bases, member types with their parameter defaults, function attributes, field initializers and enum values. The descriptions must match. The owning package's unit tests (`dub test :<package>`) then run against the spliced tree on both compilers. A failure counts against a splice only when the unspliced tree passes.
- **(d) Generated regions** keep their digests.

Rejected types are unsupported, not divergences, and are published with their reasons. A divergence fails unless `api/porter-baseline.json` lists it with a reason. That list only shrinks, and the reproduced count per shape only grows (`--write-baseline` refuses a new divergence). The report at `artifacts/porter/report.json` gives the reproduction rate per Java kind and per shape. The gate needs `flint`, the helper, the pinned source caches of every upstream (`flint api fetch --cache <absolute dir>`), DMD, LDC and DUB, and exits 2 when one is missing. `--no-tests` and `--only <type>` are for development and never pass the gate.

```sh
python3 tools/measure_queue.py hold -- python3 tools/gates.py --gate porter \
  --flint .flint/bin/flint --helper .flint/port-spring/flint-port-spring --cache "$PWD/.flint/cache/api"
```

### R6 accessors, per element

`accessors.py` handles trivial Java getters (`return this.f;`) and setters (`this.f = p;`) of instance fields. It derives each D member by fixed rules, without reading the hand port:
- the Java name (R19 for D keywords) and visibility;
- `override` when a superclass in the pinned manifests declares the same method, and `final` for a Java `final` method;
- the D type through the mapping rows: R5 for nullable strings, boxed values and `Optional`; R23 for `Object`. `List`, `Set`, `Collection` and `Map` become the ported JDK types `List!T` and friends, a ported dependency with no rule (R10). An accessor over an excluded type (such as `ClassLoader`, `jvm-runtime`) is excluded with it, citing the type's exclusion;
- the function attributes recorded in the type's port plan under `"accessors": {"getter": [...], "setter": [...]}`, none when absent;
- a body over the field's Java name, or `name_` when the field would collide with a method name;
- the mapping row: `ported`, or `adapted` with the rules applied.

The gate offers it every trivial accessor of a hand-ported class whose row is ported or adapted with a D symbol. The derived member replaces the hand member in a copy of the declaring module, and `porter_describe.d` must print the same member lines on DMD and LDC. The rows must also agree. If the derived body doesn't compile against the hand class, an `assert(0)` body is used for the API comparison and the element counts as a body divergence. The reproduced count is the `r6-accessor` floor, and divergences are listed per element under `"accessorDivergences"` in `api/porter-baseline.json`. Both only move one way. Accessors the rules reject (an unmapped type, `Class<?>` under R4, Java `char`, type variables, an ambiguous hand overload) are reported as unsupported.

```sh
python3 tools/port-spring/accessors.py --helper .flint/port-spring/flint-port-spring --cache "$PWD/.flint/cache/api" \
  --compare --json artifacts/porter/accessors.json      # compiles: run under hold
python3 tools/port-spring/accessors.py ... --yield      # deferred trivial accessors the rules derive
python3 tools/port-spring/accessors.py ... --render 'org.springframework.http.ResponseCookie#getDomain()'
python3 tools/port-spring/accessors.py ... --seed-plan artifacts/porter/accessors.json
```

`--seed-plan` records, per type and accessor kind, the attributes every hand accessor of that kind shares, so attributes become lane-owned plan data. A lane's existing entry wins. `test_accessors.py` covers detection, the type and row rules, plan attributes and splicing.

### Pure-bean classes, whole types

`bean_types.py` takes the hand-ported classes whose methods are all trivial accessors and derives the whole D class by fixed rules:
- the header: `abstract` or `final`, and the superclass and interfaces through their mapped D symbols (Java's `Throwable` and `Exception` are D's own, R8);
- one private D field per Java instance field, named and typed as the accessors are, with a literal initializer when Java has one. A private `serialVersionUID` is dropped;
- each constructor whose body is an optional `super(...)` or `this(...)` call over parameters and literals, then assignments of parameters or literals to its own fields. A `Throwable` subclass follows R8's D convention: every constructor also takes `string file = __FILE__, size_t line = __LINE__` and is `pure nothrow`. `this(...)` forwards `file, line`, and `super(...)` uses the landed D base constructor that adds `file, line` to the Java arguments, with a `null` cause where the base takes one. The base's overloads come from its API description;
- every accessor from `accessors.derive`, with `override` also where Java says `@Override` and the landed D base chain declares the name;
- the rows: the class `ported`, each constructor `ported` or `adapted` with its parameter types' rules, and each accessor's row.

The gate splices each derived class over the hand class, adding a selective import for any rulebook type the module lacks (`Nullable`, `List`, `Any`). It compares the class's non-private API on DMD and LDC, since R24 leaves private fields to the port, compares the rows and runs the owning package's tests. The reproduced count is the `bean-class` floor, and divergences are listed per type under `"beanDivergences"`. Both move only one way. Classes with nested types, generics, static members, non-private fields or constructor bodies that compute (a message built from parameters, an `Assert` call) are rejected and left to M4. `test_bean_types.py` covers detection, the derived class, R8 constructors, imports and the API filter.

```sh
python3 tools/port-spring/bean_types.py --helper .flint/port-spring/flint-port-spring --cache "$PWD/.flint/cache/api" \
  --compare --json artifacts/porter/bean-types.json     # compiles and runs package tests: run under hold
python3 tools/port-spring/bean_types.py ... --render org.springframework.transaction.InvalidTimeoutException
```

### Skeleton mode, every declaration

`skeletons.py` declares a whole Java class or interface in D: the header, fields, constructors and methods with their D signatures, DDoc from the Javadoc's main description, and the mapping rows. A body is derived where a mechanical shape covers it (trivial accessors, constructors that only forward and assign). Every other body is a marked region that the lane fills:

```d
int increment()
{
    // port:body org.springframework.example.Counter#increment()
    assert(0, "port:body org.springframework.example.Counter#increment()");
    // port:end-body
}
```

`assert(0)` compiles in every attribute context, including `pure nothrow @nogc` and a constructor whose D base has no default constructor. It fails loudly until the body is written, and the element's row stays deferred until then. The signature rules are the accessors' (R5, R10, R19, R23), plus:
- visibility as in Java (`package` for package-private); `static`, `abstract` and `final` as in Java; `override` where a Java superclass declares the method, or Java says `@Override` and the landed D base chain declares the name;
- `throws` clauses are dropped (R8), and `@Deprecated` becomes `deprecated`;
- an override or interface implementation takes the D base's own parameter and result types where they differ from the porter's only in byte signedness or parameter storage classes: flint.java.io's hand streams take Java's `byte[]` as `scope ubyte[]` or `scope const(ubyte)[]` (their rows cite R26), so a generated `PipedInputStream.read(byte[],int,int)` is `override int read(scope ubyte[] b, int off, int len)` and its row cites R26 too. The body translator leaves such a body to the lane, because Java's signed byte arithmetic would change sign over `ubyte` (`basesig.go`). The base's signatures are read from its D description, without the batch's overlay when the overlay doesn't compile;
- a `Throwable` subclass's constructors take R8's `file, line` pair and are `pure nothrow`, and a `@Nullable String` message stays a plain `string` (R26, also in `bean_types.py`). Where Java declares both `(..., String)` and `(..., String, Throwable)`, the Go porter adds R8's `(..., string msg, typeof(null), file, line)` overload, so `new X(msg, null)` picks the cause form (`r8null.go`);
- `equals`, `hashCode` and `toString` keep their names (R11), with `mixin JavaObject;` when the class declares `equals` or `hashCode`;
- an interface's default methods are declared in the interface and carried, with their bodies, by `mixin template Defaults` (R3). A class mixes in each interface it implements directly whose D declaration has `Defaults` (or, before the interface lands, whose Java declaration has default methods). An interface whose plan kind is `abstract class` becomes one (deviation D-3);
- a `public` or `protected` `final` instance field becomes R24's `final` accessor over a private `name_` field, a non-final one stays a D field, and a `static final` field with a literal initializer becomes an `enum`. With the body translator (`--translate-bodies`, `--oracle`, `--body-yield`), so does one of a primitive or `String` type whose initializer is another constant expression (B33; the helper's `--bodies` gives each field initializer as `=<name>`);
- a field initializer that isn't a literal, or an initializer block, makes every constructor body a marked region, since Java runs them there;
- a non-accessor method's function attributes come from the type's port plan under `"methods"`, keyed by the Java signature (`"applyRelativePath(String,String)": ["pure", "nothrow"]`): a hand port's mechanical body often carries `pure nothrow @nogc` that no rule can infer from the Java declaration. Accessors read their own `"accessors"` entry the same way. In the Go porter a constructor's entry (`"<init>(long,double)": ["nothrow", "@nogc"]`) replaces its attributes, R8's `pure nothrow` included (`planattrs.go`). The gate's report gives the hand attributes (`handAttributes`) of each element that differs only in them;
- a declaration with a code line over 120 columns is laid out by the pinned dfmt itself (`LayOut`, `wrap.go`), so a formatter pass never edits a generated region and D-Scanner's 120 columns hold. Where dfmt's own layout still passes 120 columns (RSAPrivateCrtKeySpec's nine-parameter constructor comes out at 121), the member is wrapped by the comma rule (after the last `, ` within 100 columns, continued 8 columns deeper) between `// dfmt off` and `// dfmt on`. Without `.tools/bin/dfmt` the comma rule applies. The lines a lane wrote between `port:body` markers are never laid out: they stay verbatim (P3, 2026-12-03; the comma rule once cut a hand body's trailing comment at its comma).

A member the rules can't declare yet (a generic method, varargs under R7, an unmapped type) is left out with a `// port:pending <element id>: <reason>` line, so the rest of the skeleton stays usable. Generic types and unmapped bases are rejected.

**R13, nested types (emit mode, P4).** A public or protected nested class, interface or constants-only enum is emitted with its outer type, in the same region:
- a static nested class is a `static` nested D class with the same name, a nested interface or enum a nested D interface or enum (R15's constants-only case, `ported`), an inner class a D nested class; rows name the D symbol through the outer type (`flint.java.security.keyrep.KeyRep.Type`), and the batch predicts that row so other types can use it;
- a nested type of a generic type is hoisted to module level as `<Outer><Name>` and aliased back inside the template (`alias Entry = BoxEntry;`), with R13 on its row; an inner class of a generic type stays pending;
- private and package-private nested types, annotations, records, enums with fields or methods, serialization proxies (`readResolve`/`writeReplace`: Certificate.CertificateRep), nested types already ported by hand (Provider.Service, PSource.PSpecified) and the nested types of a type whose port plan says `"nested": "pending"` stay `// port:pending <id>: a nested <kind> (R13)`. KeyStore, DrbgParameters and Spring's BeanRegistry use that plan option until a cap decision: emitting their nested types raises keystore/type from 169 to 538 templates and drbgparameters/type from 476 to 10,577 bytes (O3), past the porter's cap rule, and BeanRegistry's would change flint:beans, which the apps link. A nested type whose derivation fails is pending with the reason; one the compile check points into is dropped alone (`... (R13): does not compile (dmd): ...`), and the gate's regeneration reads that line back;
- types are spelled and imported through their outermost type, a simple name finds the member types a type inherits from its supertypes (JLS 8.5), and a nested type's oracle replays follow its outermost type at module level, where the runner finds them.

The gate offers it every hand-ported class and interface. Each skeleton is spliced over the hand type, with selective imports for the mapped types, rulebook types and `JavaObject` the module lacks, and both are described on DMD and LDC. A member is reproduced when its description lines (all overloads of its D name, without the overload index) match and its row agrees. A type is reproduced when its whole non-private API matches and nothing is pending. Bodies don't affect the API, so package tests don't run for this shape. When a module with several spliced types doesn't compile, each type is retried alone, and a hand type the compiler can't describe is rejected. The reproduced element count is the `skeleton` floor. `"skeletonDivergences"` lists the number of divergent elements per type, and a new type or a higher count fails. `test_skeletons.py` covers the declarations, mechanical and marked bodies, pending members, R3, R8/R26, R11, R24, imports and the API comparison, and compiles a skeleton on DMD and LDC to check that a marked body fails with its element id.

```sh
python3 tools/port-spring/skeletons.py --helper .flint/port-spring/flint-port-spring --cache "$PWD/.flint/cache/api" \
  --compare --json artifacts/porter/skeletons.json      # compiles: run under hold
python3 tools/port-spring/skeletons.py ... --render org.springframework.transaction.support.DefaultTransactionStatus
python3 tools/port-spring/skeletons.py ... --yield      # deferred classes and interfaces the rules can declare
```

#### Emit mode: modules lanes fill and land

`--emit` generates the D modules for a batch of Java packages (their deferred public classes and interfaces) or type ids, all together:

```sh
python3 tools/port-spring/skeletons.py ... --emit org.springframework.util --emit org.springframework.core --output .flint/draft
python3 tools/port-spring/skeletons.py ... --emit org.springframework.util --in-place                  # a draft in the tree
python3 tools/port-spring/skeletons.py ... --emit org.springframework.util --in-place --strip-pending  # what lands
```

How a batch is built:
- **Names.** Each type is named by R1, so a type in the batch can use another before either lands. A type the batch can't generate loses its predicted name, and the types that use it drop out with it.
- **Destination.** Each type goes into its package's D module. That's an existing module's file (a type it already declares by hand is refused: map its rows instead, or `--adopt` it when the rules derive it whole; see "Hand types the porter could complete" below), or a new file in the source root of the nearest parent module, written as `package.d` when the module has children. A new file carries the first Java file's header, the `Ported from` marker naming every source file, the licence line and the modification notice. Only `port-source` upstreams are accepted.
- **Regions.** Each type is one `// port:generated port-skeleton/1 <upstream> <type> sha256:<digest>` region. Re-emitting replaces the regions and keeps every body a lane wrote between its `port:body` markers. Missing selective imports go after the module's existing imports. A selective import from a package module (an aggregate such as `flint.java.util`, left from before the leaf split) doesn't count as importing a name: the leaf import is added, and the aggregate import keeps only names the module's code still uses and no other import brings in, or goes.
- **Dependencies.** A type needing a module its DUB package doesn't depend on is refused.
- **D facts.** Base constructors, the base chain's members and which interfaces declare `Defaults` are read with the batch's own output overlaid. The derivation repeats until the output stops changing, so regenerating from the committed tree gives the same text.
- **Compile check.** Every emitted module is compiled against its package on DMD and LDC. A type that compile errors point into is left out and the batch generated again. Nothing is written while an error remains.

Placeholders never land (coordinator, 2026-11-27). A draft holds `assert(0)` placeholders and writes no mapping rows. Once the lane has written the bodies it can, `--strip-pending` leaves out every member whose body is still a placeholder and lists it as `// port:pending <element>: the body is not written yet (--strip-pending)`. That member's row stays deferred, the way hand ports treat unported members:
- If every constructor of a class is left out, the class gets `@disable this();`, since D's implicit constructor would be API that Java doesn't have.
- An unwritten R3 default leaves the interface along with its `Defaults` body.
- A Java override whose D base chain doesn't declare the method (the base's member was stripped, or its hand port leaves it out) is left out too, as `overrides <name>, which the D base chain does not declare`: a D `override` would override nothing (`Signature.clone` once `SignatureSpi.clone` is stripped).
- A class that no longer compiles because of a stripped member (an interface method it must implement) is left out. Its draft region stays and is reported under `keptRegions` until its bodies are written.

Then `--in-place` writes the rows for every declared element whose body is derived or written. Each row carries `"generated": "port-skeleton/1"`. A hand row that is ported or adapted is never replaced. The gate's corpus skips rows with porter provenance, so generated types never count as reproducing themselves.

The porter gate fails on any `port:body` region that still holds its placeholder, anywhere in the tree (this also runs with `--digests-only`). It regenerates every committed `port-skeleton` region from the tree with the bodies its file holds, and fails on any difference, naming the first differing line. Pipeline output regenerates exactly: a file whose regions carry `port:translated` bodies or `port:oracle` replays, and every JDK region, regenerates with the body translator, restricted to the bodies the regions carry as translated (the others are refused inside the derivation, as the compile check and the oracle refused them), and with each replay written from its committed golden without running Temurin or a runner; a missing or stale golden (another Java digest, receiver constructor or observers) gives no replay, so the region fails. A region that can't be regenerated as one compilable batch yet is listed under `"regenerationBlocked"` in `api/porter-baseline.json`, with the reason; that list only shrinks, and a listed region that regenerates as committed again fails until its entry goes.

#### Hand types the porter could complete

A hand-declared type that the emit refuses (`... already declares X by hand; classify its rows instead`) takes one of two routes (workstream P2, 2026-12-03):
- **Fully derivable:** `flint-porter --adopt TYPE` replaces the hand declaration by the generated region when nothing is pending and the skeleton compiles beside the module; from then on the gate regenerates it.
- **Partly hand-designed** (an engine, a deviation; P4): `--adopt TYPE` falls back to adopting the type with its whole hand body as the region's `port:hand` block (below). The porter then owns the declaration and generates only what the block doesn't declare; the hand doc comment stays above the region, and no row changes. It is refused unless the type sits in its R1 leaf, its generated header (kind and bases, from the port plan) matches the hand one, and the region describes exactly as the hand type on DMD and LDC. `java.io.FileDescriptor`, `java.time.Clock` and `java.lang.Runtime` (E4's os.file, os.clock and os.runtime engines) are adopted this way.

#### Hand members in generated regions (`port:hand`, P4)

A generated type may carry D-only members, helpers and engine hooks, in one block of its body:

```d
    // port:hand java.io.FileDescriptor
    private int fd_ = -1;
    package(flint.java.io) void closeAll(scope void delegate() @safe release) { ... }
    // port:end-hand
```

Re-emitting keeps the block verbatim, like a `port:body` region; the region digest leaves it out, and the gate regenerates the region with it. The block is the type's D design: a Java field, method, constructor or nested type of a name the block declares is not generated (its hand row stays), and Java's private instance fields are not generated beside it. Members a lane added to a region outside any marker that Java doesn't declare are moved into the block on the next emit instead of being dropped.

Port plan entries may also record a hand design the porter follows:
- `"interfaces"`: the D base list's interfaces as Java types, replacing Java's (`[]` for Clock, which doesn't implement the unported InstantSource; `["java.util.Comparator<String>"]` for E2's Collator);
- `"state": "hand"`: the private state is hand-designed (RuleBasedCollator's collation tables), so a private instance field the porter can't declare is pending instead of refusing the type;
- `"oracleSamples"`: static factory calls with literal arguments that sample a D value type (`getInstance("USD")` for Currency);
- `"nested": "pending"`: the type's nested types stay pending instead of being emitted under R13.

### JDK mode

OpenJDK types (the upstream whose licence-matrix entry is `openjdk`) follow the JDK's own layout from [jdk-port.md](../../docs/spring/phase2/jdk-port.md):
- **One leaf module per type (rule 1).** `java.security.spec.KeySpec` goes to `flint.java.security.spec.keyspec`; a D keyword takes R19's underscore (`flint.java.lang.long_`). The leaf sits beside its package module, which re-exports it with `public import <leaf> : <Name>;`. A new package module is a `package.d` holding only the re-exports. A type that the package module or a sibling module already declares by hand is refused, even when its type row is still deferred (`java.io.Writer`).
- **Licence.** OpenJDK is a GPL-2.0-only WITH Classpath-exception-2.0 source port. The Java file's own header carries the licence, followed by the `Ported from` marker and the modification notice. A port lands only in a DUB package whose `dub.sdl` declares the same licence: GPL-CE into `flint:java*` only, and Apache, MIT and BSD ports never into those packages.
- **Rules.**
  - Java `char` is `wchar` under R14 (one UTF-16 code unit), in `java.*` and `javax.*` types only.
  - A trivial getter of a JDK type without a plan entry is `const pure nothrow @nogc` (rule 6), the attributes every reproduced JDK hand getter carries.
  - HotSpot's compiler hints (`@IntrinsicCandidate`, `@ForceInline`, `@Stable`, …) and qualified annotations (`@java.io.Serial`) are ignored. So are `@jdk.internal.vm.annotation.Contended` (it pads fields onto their own cache lines in HotSpot's layout; a D port lays out its own storage) and `@jdk.internal.ValueBased` (it only drives javac's lint and HotSpot's synchronization diagnostics). Each ignored annotation is a `NO_EFFECT` entry of `Ignored` in `skeleton.go`, with its reason.
  - `java.io.Serializable` and `java.lang.Cloneable` leave the D base list (rulebook, "Exclusions").
  - druntime's `Throwable`, `Exception`, `Error` and `Object` are never imported.

`--yield --predict --project openjdk` reports the JDK alone. Emitting every JDK package in one batch takes about 6 minutes on venus (2026-12-02: 234 types, 809 elements with rows, no compile errors). The main remaining refusals:
- 126 types in Java packages with no `flint.java*` source root yet (`javax.crypto`, `javax.net.ssl`, …), which need a DUB package decision;
- 107 types whose base isn't mapped yet;
- 71 generic types.

Re-emitting after each landing maps more bases, so the yield grows with every round.

### Body translator (porter-plan M5)

`flint-port-spring --bodies <file>` prints every method and constructor body of a Java file as a tree-sitter syntax tree. Nodes are `{"k": kind, "f": field, "x": text, "c": children}`, keyed by the declaration's line and name as `--describe` reports them. The Go porter's `tools/porter/internal/body` translates those trees one rule at a time. The rules are B1–B21 in the rulebook's "Body forms" section.

- **`flint-porter … --emit … --translate-bodies`** writes every body the rules cover as generated D. Each body opens with `// port:translated <element>: <rules>` and is laid out by the pinned dfmt. A body that calls a member of its class that isn't declared is dropped, repeating until nothing changes. A body that doesn't compile is refused on its own, without its type.
- **`--oracle`** (which implies `--translate-bodies`) refuses a translated body whose behaviour oracle fails. Goldens are recorded on the pinned Temurin and kept in `api/port-oracle/<upstream>-<tag>/<type>.json`. Each body gets a `@("port:oracle <element>") unittest` beside its type, and a runner executes exactly those unittests on DMD and LDC. A body the oracle can't check still lands when its member is otherwise fine, without a replay, and the summary lists it under `translatedBodies.noOracle` as `no oracle: <reason>`: a receiver no declared constructor can make (a D port whose constructors are pending), an abstract class's body that calls an abstract method or whose class is generic, parameters or results the oracle can't sample or compare (a non-null object result outside `results`, a multi-dimensional array), calls that block or crash the JVM, and constructors without declared observers. Its unittests are the lane's.
  - Reference parameters are sampled with `null`, typed as the module spells the type (`cast(Locale.Category) null`, `cast(ProviderService) null`), and with one object where the class has a public constructor over primitives and Strings that its D port declares and D doesn't declare the class abstract (`new:<type>(<params>)=<args>` in a golden; built on Temurin by reflection, and a construction that throws leaves its case out). An R23 `Object` parameter is `Any`: its null is `Any.init` and it is also sampled with a String (`Any.of("abc")`). A parameter whose D type is a value (a struct or enum: Locale, Currency, an R15 enum) has no null: it is sampled with the type's own public constants that its D port maps under their names (`static:java.util.Locale#US`, `Locale.US` in D) and with its port plan's `"oracleSamples"` (`call:java.util.Currency#getInstance("USD")`), never with null, and without samples the body has no oracle; a Java `x == null` test of such a type is refused by the translator. String samples holding a quote, backslash or line break are written with ordinary Java escapes, since javac reads `\u` escapes first. A nested parameter type loads by its binary name (`java.security.Provider$Service`). A case Temurin ends in `OutOfMemoryError` or `StackOverflowError` is the JVM's limit, not Java semantics, and is left out (`new int[Integer.MAX_VALUE]`).
  - The sampling and comparison rules beyond primitives and Strings are rows of `api/compiler/oracle.json` (ADR-037's tables-as-data rule):
    - `arrays`: an array of primitives or Strings is sampled as `null` and as each shape over its element's samples (empty, one element, several, a boundary pair; `[0,1,-1]` in a golden); an array of references as `null` and empty. A `null` array is recorded but not replayed (R26, as a `null` String), nor is an empty array whose Java outcome differs from the same case's with `null` (B32's `x is null` follows `null`). An array result is compared element by element (`isIdentical` for floating elements), a `null` one as empty, and one holding an object isn't compared.
    - `results`: a result of a listed type (`OptionalInt`, `OptionalLong`, `OptionalDouble`) is compared through its accessors' values or the exceptions they throw (`val:true|5`, `val:false|!java.util.NoSuchElementException`).
    - `interfaces`: a parameter of a listed generic interface (`List`, `Collection`, `Set`, `Map`, `Function`, `BiFunction`, `Supplier`, `Predicate`, `Comparator`, `Consumer`, `BiConsumer`) is sampled as `null` and each construction whose `when` fits its type arguments, spelled in Java as written and in D through the parameter's D type (`iface:java.util.List<java.lang.String>#java.util.List.of("a")` is `List!(string).of("a")`).
    - `receivers`: an abstract class's body that reads its object runs on a minimal concrete subclass made through the class's non-private constructor (a generated subclass on Temurin, `std.typecons.BlackHole` in D, typed as the class). A case that calls an abstract method (`AbstractMethodError`) leaves the body without an oracle. For such a receiver, or one made by a constructor that takes an array, a case whose constructor throws on Temurin is left out (`skipUnmade`). A constructor that takes an array makes a receiver only when no other declared one can. A result that is the body's own object (a fluent setter's `return this`) is recorded as `self` and compared by identity with the receiver (`selfResult`).
    - `r14`: an input passing a String with a lone surrogate is also recorded with U+FFFD in its place, the string D receives (R14), and the replay holds D to that twin's outcome; the lone-surrogate case is replayed through it.
  - A replay that crashes the runner (a null dereference) fails only its own body: the runner runs each body alone after a crash.
  - `natives`: a replay case that builds a sample whose objects call native code (a real `SecureRandom`, which needs OpenSSL) is written inside `version (FlintNativeOpenssl)`, as the hand tests that need OpenSSL are, so `dub test` without the natives skips it. The replay runner links the package's natives itself for such a replay: from the applied blocks under `tools/local_natives.py run --`, else from `tools/local_natives.py flags --package <pkg>`, which builds the same shims and writes no recipe. The oracle's result doesn't depend on how the run was started; when the natives can't be set up, the run stops with an EnvironmentProblem naming the version, never a body failure. (The pipeline's link-closure audit still needs `run --`.)
  - The replay asserts an exception with `threw!E(collectException(...))` (non-null and exactly `E`), so a body that throws nothing fails its case instead of crashing the runner. A case whose one-line assertion would pass 120 columns binds the call (and a returning case's receiver) to a local and splits long string literals with `~`; a replay dfmt still leaves long is written again with every long case's arguments and expected string in locals of their own. A replay that is still long gets `no oracle`, never a long line.
  - String parameters are sampled without `null`: a null D string is `""` (R26). A recorded case with a null String is not replayed, and the replay says so once; when Temurin threw `NullPointerException` for it, the member's row cites R26.
  - Each call runs on Temurin with a 5-second limit (`callTimeoutMillis` in `api/compiler/oracle.json`): a body that is still running then blocks, and it gets `no oracle: a call does not return ...`. A body whose call crashes the JVM gets `no oracle: the JVM exited while running it`, and the bodies after it are recorded in a new run. A deterministic list (`body.Blocking`, the `blocking` rows of `api/compiler/oracle.json`) never calls bodies that park without a permit (`LockSupport.park`, `parkNanos`, `parkUntil`, Unsafe's `park`), write a Thread's park blocker through Unsafe (`setBlocker`), or `wait`.
- **R28.** A translated call to a Java `protected` member of a same-package class that isn't a supertype goes through a forwarder, `OwnerAccess.member(receiver, args)`, and the type's region ends with the private abstract subclass that declares the forwarders it uses (`access.go`).
- **Engine bindings.** `api/port-plan/engine-bindings.json` (schema `flint.engine-bindings/2`, `api/compiler/schema/engine-bindings-2.json`; ADR-037 B2) binds a JDK-internal method that OpenJDK bodies call to a Flint engine function, and the translator resolves such a call like a mapped callee (B12, `bindings.go`). Each row is keyed by the internal method's Java id (`jdk.internal.misc.Unsafe#park(boolean,long)`, a sibling's own `java.io.FileDescriptor#sync0()`):
  - `"module"` is one D module in the tree, imported selectively; `"d"` is a function it declares (by name or fully qualified), a member of a type it declares (`WeakHandle.clear`), or a literal the call becomes (`true`, `null`);
  - `"args"` lists the D arguments, one item each: `"$N"` is the N-th Java argument counted from 1 and `"$0"` the Java receiver; a literal (`true`, `false`, `null`, a number, `{"long": 0}`, a string); `{"cast": T, "of": item}` (a Java type name or one the module declares); `{"call": name, "args": [...]}` and `{"name": name}` of what the module declares (`{"call": "LocaleId.of", "args": ["$2"]}`); `{"field": name}`, a field of the receiver. A receiver the arguments don't name is never evaluated, so bindings fit static helpers and JDK-internal singletons (`U.park(false, 0L)` → `["$1", "$2"]` → `parkCurrent(false, 0L)`). `$0` is `this` for an unqualified or `this.` call (refused in a static member), else the receiver variable or field, so per-object engines bind (`java.lang.Object#wait(long)` → `["$0", "$1"]`); Object's final `wait`, `notify` and `notifyAll` find a `java.lang.Object#...` row through any receiver. B27 (`synchronized`) enters and leaves the object through the `java.lang.Object#monitorenter()` and `#monitorexit()` rows, the JVM's instructions, so a `synchronized` body and its `wait`/`notify` use one monitor (without those rows it is D's `synchronized`);
  - `"throws"` lists `{"when", "java", "message", "before", "text"}`, `"result"` how the engine's value becomes Java's (`{"clamp": [0, 2147483647]}`), and `"note"` documents the call. A body over a binding carries no attributes it would owe to the engine function.

  A row v2 can't express has `"status": "doc"` and keeps v1's words in `"prose"`: it documents the engine call for the lane, and nothing translates through it. A row with a `{"field": ...}` argument or a `"result"` waits for the calls pass (Phase B, B5), and a row whose module or function the tree lacks, or whose module names several modules, is refused with that reason, so a body never calls a function that doesn't exist. `python3 tools/port_plan.py --check --tables` validates the table.
- **`--body-yield [--json F]`** derives every deferred type of a project (`openjdk` by default) and reports translated and refused bodies by rule and by form. `F` lists each body as a tab-separated line: element, `translated`/`refused`, the rules or the refusal, and the body's shape.

### Typed front end (ADR-037 Phase A)

The pinned Temurin javac types every body through a plugin (`tools/porter/javac-plugin`). The plugin writes `flint.jtree/1`, one file per compilation unit, described in [jtree-schema.md](../../docs/spring/phase2/jtree-schema.md).

1. **Build the plugin and run the corpus.**
   ```sh
   FLINT_MEASURE_LOCK=… python3 tools/measure_queue.py hold -- python3 tools/porter/jtree_corpus.py --out .flint/jtree --project openjdk
   ```
   This builds the plugin, runs `flint-porter --list-sources` and compiles each OpenJDK package as part of its module.
2. **Cross-check the porter.** Add `--jtree .flint/jtree --jtree-report F` to any `--emit` run. The output doesn't change. `F` (`flint.jtree-check/1`) lists:
   - every overload, name and expression type the translator decided that javac decided differently;
   - the units and tokens it couldn't match;
   - every body's outcome.

### The JDK lane procedure (porter-plan M5)

Lanes write the bodies the translator can't, one whole type at a time, in `--unlock`'s order. Every hand-written body is checked against the pinned Temurin on DMD and LDC before it lands, exactly as translated bodies are. Run everything on venus under the measurement hold (`FLINT_MEASURE_LOCK=… python3 tools/measure_queue.py hold -- <command>`). `H` is the C helper built from this directory (`cmake -S tools/port-spring -B .flint/port-spring && cmake --build .flint/port-spring`, which gives `--bodies`), and `C` is the API cache (`~/.flint/cache/api`).

1. **Choose the types.** Run `flint-porter --helper H --cache C --body-yield --unlock --json .flint/unlock.tsv`. `.flint/unlock.unlock.json` then ranks whole types under `"types"`, by how many generated bodies finishing them unlocks, with the members each lacks. `"ranking"` ranks single callees.
2. **Emit a draft.** Run `flint-porter --helper H --cache C --emit <java.package> --translate-bodies --in-place`. The modules get every signature, every translated body, and a `// port:body <element>` region holding `assert(0, …)` for each body left to write. A draft writes no mapping rows.
3. **Write the bodies** between `// port:body <element>` and `// port:end-body`, and nowhere else: gate (d) fails on edits outside those regions. Write the bodies of the type's whole closure, so the unlocked generated bodies translate on the next emit.
4. **Optionally, add oracle inputs** for branches that sampling can't reach. List them under the body's `"extra"` in `api/port-oracle/openjdk-21.0.13/<type>.json`, for example `"extra": [["1024", "160", "160"]]`. A body that reads its object lists the receiver constructor's arguments first. The next run records them on Temurin and replays them. Sampling already includes every literal in the Java body, with its neighbours.
5. **Run one command:** `flint-porter --helper H --cache C --pipeline --emit <java.package> --oracle --commit "<message>"`. It does the following:
   - emits in place with `--strip-pending`, so unfinished bodies and their members drop out and their rows stay deferred;
   - translates what it can;
   - records the goldens of every translated and hand-written body on Temurin, keyed by the Java body's digest;
   - writes a `port:oracle` unittest per body and runs those unittests on DMD and LDC;
   - writes the rows, the closure probes and the leaf budgets. Settling adds a probe's undeclared leaves only to the porter's own probes (`type`, with a `closure/generated` source); a lane's probe of any name gains just the porter-written leaves it now links (a module with one generated region), and a porter-written leaf without a budget row gets its new-module-rule row from that probe; lanes' rows and hand-written leaves are never touched;
   - commits, then runs the package's definition of done and the structural and api gates.

   A hand-written body that disagrees with Temurin stops the run with exit status 1. The modules are written without that body's replay, no mapping rows are written, and the summary's `translatedBodies.handWritten` names each body's outcome: `verified`, `no oracle: …`, or `oracle: <compiler>: <failure>`.

   With `--ir-adopt --jtree <the gate's corpus> --typed` (ADR-037 Phase B, compiler-ir.md 1.15), a body only the FIR passes lower is written where the translator refuses, and lands only oracle-verified; the porter gate regenerates it from its committed replay. Land type by type (`--emit <type>`), adding `--package <dub package>` so the audit runs.

   A body the oracle can't sample is reported `no oracle: …` and doesn't stop the run. That covers types it can't sample or compare, abstract classes whose bodies read their object, calls that block or crash the JVM, and constructors without declared observers. Such a body still needs the lane's own unittest. Without `--commit`, the command stops after the audits, so the lane can look first.

`tools/port_plan.py --seed` writes `api/port-plan/<project>-<version>.json` from the mapped type rows and the hand ports' D kinds, keeping entries a lane already edited; `--check` validates the plans against the manifests and mapping rows.

## Verification

`test_annotations.py` exercises the C helper and compiles the emitted UDA with DMD and LDC. `test_jakarta.py` walks every Jakarta Persistence annotation in the pinned manifest, compares generated fields and mappings to the existing hand port where available, checks the emitted headers, and compiles every generated D file on both compilers.

`test_spring_markers.py` translates Spring Framework's `Component` and compares the marker and field with the hand port. It checks the extracted AOT models and runs a direct and transitive lookup with both compilers.

`test_boot_enum_method.py` translates Actuator's `Access.cap` and compares every pair of enum values with the hand port. It checks the R20 mapping and pins rejection of `cap(null)` at compile time on DMD and LDC.

`test_exceptions.py` exercises the native constructor checks. `test_spring_exception.py` compares Spring's `InvalidIsolationLevelException` with the hand port and exercises the generated class hierarchy, cause, message, and caller location on DMD and LDC.

`test_interface.py` exercises the native marker interface checks. `test_spring_interface.py` compares Spring's `PriorityOrdered` with the hand port and tests implementing it and upcasting to `Ordered` on DMD and LDC.

`test_holder.py` exercises native validation of constant holders. `test_spring_holder.py` checks the final class, disabled constructor, and all 18 literal values of Spring AI's `SpringAIModels` on DMD and LDC. It also verifies the 19 mapping rows.

```sh
python3 tools/port-spring/tests/test_annotations.py
python3 tools/port-spring/tests/test_enum.py
python3 tools/port-spring/tests/test_exceptions.py
python3 tools/port-spring/tests/test_interface.py
python3 tools/port-spring/tests/test_holder.py
python3 tools/port-spring/tests/test_jakarta.py --flint /path/to/flint \
  --helper .flint/port-spring/flint-port-spring --cache .flint/cache/api
python3 tools/port-spring/tests/test_jakarta_enums.py --flint /path/to/flint \
  --helper .flint/port-spring/flint-port-spring --cache .flint/cache/api
python3 tools/port-spring/tests/test_spring_markers.py --flint /path/to/flint \
  --helper .flint/port-spring/flint-port-spring --cache .flint/cache/api
python3 tools/port-spring/tests/test_boot_enum_method.py --flint /path/to/flint \
  --helper .flint/port-spring/flint-port-spring --cache .flint/cache/api
python3 tools/port-spring/tests/test_spring_exception.py --flint /path/to/flint \
  --helper .flint/port-spring/flint-port-spring --cache .flint/cache/api
python3 tools/port-spring/tests/test_spring_interface.py --flint /path/to/flint \
  --helper .flint/port-spring/flint-port-spring --cache .flint/cache/api
python3 tools/port-spring/tests/test_spring_holder.py --flint /path/to/flint \
  --helper .flint/port-spring/flint-port-spring --cache .flint/cache/api
```

On venus, run each build and test under the shared measurement hold.
