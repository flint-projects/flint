# Java → D API mapping rulebook

ADR-030 makes Flint a port of Spring. This rulebook defines how each public element of a pinned upstream Java API becomes a D element. It covers Spring Framework v7.1.0, Spring Boot v4.2.0, the portfolio projects, and the third-party APIs that developers use directly.

Every element in `api/mapping.json` is classified as one of:
- `ported`: same name and shape, with the D symbol recorded;
- `adapted`: shaped by a rule, recorded with its rule ID;
- `excluded`: recorded with a reason category.

`flint api coverage` fails on anything unclassified. A rule changes only through this file, with a version bump, and every element citing that rule is re-checked.

Rulebook version: **2**. Version 2 moves Java's standard types to `flint.java.*` and Flint's own machinery to `flint.engine.*`, so that `flint.*` is free for Spring's packages (see "Namespaces" below).

## Rules

### R1: Packages and names

A Java package becomes a D module, and type names stay identical.
- **Spring projects:** `org.springframework.X.Y` → `flint.X.Y`.
- **Other upstream projects** map under their own roots:
  - `jakarta.validation.constraints` → `flint.jakarta.validation.constraints`;
  - `com.fasterxml.jackson.databind` → `flint.jackson.databind`;
  - `org.slf4j` → `flint.slf4j`;
  - `io.micrometer.core.instrument` → `flint.micrometer.core.instrument`;
  - `reactor.core.publisher` → `flint.reactor.core.publisher`;
  - Java's standard library, `java.X` (`java.lang`, `java.util`, `java.util.function`, `java.util.stream`, `java.time`), → `flint.java.X`.

Where the word "Spring" appears in an identifier or a configuration key, it becomes "Flint" (`SpringApplication` → `FlintApplication`, `spring.datasource.url` → `flint.datasource.url`, with `spring.*` accepted as an alias). Nothing else is renamed.

A Java package with one public type still gets its own module. Framework modules have no `package.d` aggregators (ADR-030 section 5). Applications import the module that declares what they use, exactly as Java imports a package.

**Package cycles.** Java packages may import each other in a cycle; D rejects circular imports. Where a cycle cannot be broken any other way, the mutually referencing declarations live in one internal leaf module. The canonical module re-exports them with selective public imports of exactly the named symbols (`public import flint.micrometer.core.instrument.contracts : Timer, HistogramSupport;`). Coordinator, 2026-11-26, from sol-observability's Micrometer `HistogramSupport`/`Timer` cycle and D-JPA-1:
- The canonical import path is unchanged, and `api/mapping.json` records the canonical path as `d`, never the internal module.
- No wildcard re-exports, and no `package.d` aggregators.
- The internal module is documented as internal, and applications never import it.
- **Names at run time:** imports and class-presence checks (`@ConditionalOnClass`) use the canonical path. Compiler RTTI (`typeid`, `ClassInfo.name`), Flint AOT descriptors and diagnostics show the declaring internal module's fully qualified name, because that is where D declares the type (flint-aot review, 2026-11-26).

```java
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.http.ResponseEntity;
```
```d
import flint.web.bind.annotation : GetMapping;
import flint.http : ResponseEntity;
```

**Static-only types.** A Java class or interface whose public API is only static members and constants (a utility class with a private constructor, such as `AnnotationUtils`, `BCrypt` or `SecurityContextHolder`, or a constants-only interface such as `JsonTokenId`) may be a D `struct` of static members, or module-level functions in the same module. Callers write `AnnotationUtils.findAnnotation(...)` as in Java, and Java can't instantiate it either, so the type stays `ported`. Coordinator, 2026-11-26, from api-coverage's kind audit. A Java class or interface that callers instantiate, subclass or implement isn't static-only: porting it as a value struct, or an interface as a class, is `adapted` with a rule or a deviation.

### R2: Annotations

An annotation becomes a UDA struct with the same name. Its attributes become fields with the same names and Java's defaults. The `value` element is the first field, so `@GetMapping("/x")` reads the same.
- **Meta-annotations** are UDAs on the struct declaration. Flint AOT composes them at build time, together with `@AliasFor`, the way Spring's `MergedAnnotations` does at runtime. `@RestController` is `@Controller` plus `@ResponseBody`.
- **Annotation modules are leaves:** they import only other UDA structs.
- **`@Deprecated`** becomes D's `deprecated("…")` on the same declaration, carrying `since` (and the upstream's replacement hint) in the message, as the ported methods already do (`deprecated("as of 6.0, in favor of strip")`). This applies to annotation types and attributes too, so users get Java's warning at the use site. The other JDK meta-annotations (`@Retention`, `@Target`, `@Documented`, `@Inherited`, `@Repeatable`) have no D counterpart and are dropped.

```java
@GetMapping(value = "/owners/{id}", produces = MediaType.APPLICATION_JSON_VALUE)
```
```d
@GetMapping(value: "/owners/{id}", produces: MediaType.APPLICATION_JSON_VALUE)
```

### R3: Interfaces, abstract classes and static members

- **Stays the same:** a Java interface stays a D interface, and an abstract class stays abstract.
- **Static methods** on an interface become static members of the D interface.
- **Default methods:**
  - If an interface consists entirely of default methods and is meant to be implemented selectively, such as `WebMvcConfigurer` or `HandlerInterceptor`, it becomes an abstract class with the same name, so implementors override only what they need. This is deviation D-3.
  - If it mixes abstract and default methods, the defaults move into `mixin template Defaults`, which implementors mix in: `mixin WebFilter.Defaults;`.

### R4: `Class<T>` parameters

A parameter whose only purpose is a type token becomes a template parameter. The rest of the signature is unchanged.

```java
Note note = restClient.get().uri("/notes/1").retrieve().body(Note.class);
List<Owner> owners = jdbcTemplate.query(sql, new BeanPropertyRowMapper<>(Owner.class));
```
```d
Note note = restClient.get().uri("/notes/1").retrieve().body!Note();
Owner[] owners = jdbcTemplate.query(sql, new BeanPropertyRowMapper!Owner());
```

A template wrapper stays a one-liner over an erased engine that takes `T`'s Flint AOT descriptor (ADR-030 section 5).

**Compile-time and runtime class values.** Java's `Class<?>` maps to one of two Flint types (coordinator, 2026-11-26, sol-jdk-core's design):
- **`ClassRef`** (`classOf!T`) holds a type's canonical name only. Use it in annotation attributes and other compile-time uses.
- **`RuntimeClassRef`** (`runtimeClassOf!T`, module `flint.java.runtimeclassref`) is a runtime value that answers `isInstance` and `isAssignableFrom` using druntime's `ClassInfo` (`TypeInfo_Class.isBaseOf`). No descriptor lookup happens; its names agree with Flint AOT's descriptors. Use it for parameters and returns that need those answers. In this reference-only version, `isInstance` takes a native `Object`, not R23's `Any`; an `Any` overload, with primitives and boxing, follows. It converts to `ClassRef` by name. `RuntimeClassRef.init` is Java's `null` `Class`, and calling a method on it throws `NullPointerException`. sol-web's `ApplicationObjectSupport.requiredContextClass` is the first user.

```java
protected Class<?> requiredContextClass() { return ApplicationContext.class; }
if (requiredContextClass().isInstance(context)) ...
```
```d
protected RuntimeClassRef requiredContextClass() { return runtimeClassOf!ApplicationContext; }
if (requiredContextClass().isInstance(cast(Object) context)) ...   // ApplicationContext is a D interface
```

**"No class" sentinels in annotation attributes.** Java marks "unset" with a placeholder class: `void.class`, or the attribute's own bound, as in `Class<? extends AttributeConverter> converter() default AttributeConverter.class`. Either becomes `ClassRef.init`, as the Jakarta `@Convert` port does. The entry records the sentinel in its `note`.

### R5: `Optional` and nullable values

- **`Optional<T>`** → `flint.java.util.Optional!T`, a struct with Java's methods: `of`, `ofNullable`, `empty`, `isPresent`, `isEmpty`, `get`, `orElse`, `orElseGet`, `orElseThrow`, `map`, `filter`, `ifPresent`.
- **A `String` that may be `null` distinctly from `""`** → `Nullable!string`. D's `null` and `""` compare equal, so `@Nullable String` parameters must use `Nullable!string`.
- **Any other Java value that may be `null` where the D type is a value type** → `Nullable!T` (`std.typecons.Nullable`, as for strings). This covers boxed `Long`/`Integer` IDs and `@Nullable` boxed parameters and returns: `Persistable!ID.getId()` returns `Nullable!long` when `ID` is `long`. Coordinator, 2026-11-26, under the owner's standing approval.
- **Reference types** (classes, interfaces) keep plain `null`. **`Optional!T` is only for `java.util.Optional`**, never for a nullable value.
- **A parameter Java null-checks only to throw** (`IllegalArgumentException` or `NullPointerException` on `null`), where the D type is a value type that can't hold `null` (an enum, a struct or record, a primitive), gets no throw-only `f(typeof(null))` overload. Passing `null` fails to compile instead, which a test pins with `static assert(!__traits(compiles, f(null)))`. Typed-`null` overloads stay only where D-7's overload ambiguity applies. Coordinator, 2026-11-26, from api-coverage.

### R6: Java Beans properties

Getters and setters keep their Java names (`getContentType()`, `setStatus(int)`). Records keep their accessor names (`name()`). Flint adds no D `@property` shortcuts to the API layer, so code reads as it does in Java.

### R7: Overloads

Overloads are kept as written.
- **The rule for `null`:**
  - Where Java resolves a `null` argument to the more specific of two related types, D does the same.
  - Where the two parameter types are unrelated (`String` and `Object`), the overload pair needs an entry in `api/mapping.json`, plus a test that calls each overload with `null` and asserts the target Java would choose.
  - When D can't express the choice, typed `null` constants are added and listed as deviation D-7.
- **Varargs** (`Object... args`) become a one-line `(Args...)` façade that builds an `Any[]` on the stack.

### R8: Exceptions

- **The hierarchy keeps Java's names and shape:**
  - `flint.java.lang.RuntimeException : Exception`;
  - `DataAccessException : NestedRuntimeException : RuntimeException`;
  - `ResponseStatusException`, `MethodArgumentNotValidException` and so on.
- **`throws` clauses** are dropped from signatures and kept in DDoc. D has no checked exceptions (deviation D-8).
- **Java `Error`s that application code catches**, such as `AssertionError` in tests, map to D `Exception` subclasses, because D `Error` skips cleanup.
- **Control-flow exceptions** that the framework throws and catches internally skip backtrace capture (ADR-030 section 4).
- **Exception detail messages follow R26.** Every `Throwable` subclass's `String message` parameter stays a plain `string`, never `Nullable!string`, for existing and newly ported types alike. An empty or `null` D string means "no detail message", as Java's common `null` case does, so `getMessage()` reports absence and `toString()` prints just the class name. The one gap, Java's explicit `""` message, is recorded once per exception type, citing R26. Such constructors are `adapted` R26, not deferred.
- **An explicit `null` cause initializes the cause, as in Java.** Java declares separate `(String)` and `(String, Throwable)` constructors: the first leaves the cause uninitialized, so a later `initCause` works, and the second initializes it even to `null`, so `initCause` then throws `IllegalStateException`. Flint exception families declare the same pair. A family whose constructors also take D's `string file` parameter adds a `(string msg, typeof(null), string file, size_t line)` overload, so `new X(msg, null)` selects the cause form, as Java's overload resolution does, instead of being ambiguous. A family that still merges them into one `(string msg, Throwable cause = null)` constructor calls the parent's message-only form when the cause is `null`, so an explicit `null` cause leaves it open where Java pre-closes it; record that once per merged family, citing this rule, until the family splits. Coordinator, 2026-11-26.
- **`NullPointerException` is explicit.** In D, calling through a `null` class reference crashes the process (SIGSEGV, exit 139). Wherever Java's contract throws `NullPointerException` (for a `null` argument, or `null` internal state such as `DateFormat.format` after `setCalendar(null)`), Flint checks explicitly and throws `flint.java.lang.NullPointerException` at the same point Java does: eagerly where Java checks eagerly, and at first use where Java fails at first use. A crash is never an acceptable stand-in. The check calls one shared out-of-line, cold helper per package, so the common path stays small. Until the check exists, the row is deferred with that reason, not ported. Arrays follow R26, and throw-only typed-`null` overloads stay forbidden (R5). Coordinator, 2026-11-26, from api-coverage.

### R9: Functional interfaces

A functional interface stays an interface, and every API that takes one also accepts a D delegate with the same parameter and return types.
- The delegate parameter is a concrete, non-template type, so lambdas infer and no template is instantiated per call site.
- Lambda DSLs (`HttpSecurity.authorizeHttpRequests(auth -> ...)`) take such delegates.

### R10: Streams and collections

| Java | D |
| --- | --- |
| `List<T>`, `Set<T>`, `Map<K,V>` in signatures | `flint.java.util.List!T`, `Set!T`, `Map!(K, V)`: thin wrappers with Java's methods (`add`, `get`, `size`, `isEmpty`, `contains`, `forEach`, `stream`), convertible to and from D arrays and associative arrays |
| `Stream<T>` | a range façade with Java's method names (`filter`, `map`, `collect`, `toList`, `findFirst`, `anyMatch`) |

`Collectors` gets the common collectors.

**Mapping.** `flint.java.util.List!T`, `Set!T` and `Map!(K, V)` are the ported JDK types themselves, so a signature that uses them is a ported dependency: the row stays `ported` and cites no rule. R10 is cited only where D uses something else in place of the Java collection (`Stream`'s range façade, a D array, an associative array or a snapshot slice), and that row is `adapted`. So `adapted` always means a real shape change. Coordinator, 2026-11-27, from api-coverage and sol-translator's porter accessor audit.

### R11: Object identity and equality

| Java | D |
| --- | --- |
| `equals`, `hashCode`, `compareTo`, `toString` | method names kept; `mixin JavaObject;` maps them to `opEquals`, `toHash`, `opCmp` and `toString` |
| Reference `a == b` | `a is b` |
| `a.equals(b)` | `a.equals(b)` or `a == b` |
| Records | structs with member-wise equality |
| Plain classes | identity equality unless they override `equals` |

**Hashing through an erased reference.** D's `toHash` is `nothrow`, so `mixin JavaObject;` returns 0 when `hashCode` throws. Code that holds only an erased `Object` and must hash it (associative arrays, `Formatter`'s `%h`) goes through `toHash`, so an exception from `hashCode` is swallowed there, where Java propagates it. A class without the mixin hashes with its own D `toHash`, even if it has an unmapped `hashCode` member. Typed calls to `hashCode()` still propagate. This is recorded once here; each affected element cites R11 in its note, with no separate deviation ID. Coordinator, 2026-11-26, from sol-aop with framework-core's review.

### R12: Builders and fluent APIs

Builders keep Java's method chain exactly (`ResponseEntity.ok().header(...).body(x)`, `RestClient.builder().baseUrl(...).build()`, `UriComponentsBuilder`). A builder is a struct whose setters return `ref` with `return` (DIP1000), or a final class where Spring users subclass it.

### R13: Nested and inner classes

| Java | D |
| --- | --- |
| Static nested class | `static` nested type with the same name (`ResponseEntity.BodyBuilder`, `HttpHeaders.Builder`) |
| Inner class | D nested class |
| Anonymous class | delegate where R9 applies, otherwise a D anonymous class |
| Nested type of a generic class | hoisted out of the template and aliased back, so it isn't instantiated per `T` |

### R14: Strings and text

Java strings index UTF-16 code units, and D strings index UTF-8 bytes. Every ported routine that does index arithmetic, such as `AntPathMatcher`, `UriComponentsBuilder`, `StringUtils` and `PathPattern`, is reviewed for this and tested with non-ASCII input. Public methods that return an index document the unit, and keep Java's unit wherever the index crosses the API.

**Lone surrogates.** Java's UTF-16 index arithmetic can split a supplementary character (one outside the Basic Multilingual Plane, such as an emoji) and yield a lone surrogate. Valid UTF-8 cannot hold a surrogate, so Flint keeps Java's UTF-16 counts and indices, and emits U+FFFD (the replacement character) for each lone half. Coordinator, 2026-11-26, from D-SPEL-4 and sol-ai's `ExtractedTextFormatter`; new entries cite R14.

### R15: Enums with fields

Three rules cover every Java enum, so no enum needs a case-by-case decision:
- **Constants only:** a D `enum` with the same constant names, `ported`.
- **Fields** (with or without methods): R15, below.
- **Methods but no fields and no interface:** R20.
- **An interface:** R18.
- **Fields that are private and fixed per constant** (set only by the constant's constructor arguments, and reached only through methods, as in Jackson's `MapperFeature`, `SerializationFeature` and `DeserializationFeature` with `_defaultState` and `_mask`) don't count as fields for this choice. The enum stays a D `enum` with Java's constants in order, and its methods become same-module free functions called by UFCS (R20). Each function computes its result from the constant, through a `final switch` or a `static immutable` table indexed by ordinal, so `feature.enabledByDefault()`, `feature.getMask()` and `feature.enabledIn(flags)` read as in Java. If the enum also implements an interface, R18's API-boundary overloads apply as well. R15's struct form is for enums with public or mutable fields, or per-constant data that callers reach directly. Coordinator, 2026-11-26, from third-party-apis' review of sol-jackson. **This is an allowance, not a migration:** an enum already ported as an R15 struct keeps that shape, because the struct keeps Java's static call syntax (`Type.values()`, `Type.valueOf(name)`) exactly. Don't convert landed structs to D enums.

Adopted by the coordinator on 2026-11-26 under the owner's standing approval. It was proposed in `docs/spring/phase1/web-mvc.md`; R18 replaces that proposal's interface clause.

An enum with fields becomes a struct:
- **Constants** are `static immutable` instances in Java's order.
- **Members:** Java's `name()`, `ordinal()`, `values()`, `valueOf(String)` and `toString()`, plus the enum's own field getters and methods.
- **Equality** is by value, per R11: two constants are equal when they are the same constant.
- **Existing ports:** `HttpStatus` and `HttpMethod` (D-15 in web-mvc.md). `HttpStatus` also converts to `HttpStatusCode` through `alias this`, and keeps that shape.

**The pre-enum "typesafe enum" pattern** follows R15 too: a final class with a private constructor, whose only instances are its public static final constants (Thymeleaf's `StandardExpressionExecutionContext.NORMAL`, `RESTRICTED`, ...). It becomes a struct with `static immutable` constants and value equality, so Java's reference identity becomes value equality. Condition: the constants' field values must be pairwise distinct, so value equality never merges two constants. The lane checks this and records it in the mapping `note`. If two constants share every field, flag it; they then need an explicit ordinal or tag field to stay distinct (coordinator, 2026-11-26).

Mapping: the enum, its constants and its members are `adapted` with rule `R15`, or `ported` where a member keeps Java's exact shape.

### R16: Sealed interfaces and the records that implement them

R16 says how R3 and R11 combine when a record implements an interface (coordinator, 2026-11-26, from sol-ai's `MessagePart`):
- **The interface stays a D interface** (R3), sealed or not. Its constants become static members.
- **A record that implements an interface is a `final class`**, because only classes implement D interfaces. It mixes in `JavaObject` and defines member-wise `equals`, `hashCode` and `toString`, so R11's record equality holds. Its accessors keep the record names (`text()`, `payload()`).
- **A record that implements no interface stays a struct** (R11).
- **`sealed` and `permits` have no D equivalent.** Each permitted class is `final`, and the interface's doc comment lists the permitted classes. No closed-world mechanism (tagged unions, visitors, registries) is added.
- **User code reads as in Java:** `List!MessagePart`, a `withAttributes` that returns `MessagePart`, and `if (auto t = cast(TextPart) part)` for `instanceof TextPart t`.

Mapping: the records are `adapted` with rules `R16` (plus `R11` where equality is the point). The interface is `ported`.

### R17: Shared constants of generic classes

Java often shares one instance of a generic class as a constant: Spring Data's `Range.unbounded()`, `Bound.unbounded()` and the initial `ScrollPosition`s (D-DATA-2, and the D-DATA-5 that sol-data proposed). D cannot share one object across instantiations of a class template, and Flint keeps no mutable module-level state. Coordinator, 2026-11-26, under the owner's standing approval:
- **A constant whose class has fields** becomes a value-equal instance created per type instantiation (`Range!int.unbounded()` and `Range!string.unbounded()` are separate objects). `equals`, `hashCode` and the `is*()` queries (`isUnbounded()`, `isInitial()`) return Java's results. Reference identity (`==` on references, `a is b`) is not preserved, so code must compare with `equals`.
- **A constant whose class has no fields** keeps one shared instance through `flint.engine.aot.objects.statelessInstance`, exactly as in Java.
- **The same holds for any class's shared fieldless constant, generic or not** (Thymeleaf's `AlwaysValidCacheEntryValidity.INSTANCE`). The Java field becomes a static function with the field's name that returns the `statelessInstance` object, so `X.INSTANCE` still reads as in Java, through D's optional parentheses. It is not marked `@property` (R6).

Mapping: the factory method or constant is `adapted` with rule `R17`. A lane cites R17 instead of adding a per-module deviation.

### R18: Enums that implement an interface

D enums cannot implement interfaces. Coordinator, 2026-11-26, under the owner's standing approval:
- **A singleton enum** (one constant, used as a strategy object, such as Spring Data's `PersistableIsNewStrategy`) becomes a `final` fieldless class that implements the interface. Its one instance is shared through `statelessInstance` and exposed as the static constant (`INSTANCE`), so identity holds as in Java. It keeps `name()`, `ordinal()`, `toString()` and `values()` as Java has them.
- **A multi-constant enum used as option values** (Jakarta's `LockModeType`, `FlushModeType`; D-JPA-2) stays a D `enum`. Methods that take the interface type gain overloads at the API boundary that accept the enum, as in `em.find!Owner(id, LockModeType.PESSIMISTIC_WRITE)`.
- **Enums already ported as structs with `alias this` to an interface struct** (`HttpStatus` to `HttpStatusCode`, R15) keep that shape.

Mapping: the enum and its constants are `adapted` with rule `R18`.

### R19: Java names that are D keywords

A Java identifier that is a D keyword or a name D reserves takes a trailing underscore, which is Phobos's convention. Examples: `version`, `function`, `debug`, `delegate`, `alias`, `body`, `in`, `out`, `ref`, `scope`, `module`, `import`, `cast`, `typeof`, `mixin`, `template`, `invariant`, `unittest`. Coordinator, 2026-11-26, under the owner's standing approval.
- **Members:** `UUID.version()` → `version_()`, `Logger.debug(...)` → `debug_(...)` (D-SLF4J-2, docs/spring/phase1/third-party.md).
- **Package path segments:** `java.util.function` → `flint.java.util.function_` (D-15 in docs/spring/phase1/framework-core.md).
- **The `template` module** is the exception AGENTS.md already names: `flint:engine-template` is `flint.engine.templates`.
- **Characters D can't spell:** a `$` in a Java identifier becomes `_`, and the name otherwise keeps Java's spelling. Spring Security's `BCryptVersion.$2A`, `$2B` and `$2Y` are `_2A`, `_2B` and `_2Y`. Coordinator, 2026-11-26, from api-coverage and sol-security.

Mapping: the element is `adapted` with rule `R19`. Lanes cite R19 instead of a new deviation.

### R20: Enums with methods but no fields or interfaces

A Java enum that declares methods but has no instance fields and implements no interface stays a D `enum`. Coordinator, 2026-11-26, under the owner's standing approval, from sol-observability's Actuator `Access`:
- **Constants** keep Java's names and order, so a constant's position is its `ordinal()`.
- **Methods** become free functions in the same module, called by UFCS (`access.cap(other)`), so call sites read as in Java. A selective import lists the functions beside the enum: `import flint.boot.actuate.endpoint : Access, cap;`.
- **Static methods** become same-module free functions too, called without a receiver: Spring AI's `FinishReasonCategory.categorize(s)` is `categorize(s)`, imported by name.
- **A `null` argument for an enum-typed parameter** (Java's `cap(null)` throws) doesn't compile in D, because the D parameter is a value type. No throw-only typed-`null` overload is added. A test pins the rejection with `static assert(!__traits(compiles, access.cap(null)))`, and a ported upstream test that expects the exception counts as ported through that assertion. (Changed 2026-11-26 15:25Z from a typed-`null` overload: rejecting at compile time is stronger and adds no public symbol.)
- **Enums with fields** follow R15, and **enums that implement an interface** follow R18.

Mapping: the constants are `ported`, and the methods are `adapted` with rule `R20`.

### R21: Type parameters that appear only in the return type

Java infers `<T extends B> T m()` from the assignment context, which D does not have. Coordinator, 2026-11-26, under the owner's standing approval, from sol-jackson's `JsonNode.require()`:
- **A non-template `m()`** returns the bound `B`.
- **An explicit `m!T()`** returns `T` through a checked downcast over the same erased implementation. On a mismatch it throws Java's `ClassCastException`, or the exception the API documents for that case.
- Both share one implementation, so the template adds only the cast.
- **Where it recurs:** `getBean`-like lookups and attribute accessors. A method whose type parameter also appears in a parameter is not covered; `Class<T>` tokens stay R4.

Mapping: the method is `adapted` with rule `R21`; its `d` names the method (`flint.jackson.databind.JsonNode.require`), never the template instance.

### R22: Packages that mix annotations and runtime types

R2 keeps annotation modules leaves, and Flint AOT matches UDAs by their canonical module path. A Java package that holds both annotations and runtime types therefore splits in two. Coordinator, 2026-11-26, under the owner's standing approval, from sol-boot:
- **The annotations** keep the package's own module, unchanged: `org.springframework.boot.autoconfigure.condition` → `flint.boot.autoconfigure.condition`.
- **The package's runtime types** all go in ONE sibling module with the fixed suffix `_runtime`: `ConditionMessage`, `ConditionOutcome` and `ConditionEvaluationReport` are in `flint.boot.autoconfigure.condition_runtime`.
- **The leaf never imports the runtime module.** The runtime module may import the leaf.
- **Marker types stay in the leaf.** A type that Flint AOT matches by name, and that imports nothing except other annotation leaves (Spring Data's `Repository!(T, ID)`, which carries the `Indexed` UDA from `flint.stereotype`), stays in the leaf module beside the annotations, under its canonical name. Every other runtime type goes in the `_runtime` sibling (coordinator, 2026-11-26).
- **Where it recurs:** `context.annotation`'s runtime classes and the `web.bind.annotation` helpers.

Mapping: each runtime type and its members are `adapted` with rule `R22` (plus any other rule that shapes them), with `d` under the `_runtime` module. The annotations map under R2 as usual.

### R23: `Object`-typed values

A Java value typed `Object`, whether a parameter, return, field, generic `Object` target or ID, becomes `flint.engine.aot.Any`. Coordinator, 2026-11-26, from sol-data's `IdentifierAccessor`:
- **What `Any` holds:** a type name and the value. Scalars (integers, floating point, booleans, characters, strings, integral enums) sit inline with no allocation. A small struct sits inline too, and anything larger is boxed.
- **`null`:** a Java `null` reference is `Any.init`, and `isNull()` tests it.
- **Class references keep their identity:** `Any.of(obj)` stores the reference itself, so two `Any`s holding the same object compare equal by identity, as Java's references do.
- **Reading back:** `holds!T()`, `get!T()` (throws on a mismatch) and `tryGet!T(out value)`.
- Existing deviations that only restate this (D-VALIDATION-2's "beans and values are `Any`") keep their rows. New entries cite R23.
- **Exception, D-CONTEXT-1:** Spring's event family (`EventObject`, `ApplicationEvent` and subclasses) keeps a native D `Object` source.
- **Not R23:** `equals(Object)` is R11's equality protocol, mapped to `opEquals(Object)` through `mixin JavaObject`, so it cites R11. `Object...` varargs are R7's variadic façade.

```java
Object id = accessor.getIdentifier();
if (id instanceof Long l) use(l);
```
```d
Any id = accessor.getIdentifier();
long l;
if (id.tryGet!long(l)) use(l);
```

Mapping: the element is `adapted` with rule `R23`.

### R24: `final` instance fields

A Java `final` instance field that users or subclasses can see (`public` or `protected`) becomes a same-name accessor with the same visibility over a private D field. The field is assigned once, in the constructor. The accessor returns the value, never `ref`, and isn't virtual (`final`). D calls a no-argument function without parentheses, so reads look the same as in Java (`this.includes`, `logger.debug(...)`), and assigning to the name doesn't compile, which matches `final`. Coordinator, 2026-11-26, from sol-framework's `InstanceFilter`:
- **Mutable referents stay mutable.** `final` fixes the reference, not the object. An accessor for a `Collection`, `Map` or object field returns that same handle, so callers can still mutate through it wherever Java allows.
- **Non-`final` fields** that are `public` or `protected` stay D fields with the same name and visibility.
- **`static final` constants** follow R17 where it applies. Otherwise they become `enum` or `static immutable` members with the same name.
- **Private fields** aren't API, so they're the port's choice.

```java
protected final Collection<? extends T> includes;
```
```d
private Collection!T includes_;
protected final Collection!T includes() nothrow @nogc => includes_;
```

Mapping: the element is `adapted` with rule `R24`.

### R25: Interfaces only the library implements

A Java interface may become a `final` class with the same name and methods when its only implementations are inside the upstream library and users only obtain instances from its factories. Spring's `MergedAnnotations` (from `MergedAnnotations.from(...)`) and Hibernate Validator's `HibernateValidatorConfiguration` (from `Validation.byProvider(...)`) are examples. Every call reads the same as in Java. Coordinator, 2026-11-26, from api-coverage's kind audit:
- **The test:** the pinned upstream source has no public implementation outside the library, its documentation doesn't invite users to implement it, and the ported upstream tests don't implement it. If any of these fails, the type stays an interface.
- **Mocks and stubs:** tests that need a fake build one through the library's own factories, not through a subclass.
- **Classes and records** don't fall under R25. A Java class ported as a struct follows R11, R15 or R16, or a deviation.

Mapping: the type is `adapted` with rule `R25`, and its members keep their own classifications.

### R26: `null` arrays

D can't tell a `null` array from an empty one: `[]`, `new byte[0]` and an absent array all satisfy `is null`. Coordinator, 2026-11-26, from sol-jpa's `java.util.zip` boundary:
- **Parameters stay plain arrays** (`byte[]`, `const(byte)[]`, `T[]`), never `Nullable!(T[])`, because D doesn't construct a struct implicitly from an argument. Callers write `crc.update(data)` as in Java.
- **A `null` array argument counts as empty.** Where Java throws `NullPointerException` for a `null` array (`CRC32.update(null)`), Flint treats the argument as empty, so the call is a no-op or acts on zero elements. That `NullPointerException` path is the only observable difference, and it's recorded once per type with a note citing R26, not as a separate deviation for each method. A ported upstream test that expects the `NullPointerException` is deferred with that reason.
- **Returns that mean something different when `null`** (Java returns `null` for "absent" as opposed to an empty array) become `Nullable!(T[])` under R5. Returns where Java never returns `null` stay plain arrays.
- **`Optional` factories keep slices present.** `Optional.of` and `Optional.ofNullable` treat any slice argument (`string`, `byte[]`, `T[]`), `null` or empty, as a present value, as Java does for `""` and `new byte[0]`. Absence is spelled `Nullable!T` or `Optional.empty()`. Class references keep Java's `null` semantics. Coordinator, 2026-11-26, from sol-jdk-core with framework-core's review.
- **Existing deviations** that only restate this (D-JACKSON-6, a null array writes as `[]`) keep their rows. New entries cite R26.
- **Unsigned byte slices in `flint.java.io`.** The hand-written streams take Java's `byte[]` as `scope ubyte[]` (or `scope const(ubyte)[]` for input), and their rows cite R26. A subclass's override, and an implementation of such an interface method, takes the base's exact D types, so it overrides rather than overloads, and its row cites R26 as well. The porter reads the base's D signature and applies this (`tools/porter/internal/porter/basesig.go`). Coordinator workstream P2, 2026-12-03.
- **Strings are arrays too.** A D `string` (or `const(char)[]` standing in for `CharSequence`) is a slice, so a `null` string argument counts as empty under the same rule. Where Java throws `NullPointerException` for a `null` `String` or `CharSequence` argument (`HexFormat.parseHex(null)`), Flint treats it as `""` and records that once per type citing R26. R8's explicit-NPE rule covers class references, not slices. Where a `String` parameter is `@Nullable` and Java gives `null` a distinct meaning, R5's `Nullable!string` applies instead.

Mapping: the element is `adapted` with rule `R26` where the `null` behaviour differs, and keeps its other classification where it doesn't.

### R27: Generic types and generic methods

A Java generic type or method becomes a D template, declared the way the JDK hand ports already declare them (`Iterator(T)`, `Future(V)`, `Comparator.comparing`). Coordinator, 2026-12-02, from the porter's generics workstream (W4); the porter applies it mechanically (`tools/porter/internal/porter/generics.go`):
- **Generic types.** A generic class or interface is a class or interface template. It keeps Java's type parameter names and drops their bounds, as the hand ports do: `abstract class AbstractQueue(E) : AbstractCollection!E, Queue!E`.
- **References.** A use of a mapped generic type is its template instance, spelled as the hand ports spell it: `Iterator!E` for one single-token argument, `Map!(K, V)` and `Iterator!(MapEntry!(K, V))` otherwise. The argument count must fit the D template's declared parameters. A raw use of a generic type has no D form, so the member stays pending.
- **Unbounded wildcards.** `X<?>` uses the bound of `X`'s type parameter, or D's `Object` when it has none. So `ChronoZonedDateTime<?>` becomes `ChronoZonedDateTime!ChronoLocalDate`, and `Future<?>` becomes `Future!Object`, as `ExecutorService.submit(Runnable)` already returns. D has no variance, so this is a real shape change. `? extends T` and `? super T` keep becoming `T`.
- **Storage stays erased** (jdk-port.md rule 3). An instance field whose type uses a type parameter isn't declared. A private one refuses the whole type, which then needs its hand-written erased engine (`TreeMap`, `ConcurrentHashMap`, `Reference`). Any other is left pending. Fields Java already erases (`Object[] elementData`) follow R23.
- **Generic methods that Java can't override** (static, private or final, or in a final class) become member templates: `final R apply(R)(Consumer!E action, R result)`.
  - A static method's type parameter that has the same name as one of its type's parameters binds to it, as `List.of` and `Comparator.comparing` do in the hand ports: `static Comparator!T comparing(U)(Function!(T, U) keyExtractor)`.
  - Other parameters stay the method's own. One that appears only in the return type is given explicitly by the caller (`Collections.emptyList!T()`).
- **Generic methods Java dispatches virtually** (abstract, interface default, or overridable or overriding) stay pending, because D templates are not virtual. A hand port gives them an erased virtual primitive under a template façade (D-CORE-2) or a deviation, as `Function.andThen`'s deferred row records. Generic constructors stay pending too.

Mapping: a generic type and the members that keep Java's shape are `ported`, like `Iterator` and `Comparator.comparing`. An element whose unbounded wildcard became a bound or `Object` is `adapted` with rule `R27`, and `d` names the template, never an instance.

### R28: `protected` members used within their package

Java's `protected` includes package access; D's doesn't. A D `protected` member is visible to subclasses and to its own module, and JDK ports put each type in its own leaf module (jdk-port.md rule 1), so a same-package class can't call it. Coordinator workstream P2, 2026-12-03, following the hand ports (`Mac` reaches `MacSpi`'s engine methods through `SpiAccess`; the framework tests expose Spring's protected methods through local subclasses):
- **The member stays `protected`**, so subclasses override and call it exactly as in Java, and the element keeps its own classification. D `package` visibility isn't used: a `package` function isn't virtual, so it couldn't be overridden.
- **A same-package caller** that isn't a subclass declares, in its own module, a private abstract subclass of the owner with `@disable this();` and one static forwarder per member it calls: `private abstract class MacSpiAccess : MacSpi { static void engineReset(MacSpi target) { target.engineReset(); } }`. It calls `MacSpiAccess.engineReset(spi)` where Java calls `spi.engineReset()`. A final owner has no such subclass.
- **The porter applies this** to the calls its body translator writes (`tools/porter/internal/porter/access.go`): the forwarders go after the caller's type in its generated region. Hand-written bodies follow the same convention.

Mapping: R28 changes no element's shape, so rows don't cite it.

## Body forms (porter M5)

The porter's body translator (`tools/porter/internal/body`, `flint-porter --translate-bodies`) writes a method or constructor body in D only when every statement and expression form in it has one of the rules below. A body with any other form stays a `port:body` region (stripped under `--strip-pending`), never a guess. A translated body starts with `// port:translated <element>: <rule IDs>`, so a rule change finds every body that cites it. Mapping rows don't cite B rules: a translated body keeps its member's row, plus R26 where the body carries R26's difference. These rules add forms without changing R1–R26, so the rulebook version stays 2. Coordinator workstream W5, 2026-12-02.

Java's semantics bind every rule. Integer arithmetic wraps in both languages. The rules below cover the places where D differs: division, shifts, floating-to-integral casts, `char`, `null` and string indexing.

| Rule | Form | D translation and the semantics it keeps |
|---|---|---|
| B1 | `return e;`, `return;` | `return e;` after assignment conversion to the declared type |
| B2 | literals | Integral literals are re-spelt from their Java value: octal `017` is `15`, the int `0xFFFFFFFF` is `-1` (D would make it a `uint`), `-2147483648` is `int.min`, and digit groups follow D-Scanner. A floating literal is exact: its shortest decimal when that has at most 15 significant digits, otherwise a hexadecimal literal. A `char` is `wchar('a')` or `wchar(0x00E9)` (R14). A string decodes Java's escapes and is written as UTF-8, with a lone surrogate becoming U+FFFD (R14). Text blocks are refused. |
| B3 | parameter, local and field reads, `this`, `this.x`, `Type.CONSTANT` | A field of the class names its D storage (R24's `name_` behind an accessor). A constant of another type, or an enum constant, needs a ported or adapted row, and its import is added. A nested type's constant is spelled through its outer type and imports the outer one (`Locale.Category.FORMAT`). Reading mutable static state makes a body impure. |
| B4 | `+ - * / %` on numbers, unary `+ -` | Binary numeric promotion (JLS 5.6.2) gives the result type. An integer `/` or `%` is written only when the divisor is a constant other than `0` and `-1`; any other divisor needs B20. |
| B5 | `< <= > >= == != && \|\| !` | Numeric and boolean operands as written. `==` on class references is identity (`is`, `!is`). `==` on `String` is refused, because Java's result is identity and D's `==` compares contents. An `Object` field is R23's `Any`, a struct: `null` assigned to it is `Any.init`, and a comparison with `null` is `isNull()`; calls, casts and other comparisons on it are refused. |
| B6 | `c ? a : b` | The result type follows JLS 15.25. A narrow operand against an int constant keeps the narrow type, otherwise the operands are promoted. A branch of another type is cast to the result type. |
| B7 | `if` / `else` | as written; `else if` chains stay flat |
| B8 | local variables (`T x = e;`, `var`) | One D declaration per declarator. A name D forbids shadowing is refused, and annotated locals and C-style array declarators are refused. |
| B9 | `=`, compound assignment, `++`, `--` | D's compound assignment narrows implicitly, as Java's does (`b += 1000` on a byte wraps the same way). `+=` on a String is `~=`. A shift-assignment masks its distance (B13). A floating value compound-assigned into an integral variable is refused (B14). |
| B10 | `while`, `do`, `for`, `break`, `continue` | Only unlabelled jumps (labelled ones are B38). A `for` takes at most one initializer. |
| B11 | `throw new X(...)` | X's constructor must have a ported or adapted row. A message-only constructor of an R8 family is `pure nothrow`. |
| B12 | calls: the class's own members, mapped static methods of other types, `new X(...)` | Overloads resolve as Java resolves them: by arity, then primitive widening, then the most specific match. Boxing and varargs are refused. The chosen callee must be declared (members of the class) or mapped with a row whose rules leave the signature as Java wrote it (R1, R7, R14, R19, R26). Calls through other references are B22, B26 and B29. A call of a JDK-internal method that `api/port-plan/engine-bindings.json` binds to a Flint engine function (docs/spring/phase2/jdk-engines.md) is a mapped callee too: the binding's argument template takes the translated arguments as `$1`..`$N`, its module is imported, and the Java receiver (a type, or a singleton field such as Unsafe's `U`) is evaluated only when the template names it as `$0` (`this` for an unqualified call; Object's final `wait`/`notify`/`notifyAll` bind through `java.lang.Object#...` rows for any receiver). An array argument invokes an `Object`, `Cloneable` or `Serializable` parameter, and `S[]` a `T[]` one when `S` widens to `T` as a reference (JLS 5.1.5); an array parameter is more specific than an `Object` one, and the D callee takes the array itself (`System.arraycopy`, a template over typed arrays). P3, 2026-12-03. |
| B13 | `<< >> >>>` | Java masks the shift distance to 5 bits (int) or 6 bits (long), and D doesn't, so a non-constant distance is written `(n & 31)` or `(n & 63)`. A `>>>` on a byte, short or char operand is widened to int first, as Java does. |
| B14 | primitive casts | Integral narrowing and widening are the same in both languages. A cast from floating to integral goes through `flint.java.internal.primitives` (`d2i`, `d2l`), which saturates and maps NaN to 0 as JLS 5.1.3 does, where D's cast is undefined; a narrower target then narrows as Java does. A compound assignment of a floating value into an integral variable is `x = d2i(x op f)`. |
| B15 | `switch` on an int, short, byte or char | A group that falls through in Java gets `goto case;` (or `goto default;`). D requires a `default:`, so one that only breaks is added when Java has none. A local declared in a group is refused. **In the FIR (ADR-037 Phase B, B6: `control`):** the same, labels as decimal ints (a named constant is refused, as here); a switch on a String is B40, on an enum B42, and arrow cases are B41. |
| B16 | `assert` | Nothing, because Java runs without `-ea` and its assertions don't execute. |
| B17 | `& \| ^ ~` | Integral operands are promoted. Boolean `&`, `\|` and `^` evaluate both sides, as Java does, and are cast back to `bool`. |
| B18 | `Objects.requireNonNull(x[, "msg"])`, `if (x == null) throw new NullPointerException(...)` | On a class reference, it's an explicit check that throws `NullPointerException` (R8). On a `String` or array parameter, R26 drops the check, because a `null` slice is empty in D. The member's row then cites R26. |
| B19 | `String + String` | `~`, with `@nogc` dropped. Two string literals are one constant in Java (JLS 15.29) and become one D literal. An operand that isn't a String (Java's `String.valueOf`) is refused until a rule maps each conversion. |
| B20 | integer `/` and `%` by a variable | `flint.java.internal.division` (`idiv`, `irem`, `ldiv`, `lrem`): `ArithmeticException("/ by zero")` for a zero divisor and `MIN_VALUE / -1 == MIN_VALUE`, where D traps on both. `x /= y` is `x = idiv(x, y)`. |
| B21 | `s.isEmpty()`, `s.equals(t)` on a String variable `s` and a String `t` | `s.length == 0` and `s == t`. A `null` receiver, which throws `NullPointerException` in Java, is R26's empty string here, so the member's row cites R26. A `null` argument is refused. |
| B22 | a call through a class reference held in a local, a parameter or a field of the class | R8's explicit check: `if (x is null) throwNullPointerException();` goes in front of the statement, through the one shared cold helper `flint.java.internal.nullcheck`. Java throws after evaluating the arguments, so the check may move only where that reorders nothing: the statement evaluates its expressions once (not a loop condition or an `else if`), nothing with an effect comes before the call (its arguments included), and the call is not in a conditionally evaluated operand (`&&`, `\|\|`, `?:`). Otherwise the body is refused. A D value type (struct or enum) needs no check; a String or array receiver follows R26. The callee is looked up through the receiver's supertypes and needs a mapped row. **In the FIR (ADR-037 Phase B, B5: `nulls` places the check point, `order` the check):** the callee is javac's resolved method, by its symbol owner; a check after an effect in its statement still goes in front of it, with everything Java evaluated before it moved first into temporaries in Java's order (`auto operand1 = f(); if (x is null) throwNullPointerException(); return operand1 + x.m();`), except a constant, a local or `this`, which read the same; an `else if` whose condition needs a check becomes an `else` block, and an if's, else's or loop's single-statement body that needs one gets braces. A check in a conditionally evaluated operand, a loop's condition or update, or a constructor call's arguments is B36's (B6). |
| B23 | a constructor's `this(...)` and `super(...)` | Among the class's own constructors or the base's mapped ones. A Throwable's base takes R8's `file, line` after Java's arguments (`SuperArguments`), and a Throwable constructor without an explicit `this(...)` or `super(...)` is refused, so R8's caller location is never lost. **In the FIR (B5):** the constructor is the one javac chose, and a Throwable's implicit `super()` is its base's R8 constructor, `super(file, line)`, when the D base has one. |
| B24 | `s.length()` on a String variable | `cast(int) javaLength(s)` from `flint.java.internal.integers`, the UTF-16 count the hand ports already use: a supplementary character counts two (R14). A null receiver is R26's empty string. |
| B25 | `x instanceof T`, `x instanceof T t` on a class reference variable | `(cast(T) x) !is null`. A pattern binding is declared in front of the statement as `T t = cast(T) x;` (a cast has no effect), and the test is `t !is null`. After `if (!(x instanceof T t)) <jump>;` the binding is known non-null. **In the FIR (B6: `nulls`)** so is a binding the left operand of `&&` tested, wherever the right operand reads it (`o instanceof T t && t.x == x` checks nothing), unless the right operand assigns it. |
| B26 | `other.x` on another object of the class | Its D storage, with B22's null check unless the variable is a non-null pattern binding. R11's `equals(Object)` names its parameter `other`; a clashing local takes a trailing underscore. |
| B27 | `synchronized (x) { ... }`, `synchronized` methods | The object's Flint monitor, through the engine-binding rows `java.lang.Object#monitorenter()` and `#monitorexit()` (the JVM's instructions, not Java methods; `$0` is the object): `enterSynchronized(x);` then `scope (exit) exitSynchronized(x);` and the block's statements, inside braces. That is the monitor the `java.lang.Object#wait`/`notify`/`notifyAll` rows bind to (`flint.java.util.concurrent.locks.internal.monitor` over `flint.conc.monitor`, a striped side table of `ParkLock`s keyed by object identity, so an object never synchronized on carries nothing), and a task fiber that waits for it suspends without blocking its worker. A lock other than `this` is evaluated once into a local (`monitor`), after B22's check. A `synchronized` method's body starts with the same two statements on `this`. Without those rows the form falls back to D's `synchronized (x)` (which `wait` and `notify` do not see), as the JDK hand ports write it (`ExecutionException`, `DatagramPacket`, `ExecutorService`). The lock is `this` or a class reference variable; an R23 `Any` lock (Reader's and Writer's inherited `Object lock`) and a static `synchronized` method (D's equivalent locks `typeid(C)`) are refused. A body that locks isn't `pure`, `nothrow` or `@nogc`. E3 round 3, 2026-12-03. **In the FIR (ADR-037 Phase B, B6: `nulls` marks the lock's check, `control` lowers, `order` places the check):** with the engine-binding rows `java.lang.Object#monitorenter()` and `#monitorexit()` (`$0` the object), the block is `{ auto monitor = x; enterSynchronized(monitor); scope (exit) exitSynchronized(monitor); ... }` (`this` is used directly, and a later local named `monitor` takes a suffix), and a `synchronized` method starts with the same two statements on `this`; a row that doesn't resolve refuses the body; without the rows it is D's `synchronized (x)` above. An R23 `Any` lock is refused. Byte-identical to the translator in both forms over the whole JDK. |
| B28 | `try`, `catch`, `finally` | As D writes them. A catch names one mapped exception class, or Java's `Exception` (D's own, R8). Multi-catch is refused, and so are `Error` and `Throwable`, whose D counterparts skip cleanup. A `finally` that jumps (which D forbids) is refused, and so is try-with-resources. `throw e;` rethrows a caught exception. In the FIR (B6: `control`) the same; a multi-catch is B39. |
| B29 | `a.b().c(...)` | The receiver call moves in front of the statement into a local (`auto receiver1 = a.b();`) with B22's check after it. It must be the statement's first effect, and `c`'s arguments may have none, so the order Java evaluates in is kept. **In the FIR (B5, `order`):** what Java evaluated before the receiver call, and `c`'s arguments when they have an effect, move into temporaries too (B22's), so neither is refused. |
| B30 | inherited members | A method or field of a pinned supertype that the class doesn't declare, called or read unqualified through its mapped D symbol (an R24 accessor reads the same without parentheses). Inherited overloads take part in Java's overload resolution. An inherited field is never assigned here. |
| B31 | arrays | `a[i]` on an array variable is `a[checkIndex(i, a.length)]` (`flint.java.internal.arrays`). An index outside the array throws `ArrayIndexOutOfBoundsException` with the JVM's detail, as Java does, and D's own bounds check stays on behind it (AGENTS.md). A store `a[i] = v` needs a `v` without effects, because Java checks the index after evaluating `v`. `new T[n]` is `new T[](checkSize(n))`, which throws `NegativeArraySizeException`; it is refused for `float`, `double` and `char`, whose D default element differs from Java's 0. An initializer becomes a D array literal. `a.clone()` is `a.dup`. A null D array is empty, so Java's `NullPointerException` becomes the index exception (R26). **In the FIR (ADR-037 Phase B, B6: the `arrays` pass)** the same forms, byte-identical; also a compound store `a[i] op= v` with a `v` without effects (Java reads the element before it evaluates `v`): `a[checkIndex(i, a.length)] op= v`, and an empty initializer is `null` (R26). |
| B32 | a String or array compared with `null` | `x is null` on the D slice. An empty D slice (`[]`, `new T[0]`) is also null, where Java's empty array isn't (R26). |
| B33 | a `static final` field of a primitive or `String` type whose initializer is a constant expression (JLS 15.29) but not a literal | A D `enum` over the translated expression: literals, primitive casts, the unary, binary and conditional operators, and names of other constants (the class's own, literal or translated, and other types' through their rows). Java folds constant expressions at compile time and D folds the `enum` the same way, so B4, B13 and B17's semantics hold. Floating-point arithmetic and floating casts are refused, because D may fold them at a higher precision than Java's IEEE double; so is anything with an effect (a call, `new`). Constants that read each other settle to a fixpoint, so none names a pending one. Coordinator workstream P2, 2026-12-03. |
| B34 | a decision the source alone can't make, where javac's attributed tree (`flint.jtree/1`, [jtree-schema.md](phase2/jtree-schema.md)) makes it: `flint-porter --jtree DIR --typed` | Four forms. **Overloads:** where Java's overload resolution as the translator models it finds no applicable overload or several, the call takes the overload javac chose, when exactly one mapped callee has its erased parameter types; an argument javac passes by reference widening passes as it is (D converts a derived class reference implicitly). **`super.m(args)`:** the superclass method javac resolved, called as D's `super.m(args)` (no dynamic dispatch, as in Java); a default method (`I.super.m()`) or a static one is refused. **`Type.FIELD.m()`:** a qualified name javac reads as another type's static field is a B22 call on that field. **Upcasts:** a reference cast javac proves always succeeds keeps its operand, typed as the target. The translator consults the tree only where it would otherwise refuse, so no body it translates without the tree changes. The D compile check and the Temurin oracle check every such body as any other. ADR-037 Phase A, 2026-12-03. |
| B35 | boxing and unboxing (`Integer i = n;`, `int n = i;`, `(Integer) n`, and javac's conversions in arithmetic and conditions) | R5 holds a boxed `Boolean`, `Byte`, `Short`, `Integer`, `Long`, `Float` or `Double` as `Nullable!T` (`std.typecons`). Boxing is `Nullable!int(n)`. Unboxing throws `NullPointerException` for `null`, as Java does (R8), through the shared cold helper: `i.isNull() ? throwNullPointerException() : i.get()` (`flint.java.internal.nullcheck`). The operand is read twice, so it must be a variable; any other operand waits for the FIR `order` pass's temporary. `==` on two boxed values is Java's identity, which a D value can't give, so it's refused, and so is `null` into a boxed variable (it would be `Nullable!T.init`). `Character` has no R5 `Nullable` and is refused (R14). A body that unboxes is neither `nothrow` nor `@nogc`. Applied by the FIR `convert` pass (ADR-037 Phase B, B4); the pre-IR translator refuses these forms. |
| B36 | a null check point the statement can't hoist: in a conditionally evaluated operand (`&&`, `\|\|`, `?:`), a loop's condition or update, or a constructor call's arguments | B22's and B26's check made where Java evaluates the receiver: `((x is null) ? throwNullPointerException() : x).m()` (`flint.java.internal.nullcheck`; its `noreturn` makes the conditional `x`'s type). The receiver must be a variable (a local, a field of this object or a static field), read twice with nothing in between; B29's call result and B25's pattern binding in those places stay refused. The body is neither `nothrow` nor `@nogc`. FIR only (ADR-037 Phase B, B6: `order`); the pre-IR translator refuses these bodies. |
| B37 | `for (T x : a)` over an array | `foreach (T x; a)`: D evaluates `a` once and iterates its elements in order, `x` a copy of each, as Java does. A null D array is empty, so the loop runs no times where Java throws `NullPointerException` (R26). The variable's type must be the element type; a conversion per element, and a for-each over an `Iterable` (`iterator()`, `hasNext()`, `next()` through their rows), are refused. FIR only (B6: `control`). |
| B38 | a label on a loop or a `switch`, `break label;`, `continue label;` | As written: D's labelled `break` and `continue` leave or continue the labelled loop or switch as Java's do. A label on any other statement (a block, an `if`) is refused, since D's labelled `break` leaves only a loop or a switch. FIR only (B6: `control`). |
| B39 | `catch (A \| B e) { ... }` | One `catch` clause per alternative, each with its own copy of the block (Java's alternatives are disjoint classes, so their order doesn't matter, and the caught variable is final). FIR only (B6: `desugar`). |
| B40 | `switch` on a `String` | D's switch on the string, with B15's fall-through and default. Each label is a String literal, as D requires. A null D string selects like `""` where Java throws `NullPointerException` (R26). FIR only (B6: `control`). |
| B41 | a switch statement's arrow cases (`case X -> s;`) | Case groups that never fall through: each ends in `break;` unless its statement always jumps; an expression case is a statement, a block case keeps its braces. A guarded case and switch expressions are refused. FIR only (B6: `desugar`). |
| B42 | `switch` on an enum | D's switch on the D enum, with B15's fall-through and default; each label is the constant spelled through its row. Only where the enum's D type is a D enum (a value type, never null as Java's selector may be); an enum ported as a class is refused. FIR only (B6: `control`). |

**Attributes (jdk-port.md rule 6).** A translated body that is static, private, package, `final`, a constructor, or in a `final` class gets the attributes its forms allow:
- `pure` unless it reads or writes mutable static state or calls an impure callee;
- `nothrow` unless it throws or calls a callee that may throw;
- `@nogc` unless it allocates (`new`, `~`).

A callee's attributes come from its own translation, solved as a fixpoint across the class, or from R8's message constructors. Callees whose attributes are unknown give none. A virtual member gets no inferred attributes, because they would bind every override.

**Helper leaves.** B14, B20, B22, B31 and B36 call small private modules in `flint:java`: `flint.java.internal.primitives`, `.division`, `.nullcheck` and `.arrays`. B24 calls the existing `.integers`. Each is a few functions with unittests on DMD and LDC. As `internal` components they have no probe of their own (the link-closure gate probes public API leaves only). Their bytes count in the probe of every generated leaf that retains them, which declares them in its `leaves` list.

**The behaviour oracle (porter-plan gate (c)).** With `--oracle`, a translated body lands only when its replay passes on DMD and LDC, or when the oracle can't check it at all: then it lands without a replay, reported as `no oracle: <reason>` (an abstract class's body that reads its object, a `byte[]` parameter, a call that blocks or crashes the JVM), and its unittests are the lane's. A replay that disagrees with Temurin always refuses the body.
- **Inputs.** They're sampled from the parameter types (`body.Samples`): boundaries, small values, non-ASCII and surrogate `char`s, and strings beyond ASCII. A `String` is never sampled `null`, which R26 makes `""` in D; a recorded null-String case isn't replayed, the replay notes that once, and the row cites R26 when Temurin threw `NullPointerException` for it. Each call has a 5-second limit on Temurin, and bodies that park without a permit, set a park blocker through Unsafe or `wait` are never called there (`body.Blocking`). The body's own literals are added, integral ones with their neighbours. A reference parameter is sampled with a typed `null` and, where its class has a public constructor over primitives and Strings that its D port declares, one built object; an R23 `Object` parameter with `Any.init` and a String. A case Temurin ends in `OutOfMemoryError` or `StackOverflowError` (the JVM's own limits) is not replayed. With few inputs every combination runs; otherwise a deterministic sample of 48 cases runs, seeded by the element.
- **Goldens.** The inputs run once through the pinned Temurin, `temurin-jdk-21.0.13+9`. A static member is called by reflection. An instance member that never reads its object is called on an instance made without a constructor. The results or thrown exception classes are stored in `api/port-oracle/<upstream>-<tag>/<type>.json` (schema `flint.port-oracle/2`). Each body is keyed by a digest of its Java text, so a changed body records again. A golden's `"extra"` lists inputs a lane adds for branches sampling can't reach; they are recorded and replayed with the rest. Goldens are data recorded from running GPL-CE code; no jtreg source is copied.
- **Objects.** A body that reads its object runs on an object built per case by the class's declared constructor with the most sampleable parameters. That constructor's arguments are sampled with the method's and recorded in the case (`ctor`). A constructor body's cases build the object and call every declared zero-argument observer (a method returning a primitive or a String), recording each result or exception (`observers`, `observed`). A body whose class is abstract and that reads its object has no oracle yet. When the constructor a replay used is refused, the replay is recorded again.
- **Hand-written bodies.** A body a lane wrote in a `port:body` region gets the same golden and replay. A disagreement fails the emit instead of dropping the body (tools/port-spring/README.md, "The JDK lane procedure").
- **Replay.** Each body gets a `@("port:oracle <element>") unittest` after its type. It compares values exactly: floating results by bit pattern, and a lone surrogate as U+FFFD (R14). An exception must have the exact mapped D class (`threw!E`: a body that throws nothing fails its case). The replay is the pinned dfmt's fixed point within 120 columns: a long case binds its call to a local, and spreads its arguments and expected string into locals where dfmt can't wrap it. A runner builds the module with `-unittest`, runs only those unittests, and refuses every body that fails on either compiler.

## Namespaces

Each D namespace has one owner, so a Spring package never collides with Flint's own code:

| Namespace | Holds | DUB names |
| --- | --- | --- |
| `flint.X` | Spring's package `org.springframework.X`, and only that (`flint.http`, `flint.web`, `flint.cache`, `flint.data`, `flint.security`, `flint.ai`, `flint.util`, …) | Spring's artifact name with `spring` → `flint`: `flint:core`, `flint:beans`, `flint:context`, `flint:web`, `flint:webmvc`, `flint:jdbc`, `flint:tx`, `flint:boot`, `flint:boot-autoconfigure`, `flint:boot-starter-web` |
| `flint.java.X` | Java's standard types the APIs expose (`Optional`, `List`, `Map`, `RuntimeException`, functional interfaces, streams, `java.time`) | `flint:java` |
| `flint.jakarta.X`, `flint.jackson.X`, `flint.slf4j`, `flint.micrometer.X`, `flint.reactor.core.X` | the third-party APIs of R1 | one package per upstream artifact |
| `flint.engine.X` | Flint's engines: reactor, web transport, HTTP client transport, SQL, cache, mq, mail, storage, security primitives, AOT runtime (`Any`, `Descriptor`), and the rest | `flint:engine-X` |
| base libraries in the `flint` repository (`flint.arena`, `flint.conc`, `flint.cli`, `flint.config`, `flint.log`, `flint.os`, `flint.serde`, `flint.term`, `flint.test`, `flint.validate`) | the CLI's closure | unchanged |

The framework-side engines that today use `flint.<name>` (`flint.web`, `flint.http`, `flint.reactor`, `flint.data`, `flint.security`, `flint.cache`, `flint.mail`, `flint.ai`, …) move to `flint.engine.<name>`, and their DUB names to `flint:engine-<name>`. This is a mechanical rename, done once, before the split. Base libraries that Spring has no package for keep their names.

**`flint.test` is shared, split by subpackage.** The base library (`flint:test`, in the CLI's closure) owns `flint.test` itself (`package.d`), `flint.test.internal` and `flint.test.sys`. spring-test (`flint:framework-test`) owns its own subpackages under the same root: `flint.test.annotation`, `.context`, `.http`, `.jdbc`, `.json`, `.util`, `.validation` and `.web`, so `MockMvc`, `@MockitoBean` and `RestTestClient` keep Spring's package paths. spring-test has no types in its root package, so the two never collide. The base library must not add a module under any of spring-test's subpackage names, and spring-test must not use `internal` or `sys`.

## Erased types used by the rules

| Type | Purpose |
| --- | --- |
| `flint.engine.aot.Any` | erased value for `Object`-typed APIs: a descriptor and a small inline buffer, with no `std.variant` |
| `flint.engine.aot.Descriptor` | Flint AOT's per-type table: fields, accessors, constructors, annotations. It replaces runtime reflection. |
| `flint.java.util.Optional!T`, `List!T`, `Map!(K, V)` | façades from R5 and R10 |

## Deviations

Each deviation is the smallest change D or the closed world forces. Each row is one file, `api/deviations/D-<AREA>-<n>.json` (`id`, `deviation`, `reason`). To add one, take an ID with `python3 tools/agentctl.py id next D-<AREA>`, add its file, and run `python3 tools/api_differences.py --write`, which renders this table; the API gate fails when it is stale. Parallel lanes never edit the same lines.

<!-- BEGIN GENERATED deviations: tools/api_differences.py --write from api/deviations/*.json -->
| ID | Deviation | Reason |
| --- | --- | --- |
| D-1 | `mixin FlintMain!App;` beside the application class | D's entry point must be a free function |
| D-3 | All-default callback interfaces are abstract classes | D interfaces have no default method bodies |
| D-4 | `Class<T>` tokens are template parameters (R4) | D types are not runtime values |
| D-7 | Typed `null` constants for unrelated overload pairs, including `ClassFilter.NULL` for class filters and delegates | D resolves `null` differently for unrelated types |
| D-8 | No `throws` clauses | D has no checked exceptions |
| D-14 | String indices in UTF-8 internally (R14) | D strings are UTF-8 |
| D-AOP-1 | On `@EnableCaching`, `@EnableAsync`, `@EnableTransactionManagement` and `@EnableAspectJAutoProxy`, `proxyTargetClass` is accepted but has no effect: Flint AOT always generates a subclass proxy, so both settings behave like Java's `proxyTargetClass = true`. The observable difference: in Java, `proxyTargetClass = false` gives an interface-only JDK proxy when the bean implements user-supplied interfaces, so casting it to its concrete class fails (with no such interfaces, Spring already uses a subclass proxy); in Flint the proxy is always an instance of the concrete class. `mode`, on the three that declare it (`@EnableAspectJAutoProxy` has none), supports `AdviceMode.PROXY` only (a missing `mode` reads as `PROXY`); `AdviceMode.ASPECTJ` is a build error, FLINT-E1120, located at the annotated class. | Flint has no runtime JDK dynamic proxies or load-time weaving; Flint AOT generates proxy subclasses at build time (coordinator approval and flint-aot's generator check, 2026-11-26). |
| D-AOT-MEMBER | Java's `AccessibleObject` and `Member` map to `flint.engine.aot.descriptor.MemberDescriptorRef`. It identifies a member by declaring descriptor, kind and table index, and `.init` is an absent member. Its accessors return safe pointers to the generated method, constructor or property metadata. An API that asks for metadata the tables lack (JVM modifiers, backing-field details, a category the generator does not emit yet) throws `UnsupportedOperationException` until the generator adds it. framework-core owns the type, and every lane cites this deviation (coordinator, 2026-11-26). | Flint has no runtime reflection; the published AOT tables replace it. Property entries may describe accessors and need not identify a backing field. |
| D-BEANS-1 | PropertyMatches uses a shared implementation for both kinds of suggestions. Its protected appendHintMessage appends to a ref string (R14). | The matching algorithm can share candidate-name handling. Flint has no Java StringBuilder. |
| D-CONTEXT-1 | Spring's event family (`java.util.EventObject`, `ApplicationEvent` and their subclasses such as `RequestHandledEvent`) takes and returns its `Object` source as a native D `Object` (`getSource()`, the constructors), not R23's `Any`. framework-core owns `ApplicationEvent` and may migrate it to `Any` later. | `ApplicationEvent` landed before R23 and its subclasses must match it; an event source is always a reference object, so `Any` would add nothing but a wrapper (coordinator, 2026-11-26). |
| D-CORE-1 | `DefaultResourceLoader` resolves `file:` locations to `FileSystemResource` until the Java URL contracts land. It percent-decodes the path as Spring does and preserves the literal path when an escape is malformed. | The Java URL contracts needed for `FileUrlResource` are pending. The existing file resource can open the resolved local path. |
| D-CORE-2 | An interface whose Java methods have `Class`-typed overloads (`getBean(Class)`, `convert(Object, Class)`, `getProperty(String, Class)`) declares those overloads as final templates (`getBean!T`) that forward to virtual `<method>Erased` primitives taking Flint AOT descriptors. Code implementing `BeanFactory`, `ConversionService` and the like overrides the `<method>Erased` primitives, not `getBean(Class)` and the other `Class`-typed overloads; callers write `getBean!T` exactly as R4 says. | D cannot overload or override templates across a class hierarchy (templates are not virtual); R4 turns the `Class<T>` token into a template parameter, so the virtual dispatch moves to an erased primitive (coordinator approval, 2026-11-26). |
| D-DATA-2 | Initial offset and keyset positions compare by value. The zero-start position function and the initial positions are created by their factories. | The Java implementation caches these stateful objects. Flint's process-wide instance helper accepts classes with no fields. |
| D-DATA-3 | Typed property paths and the legacy typed sort resolve named D getter aliases. For example, `Sort.sort!Person().by!(Person.getAddress)().by!(Address.getCity)()` sorts by `address.city`. The same chain uses `then!(Address.getCity)()` on a typed property path. A missing intermediate object yields the D result type's `init`, which is null for class references and the type's default value for value types. | Spring reads serialized lambdas or records getter calls through a runtime proxy. Compile-time aliases provide the getter name and return type in Flint's closed world. Java can represent a missing result as null even when the getter's value type is boxed. |
| D-DATA-4 | In `Window!int`, `positionAt(index)` selects by index and `positionAt!int(item)` selects by value. | R5 represents Java's boxed `Integer` as `int`, so the Java overloads otherwise have identical D signatures. |
| D-DATA-5 | `Range.unbounded()` and `Bound.unbounded()` return value-equal instances rather than one shared object (coordinator, 2026-11-26 01:50Z). R17 now states this generally; new entries cite R17. | D shares no object across instantiations of a class template |
| D-DATA-8 | Repository virtual operations use the repository's domain and ID types. `save!Subtype` and `saveAll!Subtype` check subtype results from the same virtual operations. Iterable inputs accept subtype views, and the explicitly typed list result contains the saved entities in backend order. | D dispatches interface templates statically and selects the virtual `save(T)` for an ordinary call. D's generic collections have distinct types for distinct element types. |
| D-DATA-10 | `PersistentEntityInformation!(T, ID)` infers the property type `P` from the `PersistentEntity!(T, P)` constructor argument and delegates through the shared metadata interface. | D has no wildcard type argument. Constructor inference retains the type check and reuses one repository adapter across property types. |
| D-DATA-11 | Alias has a private constructor and two private implementations. The fieldless empty implementation supplies the shared Alias.NONE under R17. | Flint's allocation-free shared object support accepts classes without fields. The private constructor keeps the abstract base closed to clients. |
| D-DATA-12 | BasicPersistentEntity binds identifier and version readers from registered descriptors and rejects duplicate identifier or version registration before adding the property. | Flint uses explicit closed-world type descriptors under R4. Early validation keeps the persistent metadata consistent when callers handle a mapping exception. |
| D-DATA-13 | PersistentPropertyAccessor uses the entity type and its concrete property type. BasicPersistentEntity accepts an erased bean and validates its runtime type before constructing an accessor. Accessors use the registered property value representation and require a descriptor setter for writes. | D has no wildcard type parameter or virtual generic method. Explicit descriptor callbacks preserve class identity and allow a value-type bean to be updated in accessor-owned storage. Immutable bean replacement and accessor factories are deferred. |
| D-DATA-14 | PersistentEntity annotation lookup takes a ClassRef and returns a read-only erased Any for the merged annotation value. | D interfaces cannot dispatch a generic return type virtually. The class token selects the registered annotation and const protects the shared descriptor value. |
| D-DATA-15 | BasicPersistentEntity returns a read-only snapshot of matching properties in current property order, using inverse association properties when no ordinary property matches. | A snapshot reflects explicit property registration and sorting and protects entity metadata from iterator mutation without a mutable annotation cache. |
| D-DATA-16 | BasicPersistentEntity stores explicitly registered associations in a list. Without a comparator it preserves registration order and ignores equal associations. With a comparator it orders by the inverse property and retains the first association when keys compare equal. | Associations are registered during metadata construction. A lazily allocated list preserves iterator order and uniqueness without requiring a separate tree collection. |
| D-DATA-17 | PersistentPropertyAccessorFactory is typed to the entity and property types and receives an erased bean. The configuration method rejects a null factory. | D cannot dispatch generic virtual methods or represent a wildcard entity. The entity validates the bean before it delegates, and invalid configuration leaves the current accessor factory in place. |
| D-DATA-18 | BeanWrapperPropertyAccessorFactory is typed to each entity and property pair and supports entities with registered descriptors. Its wrapper uses registered getter and setter callbacks and retains an owned copy of a value-type bean. | The typed factory follows D-DATA-17. Registered descriptors provide the supported property operations and preserve bean ownership across the accessor boundary. Immutable replacement remains deferred. |
| D-DATA-19 | The wildcard PersistentProperty<?> uses the zero-argument PersistentProperty!() interface. Typed PersistentProperty!(P) refines that shared metadata view. | D has no wildcard template arguments. The shared view accepts properties with different concrete types while typed entity and association APIs keep their property type constraints. |
| D-DATA-20 | Parameter is typed by its owning entity and property type, and keeps the declared parameter type in TypeInformation. The constructor reads merged descriptor annotation records, with a null slice representing an empty table. | Registered descriptor metadata supplies annotation values and type names in the closed-world port while preserving the owning entity lookup for transient properties. |
| D-DATA-21 | InstanceCreatorMetadata is typed to the entity and property pair. The wildcard maps to InstanceCreatorMetadata!(), which shares property membership, parameter count and parameter presence queries. BasicPersistentEntity derives creator parameters from registered constructor descriptors, preferring PersistenceCreator, canonical, no-argument and sole candidates in that order. | Descriptor metadata supplies declared argument names and types. A read-only parameter list preserves order and allows creator metadata to be shared after initialization. |
| D-DATA-22 | BasicPersistentEntity computes property population requirements from its current explicit property registration. | Startup callers may register more properties after reading metadata. Rechecking the predicate prevents an earlier lookup from hiding a subsequently added ordinary property. |
| D-DATA-23 | PreferredConstructor implements the typed InstanceCreatorMetadata contract and exposes a read-only ConstructorDescriptor with a read-only list of Parameter values. PreferredConstructorDiscoverer uses an explicit descriptor table for the type overload and the entity's registry for the entity overload. | Registered constructor descriptors provide the parameter order, merged annotations and canonical marker for closed-world discovery. BasicPersistentEntity caches the selected metadata after successful discovery. |
| D-DATA-24 | ParameterValueProvider and PersistentEntityParameterValueProvider are typed to the owning entity and property pair. ParameterValueProvider and PropertyValueProvider return Any from their virtual lookups. | D cannot dispatch a generic virtual return type. Parameter metadata keeps the registered owner and declared type, and Any retains exact value types and reference identity across the callback. |
| D-DATA-25 | EntityInstantiator binds the entity and property pair on the interface. EntityInstantiators looks up the supplied PersistentEntity by its exact ClassRef. The fallback and custom map values use the common EntityInstantiator!() view. The map constructors bind the R10 map lookup only when a caller supplies the map. A selected strategy must implement the entity and property pair being looked up. With no custom strategy, it selects the registered constructor strategy. The strategy invokes the selected ConstructorDescriptor. When no creator is selected, it uses the type descriptor's registered default callback. Default construction failures preserve a BeanInstantiationException with the type's name and any callback cause. MappingInstantiationException records the entity name token, wildcard creator metadata and ordered arguments when available. | D cannot dispatch a generic virtual method. Closed-world construction uses the registered safe callback with the typed parameter provider. Diagnostics render the selected signature using the declared D type names and preserve the supplied values and cause. |
| D-DATA-26 | PersistentPropertyPath keeps ordered Iterable traversal. Its Converter overload binds the concrete property type and also accepts a D delegate. Parent and extension paths use Flint's List.subList snapshots. The internal default path offers append and actual-type matching when its property type derives from AbstractPersistentProperty. | Iterator-backed Streamable inheritance is still deferred. D has no Java lower-bounded generic wildcard, and an R9 delegate covers callable converters. The descriptor-backed base supplies declaring-owner and actual type metadata without adding required methods to handwritten property implementations. |
| D-DATA-27 | Streamable is an Iterable and stream Supplier. Supplier-backed sources obtain a fresh stream each time. Implementors provide stream() until the lazy Iterable-to-Stream bridge is available. The D variadic factory and concatenation retain a snapshot of their input arrays. A no-argument concatenation overload keeps zero arguments distinct from a null slice. Transformation overloads bind concrete callback types and accept delegates. Generic map and flatMap are nonvirtual. The default toStreamable collector uses the R10 apply(T[]) protocol and builds an owned repeatable source. | The current Stream APIs cannot lazily pull from an arbitrary iterator. Copying variadic slices gives each source an owned sequence. D may represent zero-length arrays as null; the separate zero-argument overload preserves the Java distinction. D cannot express Java lower-bounded wildcard callbacks in these interfaces or dispatch a generic virtual method. Sequential D Stream.collect dispatches through structural collectors rather than Java's nominal Collector. |
| D-DATA-28 | AbstractPersistentProperty resolves the declared property name through its owner. The D constructor accepts a name and PersistentEntity!(), whose common metadata view exposes type and TypeInformation regardless of entity or property binding. Actual type comes from the resolved TypeInformation. Association-specific type selection remains deferred. | The Java constructor accepts a reflective Property and SimpleTypeHolder, which remain deferred. D cannot express Java wildcard entity parameterizations directly. The distinct interface behind the wildcard alias preserves deduction of the bound entity and property types. |
| D-DATA-29 | InvalidPersistentPropertyPath uses the root type for an empty prefix and the resolved leaf's declared TypeInformation otherwise. Nonempty paths require an AbstractPersistentProperty-backed leaf. Suggestions use distinct registered property names in match order. | The descriptor merges names from fields and accessors. Its names replace the union of reflective field and writable JavaBeans property candidates; an unregistered type supplies no candidates. A nonempty prefix needs descriptor-backed type metadata without adding required methods to existing handwritten properties. |
| D-IO-2 | `PrintWriter` records an `InterruptedIOException` from its sink in its error state. Java instead restores the current thread's interrupt flag and leaves the error state unchanged. | Flint has no per-thread interrupt flag: a stream is confined to one fiber, and interruption is not modelled (AGENTS.md). The error state keeps the failure observable. This deviation is removed when an interrupt flag or equivalent cancellation state exists. |
| D-JACKSON-1 | Java's `null` `JsonToken` (no token, end of input) is `JsonToken.NOT_AVAILABLE` | A D enum has no null; blocking parsers never otherwise report `NOT_AVAILABLE` |
| D-JACKSON-2 | `JsonNode.properties()`, `propertyNames()` and `values()` return D arrays | Cheaper than `flint.java.util` sets; R10 allows conversion |
| D-JACKSON-3 | `JsonMapper.Builder.changeDefaultPropertyInclusion(valueInclusion, contentInclusion)` takes the two settings instead of an operator over `JsonInclude.Value` | `JsonInclude.Value` is not ported; Boot sets exactly these two |
| D-JACKSON-4 | `JsonFormat.with` is `with_` | `with` is a D keyword |
| D-JACKSON-5 | Generators write to an `OutputSink` delegate (or a `ByteArrayBuilder`) | Stands in for `java.io.OutputStream` (R9) |
| D-JACKSON-6 | A null D array writes as `[]` (`""` for Base64 `byte[]`), not `null` | D's `[]` is null; an empty array and a null one can't be told apart |
| D-JACKSON-7 | `@JsonNaming` binds only `PropertyNamingStrategies`' standard strategies | No construction from a class name (closed world); a custom strategy needs an explicit binding API first |
| D-JACKSON-8 | `StreamWriteConstraints.overrideDefaultStreamWriteConstraints` is excluded. `Builder.maxNestingDepth(-1)`, `JsonPointer.compile` with a nonempty expression missing its leading slash, and `JsonPointer.appendIndex` with a negative index throw D `Exception` with Jackson’s diagnostic. `JsonPointer.append(null)` on a nonempty pointer throws D `Exception` with "Cannot append a null JSON Pointer". Use `IllegalArgumentException` for the first three failures and `NullPointerException` for the last when the dependency-free `flint.java.lang` exception leaf is available. | Framework packages keep no mutable module-level state. Standalone jackson-core has no `flint.java` dependency. |
| D-JACKSON-9 | A `java.util.Date` `@JsonFormat` `timezone` must be UTC, GMT or a fixed `GMT±hh:mm` offset; any other ID throws `InvalidDefinitionException` instead of falling back to GMT as `TimeZone.getTimeZone` does. Dates format and parse with the names of Flint's locale data: root and English, and without registered locale data every locale has java.base's root or English names (D-JDK-12); a pattern with names in a `locale` whose names the registered data does not keep throws | Region zones need the time-zone database, which Flint has not ported; refusing is safer than writing a wrong offset. Other languages' date names would need more locale data than flint:java-locale keeps |
| D-JACKSON-10 | `java.util.Date` reading and `@JsonFormat` pattern and time-zone writes are in `JavaUtilDateModule` (`flint.jackson.databind.module_`). Plain Date writes are built in. Two places register the module: Flint AOT's generated `JsonMapperBuilderCustomizer`, whenever the application's described types hold a `Date`, and the templated `ObjectMapper` methods (`readValue!T`, `treeToValue!T`, `convertValue!T`, `writeValueAsString!T`, `writeValueAsBytes!T`, `writeValue!T`, `ObjectWriter.writeValueAsString!T`) when `T` holds one at any depth. One path remains: Flint's erased methods (`readValue(content, typeName)`, `convertValue(Any, typeName)`) on a mapper built by hand over descriptors the user added, for a type holding a `Date`, without `addModule`. Spring code cannot reach it, since it names types by `Class<T>` (`readValue!T`) or uses Boot's mapper. That path throws `InvalidDefinitionException`: "`java.util.Date` is read, and formatted with a @JsonFormat pattern or time zone, by JavaUtilDateModule, which this mapper does not have: register it with JsonMapper.builder().addModule(new JavaUtilDateModule()) (deviation D-JACKSON-10)". The test "java.util.Date: plain writes need no module; erased reads without one name JavaUtilDateModule (D-JACKSON-10)" in framework/jackson-databind/tests/java_util_date_test.d pins it. When `readerFor` or `TypeReference` are ported, they must register the module the same way the templated methods do, with tests. | Jackson builds Date support into every mapper; linking it everywhere costs every web app about 70 KB of calendar and parsing code, when the error body only writes a Date. A build-time check on the erased path would have to make `JsonMapper.Builder.descriptors()` reference the module, which links it into every application and defeats pay-for-use. |
| D-JACKSON-11 | `JsonNode.requiredAt(String)` is final. Subclasses can override the protected `_at(JsonPointer)` traversal hook. Both `TokenStreamContext.pathAsPointer()` and `TokenStreamContext.pathAsPointer(boolean)` are final and return `JsonPointer`. | No Jackson 3.1.8 subclass overrides the string overload. Moving it out of the vtable lets the linker discard unused pointer compilation and removes 4,880 loadable bytes from gs-rest-service and 4,184 from petclinic-rest in matched Oz builds. Jackson 3.1.8 also has no subclass overrides of the two context overloads. Keeping these accessors out of the context vtables allows apps to discard their pointer code when they do not call the accessors. |
| D-JACKSON-12 | The parser follows `Character.isJavaIdentifierStart` and `isJavaIdentifierPart` exactly through U+00FF. Above U+00FF every code point counts as an identifier part and none as a start. Where a value or a literal (`true`, `false`, `null`, `NaN`, the Infinities) meets such a code point, Flint can draw the token's boundary differently from Jackson, so the same input can return a token in one and throw in the other. `true。` throws an unrecognized-token error on Flint's first `nextToken`, where Jackson returns `VALUE_TRUE` and fails on the next one. A value starting with `été` is Jackson's unrecognized token in both; one starting with `㑖` reports an unexpected character, where Jackson reports an unrecognized token. Which call throws, which error it is and its text can differ; valid JSON never reaches these paths. | jackson-core depends only on serde and engine-aot and has no Unicode identifier tables; exact tables would add several kilobytes to every application for inputs that are already malformed JSON |
| D-JDBC-1 | A JDBC driver package (`flint:postgresql`, `flint:sqlite-jdbc`) is linked through its `META-INF/services/flint.java.sql.Driver` listing, which Flint AOT turns into a `static import` in the application's registry (`30cebc6a`); the driver module's `shared static this()` registers it with the `DriverManager`, and constructing it enables the engine driver. Flint AOT runs only for `@FlintBootApplication` projects, so a plain `flint:jdbc` or `DriverManager` program without Boot enables its driver itself: `flint.engine.jdbc.enablePostgres()`/`enableSqlite()`, or by importing and constructing the driver class. | In a static link nothing references an unimported module, so Java's class-path autoloading has no equivalent without a build step; the engine links a native driver only when it is enabled (performance playbook S-1a). |
| D-JDBC-2 | JDBC health (`DataSourceHealthIndicator`, `DataSourceHealthIndicatorProperties`, `DataSourceHealthContributorAutoConfiguration`) lives in the glue library `flint:boot-jdbc-health` under its Spring names, which the resolver adds whenever `flint:boot-jdbc` and `flint:boot-health` are both resolved (docs/spring/phase1/boot.md) | Flint has no optional dependencies, and `@ConditionalOnClass` asks about the dependency closure, so boot-jdbc cannot depend on boot-health |
| D-JDK-2 | A throwable's suppressed list rides on D's collateral `next` chain as a hidden holder linked directly after the throwable, ahead of any collateral exceptions druntime chains during unwinding. Code that walks `next` sees the holder unless it uses `flint.java.lang.collateralNext`, which steps over it; druntime's uncaught-exception printout shows the holder as Java-style `Suppressed:` lines. `addSuppressed` and `getSuppressed` otherwise behave as in Java on every throwable. | D's `Throwable` has no slot for a list, and adding a field to Flint's exception roots changes every root's layout and links the storage into each program that constructs one. The holder costs nothing until `addSuppressed` is called and gives Java's list semantics on D's own throwables too. |
| D-JDK-3 | InvalidPathException formats its message when constructed. A subclass overriding getReason() changes that getter while getMessage() retains the formatted constructor reason. | Flint's RuntimeException.getMessage() is pure, nothrow and @nogc. Caching the message preserves ordinary OpenJDK formatting and the shared exception accessor contract. |
| D-JDK-6 | `ThreadLocal` and `InheritableThreadLocal` values belong to the current fiber, and `Thread.currentThread()` is the current fiber's facade. Code that relies on several fibers sharing one OS thread's value sees separate values. This matches Java's behaviour for virtual threads, where each virtual thread has its own `ThreadLocal` values; it differs only for code that expects platform-thread sharing. | Flint schedules work on fibers; `FiberLocal` is the only per-execution storage framework packages may keep (AGENTS.md; coordinator approval, 2026-11-26). |
| D-JDK-7 | `SecureRandom` reports the Java algorithm names `DRBG` and `NativePRNG`, but both use a per-instance pinned OpenSSL CTR-DRBG with AES-256-CTR. `generateSeed` and `getSeed` read the pinned OpenSSL SEED-SRC, in chunks up to its request-size limit. Pinned Temurin's default `DRBG` is Hash_DRBG with SHA-256 and reports 128-bit reseed-only parameters, and its `NativePRNG` is a different provider. A failed partial provider write clears the whole destination. | AGENTS.md forbids new cryptographic implementations and requires the pinned OpenSSL wrapper. The Java names stay so that Spring callers keep selecting the algorithms they name. DRBG parameter objects remain deferred. |
| D-JDK-8 | `InetAddress.getByName`, `InetAddress.getAllByName` and `new InetSocketAddress(String, int)` resolve IPv4 and IPv6 address literals as Java does, but no host name: the name service finds nothing, so a host name throws `UnknownHostException` with the host name as its message (the socket address stays unresolved). Java's own fallback still applies, so `localhost` in any case gives the loopback address `localhost/127.0.0.1`. An IPv6 literal with an interface-name scope (`fe80::1%eth0`) throws `UnknownHostException("no such interface ...")`, because no network interface is known. | `getaddrinfo` blocks, so calling it from a fiber would stall the reactor thread. Host-name resolution needs an engine resolve API, run off the fiber, that the engine owner and integration owner agree on (framework-core, 2026-11-27; routed to web-http). `NetworkInterface` waits for the network engines. java.net binds to the resolver through `java.net.spi.InetAddressResolverProvider` when it exists. The coordinator approved this deviation on 2026-11-27; it is removed when java.net's binding to an `InetAddressResolverProvider` lands. |
| D-JDK-9 | `Thread.start`, `Thread.join` and `Thread.sleep` are ported over an installable logical-thread provider: `flint:java-sys` starts a real OS thread per `Thread.start` and parks join and sleep on `flint.conc.park`. `Thread.start` on an already-started thread throws `IllegalStateException`, because the `IllegalThreadStateException` leaf is not ported yet; the default uncaught-exception handler keeps the exception on the `Thread` (`uncaughtError`) because Flint has no `ThreadGroup` or standard stream to print it; `getState` reports `NEW`, `RUNNABLE` and `TERMINATED` only; and `Thread.sleep` on a reactor fiber blocks the OS thread because no fiber sleeper provider is installed yet. | A thread started here is a Java platform thread, as Java's `Thread` is; `java.util.concurrent`'s waits keep using `currentThreadState` and reactor parking. The remaining items are the leaf exception and a fiber sleeper, both follow-ups. |
| D-JDK-10 | `java.util.Properties` inherits `java.util.Hashtable`, whose public methods Java synchronizes on the instance monitor. Flint's `flint.java.util.Properties` is a `LinkedHashMap`-backed port without that per-instance monitor, so callers that share one `Properties` between fibers or threads must serialize their own access. As in Java, a single accessor is atomic for the caller while a read-modify-write sequence is not. | Flint's per-fiber scheduling keeps configuration on the fiber that built it, and the collection ports are plain containers with no intrinsic lock (ADR-030, fiber-local state). Adding Hashtable's monitor to every operation would charge unsynchronized single-fiber configuration with locking and would not make Java's compound operations safe anyway; shared mutable state is protected explicitly under R-4. |
| D-JDK-11 | `Locale.getDefault()` reads the POSIX locale from `LC_ALL`, then `LANG`, on every call; `C`, `POSIX` or no value gives `en-US`. Java instead derives one process-wide default from startup properties and exposes `Locale.setDefault`, which Flint does not provide. | Framework packages keep no mutable module-level state (AGENTS.md; ADR-030 per-fiber state), so a process-wide locale default cannot be stored or replaced. Reading the environment per call makes the JDK's effective default available without that mutable state. |
| D-JDK-12 | Locale data is opt-in at composition. Without registration the locale engine (flint:java-locale) answers exactly as a Java runtime without the `jdk.localedata` module (Temurin with `--limit-modules java.base`): the CLDR and COMPAT root and English bundles, every other locale falling back through Java's candidate chain to root. An application that needs other locales registers them in its composition root, all at once with `flint.java.locale.all.registerAllLocales()` or one language family at a time with the functions of `flint.java.locale.languages` (`registerFrenchLocales()`, ...). With the complete set registered every locale-sensitive JDK type answers as Temurin 21 with its full CLDR provider (numbers and currency symbols for every locale; dates and display names for root and English, other display locales throwing `UnsupportedOperationException`). With families registered, a locale whose language (`Locale.getLanguage()`) belongs to one of them answers exactly as with the complete set, its `Collator` tailoring included, and every other locale exactly as without registration (with the root collation rules). The available locales (`Locale.getAvailableLocales()` and the format services', one set sorted by language tag) are then java.base's and the registered families' locales, the same set whatever the registration order: the locales a runtime with only those languages' data lists. A family is the languages whose CLDR chains cross (Norwegian no, nb and nn; English and Hindi, as hi-Latn's parent is en-IN) with the languages without data whose aliases or irregular parents lead into it (sh, cnr and scc for Serbian, ht for French). So with only French registered, fr-CA and ht answer as Temurin does, while de-CH answers from root and en-GB from en, as without jdk.localedata. | jdk-port.md rule 4: every program that formats a number would otherwise link every locale's tables (about 140 KB in the `DecimalFormatSymbols` probe). Coordinator decision on E2, 2026-12-03 (cap raise 83bce87fec rejected), and per-language registration (E2 round 2): a program that registers French links the French partition, the shared root bundles and the complete resolver (84 KB in the `flint.java.locale.languages` probe, O3) instead of every language (237 KB). The registration is one process-wide slot, as `LoggerFactory.installProvider`'s (D-SLF4J-1), holding an immutable list of the registered sets. |
| D-JDK-13 | `Locale.getDisplayName` of a locale with a Unicode `tz` extension type (such as `en-u-tz-usnyc`) throws `UnsupportedOperationException`. Java names the type through `TimeZoneNameUtility`, with the generic time-zone display name of the CLDR short ID ("Eastern Time"), or the type itself for an unknown ID. | The locale engine keeps no time-zone display names (jdk-port.md rule 4: they are a separate, large table set), and without them Flint cannot tell a known short ID from an unknown one, so any answer could be wrong. A typeless `tz` key needs no names and is displayed as Java displays it. |
| D-JDK-14 | `DateFormatSymbols` time-zone names are opt-in at composition: after `flint.java.locale.timezones.registerTimeZoneNames()`, `getZoneStrings`, `equals` and `hashCode` answer as Temurin 21 for every locale whose zone strings are Temurin's CLDR root or English table or the COMPAT adapter's JRE table: every locale while the java.base data answers for it (D-JDK-12), and with locale data registered the locales whose names on the full runtime are exactly one of those tables (en, en-US and nine more English locales, 276 root ones, th-TH-TH). Without the registration, or for any other locale, `getZoneStrings` returns a copy of what `setZoneStrings` set and otherwise throws `UnsupportedOperationException`, and `equals` and `hashCode` compare and hash the zone strings as set, a locale's own unkept zone names counting as unset. Java loads the locale's zone names (`TimeZoneNameUtility.getZoneStrings`) on first use, so without them its `hashCode` differs from Flint's unless zone strings were set, and two instances of locales whose zone names differ but whose other symbols agree are unequal in Java and equal in Flint. | jdk-port.md rule 4: the names are about 50 KB of tables (602 English, 587 root and 597 COMPAT rows of seven names; 1,407 distinct strings), which every program that formats a date would otherwise link, so they are opt-in like the locale data (coordinator, E2 round 3). Other locales' names (CLDR TimeZoneNames for every locale) are not kept; throwing instead of answering with another locale's names keeps every answer Temurin's, and the equality and hash rules keep `DateFormatSymbols` usable as a value without them. `SimpleDateFormat` in Flint does not format localized zone names yet. |
| D-JDK-15 | `Collator.setDecomposition(FULL_DECOMPOSITION)` throws `UnsupportedOperationException`. `NO_DECOMPOSITION` (the mode `Collator.getInstance` sets) and `CANONICAL_DECOMPOSITION` (Unicode NFD, also what the `kk` extension selects) behave as Java's, including `IDENTICAL` strength and `CollationElementIterator` offsets. | jdk-port.md rule 4: the compatibility decompositions (NFKD) would be about 40 KB of tables linked into every program that collates, because the mode is chosen at run time. `java.text.Normalizer` is its own package (flint:java-text-normalizer, over the pinned utf8proc), which a collator does not link; the canonical decompositions are kept because `RuleBasedCollator`'s table builder needs them for every collator. |
| D-JDK-16 | With the complete locale set registered (`flint.java.locale.all.registerAllLocales()`), `BreakIterator.getWordInstance` and `getLineInstance` throw `UnsupportedOperationException` for a Thai locale (language `th`), where Java returns its dictionary-based iterator. Without registration every locale, Thai included, gets java.base's rule-based iterators exactly as Java without the `jdk.localedata` module does; the character and sentence instances are Java's for every locale either way. | Java's Thai word and line iterators read a 308 KB word dictionary (`thai_dict`) through `DictionaryBasedBreakIterator`, which is not ported; answering with the rule-based iterator would silently give different boundaries for Thai text. |
| D-JDK-17 | Java's wildcard types `ForkJoinTask<?>`, `CountedCompleter<?>` and `CompletableFuture<?>` are the non-template bases `ErasedForkJoinTask`, `ErasedCountedCompleter` (an interface) and `ErasedCompletableFuture`, to which every `ForkJoinTask!V`, `CountedCompleter!T` and `CompletableFuture!T` converts, and `Void` results are `Object` (always null). The generic methods Java dispatches virtually (`CompletionStage`'s `thenApply` family, `CompletableFuture.newIncompleteFuture`, `ForkJoinPool.submit` and `newTaskFor`) are final templates that a subclass cannot override. `join`, `invoke` and `get` rethrow a task's failure as the same exception object; Java builds a copy of the exception's class through reflection when the waiter is another thread. `CompletableFuture.toString` starts with the class name instead of Java's identity string. | D templates are not virtual and D has no variance, so R27's `X!Object` for `X<?>` would reject a `ForkJoinTask!int`; the erased bases hold the non-template engine once (jdk-port.md rule 3). Reflective construction is out of scope (`runtime-reflection`). |
| D-JDK-18 | `ForkJoinPool` starts its workers itself as daemon native threads that run under their `ForkJoinWorkerThread` identity, not through `Thread.start`, so `isAlive`, `getState` and `join` report a worker as never started. A pool starts workers on demand up to its parallelism and spares for blocked joins and `managedBlock` up to `maximumPoolSize`, and never trims an idle worker while it runs (`corePoolSize` and the keep-alive are checked but unused). After a pool terminates, its workers park until `awaitTermination` or `close` joins them. The common pool is created on first use with the processor count minus one (at least one) as its parallelism; the `java.util.concurrent.ForkJoinPool.common.*` system properties are not read, and there is no thread group, context class loader or `InnocuousForkJoinWorkerThread`. `ForkJoinPool.toString` starts with the class name instead of Java's identity string. | A thread that exits while the D runtime terminates can crash the process (0a94039f75), so a worker exits only when its pool joins it, and a common-pool worker idles for the life of the process as Java's daemon worker does. `Thread.start` makes a non-daemon thread, which would keep a program that never shuts a pool down from exiting. |
| D-JDK-19 | SunJCE's `AlgorithmParameters` for AES, GCM and ChaCha20-Poly1305 are opt-in at composition: after `flint.javax.crypto.parameters.registerCipherParameters()`, `AlgorithmParameters.getInstance` gives them with Temurin's encodings, checks, messages and `toString`, `Cipher.getParameters()` returns them (with a random IV before `init`, as SunJCE) and `Cipher.init(..., AlgorithmParameters, ...)` reads them. Without the registration those `getInstance` calls throw `NoSuchAlgorithmException`, as for a name no provider offers, and `Cipher.getParameters()` returns null. OAEP parameters have no implementation either way, so an OAEP cipher's `getParameters()` is null. `getParameterSpec(Class)` is not ported (R4). | jdk-port.md rule 4: the parameter engines (DER encoding and parsing, hex dumps, the SPIs and the `AlgorithmParameters` facade) are about 20 KB, which `Cipher`'s virtual `getParameters` and `init` would otherwise link into every program that encrypts (+17 % on the `Cipher` probe). flint:java-security, which declares `AlgorithmParameters`, can't import the `javax.crypto.spec` specs these implementations take, so flint:java-crypto registers them in one process-wide slot, as the locale data registration does (D-JDK-12). |
| D-JPA-1 | The Jakarta Persistence and Criteria public modules selectively re-export mutually referencing interfaces from the internal `flint.jakarta.persistence.contracts` module. Mapping annotations are declared in a leaf and available from `flint.jakarta.persistence`. | Java packages may reference each other. Flint requires an acyclic D import graph and keeps the original public import paths. |
| D-JPA-2 | Jakarta built-in option enums such as `LockModeType` remain D enums. `EntityManager` option overloads accept them at the API boundary, as in `em.find!Owner(id, LockModeType.PESSIMISTIC_WRITE)`. Provider-defined options use `FindOption` and `RefreshOption`. | D enums cannot implement interfaces. The enum keeps `NamedQuery.lockMode` a compile-time UDA value. |
| D-MICROMETER-1 | `Tags` and `KeyValues` have private constructors and private concrete implementations. Their `of`, `and` and `concat` overloads use typed null values (D-7). | The fieldless empty implementations reuse Flint's allocation-free Java constant support. D's overload resolution needs an explicit type for null across unrelated string, element and iterable overloads. |
| D-MICROMETER-2 | `Observation.ContextView` is a public alias to a module-private interface. Reflection reports the declaring name `flint.micrometer.observation.ObservationContextView`. | D resolves base interfaces before nested types. Declaring the shared return type at module scope allows `Observation` to extend `ObservationView` and expose the same type from both names. |
| D-MICROMETER-3 | The typed `ObservationConfig.observationHandler` and `observationConvention` overloads are D templates. Registry implementations in the module override their erased append hooks. | Java erases the context types of `ObservationHandler<?>` and `GlobalObservationConvention<?>`. D preserves each specialization at the call site and binds its support callback before erasing registration. |
| D-NET-1 | `java.net.URL.equals` and `hashCode` compare the normalised URL and never resolve DNS; `URI` keeps Java's semantics (coordinator, 2026-11-26 01:55Z) | Java's DNS-based equality blocks on network I/O inside `equals`, which fibers cannot allow, and makes hashing nondeterministic |
| D-NET-2 | The default charset of the deprecated one-argument Java form encoding and decoding methods is always UTF-8. Flint has no `file.encoding=COMPAT` override. | The Flint charset facade uses UTF-8 as its platform default. Java 21 uses the same default and provides a compatibility property for platform encodings. |
| D-SLF4J-1 | `LoggerFactory.installProvider` binds a provider; the default writes through `flint.log` | Closed world: no `ServiceLoader`; Java's default would be the NOP logger |
| D-SLF4J-2 | `Logger.debug` is `debug_` | `debug` is a D keyword |
| D-SPEL-1 | Java's `new TypedValue(value)` becomes `TypedValue(value)`. `TypedValue.NULL` remains a member. `BooleanTypedValue.forValue` returns a `TypedValue` directly when that factory is ported. | A `TypedValue` is copied by value so small values and null require no wrapper allocation during expression evaluation. D structs have no subclasses. |
| D-SPEL-3 | `StandardEvaluationContext.setDescriptorTable(const DescriptorTable)` configures property and array index reads before sharing the context (R4). Spring API callers can receive a context configured by application composition. | Property and array index reads use the application's generated descriptor table. Flint has no runtime class discovery. |
| D-SPEL-4 | SpEL string indexing returns U+FFFD for either UTF-16 half of a supplementary character. Indices and length remain UTF-16 code units (R14). | Java `String.charAt` can return a lone surrogate. Flint's UTF-8 strings use the replacement character for that result. |
| D-SPEL-5 | StandardEvaluationContext.getTypeConverter is final and available on the concrete context. The EvaluationContext interface member remains deferred until converter dispatch is wired for indexed assignment. | A virtual lazy getter links the entire default conversion registry into a read-only context. The matched O3 read-only probe added 105,344 loadable bytes with virtual dispatch. The final getter keeps default creation available to callers while leaving the registry out of read-only executables. |
| D-TEST-1 | `JsonComparator.of` uses the Jackson tree for Spring's strict and lenient JSON comparison modes. `ContentResultMatchers.json` accepts an explicit comparator or delegate. | Spring 7.1 discovers JsonUnit or JSONassert on the classpath. Flint's closed world uses one built-in comparator, with an explicit hook for custom behavior. |
| D-TEST-2 | `JsonPathExpectationsHelper` is a value holding a compiled path. `evaluateJsonPath` returns a Jackson `JsonNode`. The Flint-specific `evaluate` method now returns `JsonNode[]`. | The test API uses Flint's Jackson tree and supports root, member, index, wildcard, and named recursive-descent selections. Jayway filters, provider configuration, and typed provider binding are deferred. |
| D-VALIDATION-1 | Hibernate Validator registers itself with `Validation` when linked in | Replaces `META-INF/services` discovery |
| D-VALIDATION-2 | `ConstraintViolation<T>` is erased: beans and values are `Any`, classes are Flint type names | Erased core (ADR-030 section 5, R4) |
| D-VALIDATION-3 | Whole-input regex matching stops after 20,000,000 VM steps with a budget exception. Hibernate Validator maps the exhausted match budget to HV000028. | The bounded engine keeps a backtracking match from stalling a request thread. Java does not impose this bound. |
<!-- END GENERATED deviations -->

## Exclusions

An excluded element names one of these categories in `api/mapping.json`:

| Category | Examples |
| --- | --- |
| `jvm-runtime` | `ClassLoader` APIs, `Instrumentation`, `spring-instrument`, the CGLIB and ByteBuddy runtime, Objenesis |
| `jvm-platform` | JMX, JNDI, JSP, Java serialization, JFR, CRaC, RMI |
| `runtime-reflection` | classpath scanning at runtime, `RuntimeHints` (a no-op in Flint, since Flint AOT generates the equivalent), load-time weaving, `@Configurable` |
| `packaging` | `spring-boot-loader` (jar launcher), buildpacks, WAR deployment, `SpringBootServletInitializer` |
| `devtools` | the restart classloader and LiveReload (`flint watch` replaces them) |
| `jvm-language` | the Kotlin and Groovy DSLs, Kotlin coroutines bridges |
| `deferred` | XML bean definitions and anything planned but not yet scheduled; must name the phase |

**Marker interfaces out of scope.** A type that implements (or an interface that extends) `java.io.Serializable` or `java.lang.Cloneable` leaves it out of its D base list and keeps its own classification, as the hand ports already do (`Date`, `ArrayDeque`, `BitSet`). Java serialization is `jvm-platform`. `Cloneable` declares nothing: each class that supports `clone()` declares it, with its Java signature (R23's `Any` for `Object`) and Java's semantics, including `CloneNotSupportedException` where Java throws it. The porter applies this (`markerInterfaces`, `tools/porter/internal/porter/skeleton.go`). Coordinator workstream P2, 2026-12-03.

## API-layer internals allowed to reflect

These may use `__traits`, mixins and generated code, in addition to the AGENTS.md list:
- Flint AOT, in `flint`;
- `flint.core.annotation` (merged annotations);
- `flint.beans`;
- `flint.context.annotation`;
- the request-mapping and message-converter internals of `flint.web`;
- `flint.jackson.databind` descriptors;
- `flint.jakarta.validation` metadata;
- the repository generators in the data repositories.

Application code may only apply UDAs and call documented APIs.

## `api/mapping.json` entries

An element key is an element id from the manifest, as `flint api extract` writes it, or a pattern over ids. In a pattern, `*` matches within one name and `**` matches anything, so `"org.springframework.jmx.**"` excludes a whole package. An exact id wins over any pattern, and a more specific pattern wins over a broader one. `upstream` may list several manifests. `docs/flint-cli.md` (API manifests) gives the precise rules.

```json
{ "rulebook": 2,
  "upstream": ["spring-framework@v7.1.0"],
  "elements": {
    "org.springframework.http.ResponseEntity": { "status": "adapted", "rules": ["R12", "R13"], "d": "flint.http.ResponseEntity" },
    "org.springframework.web.client.RestClient.ResponseSpec#body(Class)": { "status": "adapted", "rules": ["R4"], "d": "flint.web.client.RestClient.ResponseSpec.body" },
    "org.springframework.instrument.classloading.LoadTimeWeaver": { "status": "excluded", "category": "jvm-runtime" },
    "org.springframework.jms.**": { "status": "excluded", "category": "deferred", "phase": "2" }
  } }
```

`d` names the D symbol, never a template instance (`body`, not `body!T`). An adapted entry may also carry `substitutes`, a map from each Java type it deliberately replaces to the D type it uses instead (`{"Annotation": "flint.core.annotation.MergedAnnotation"}`). The API gate's dependency check then accepts that type; the deviation or rule the entry cites must explain the swap. An optional free-text `note` (or `reason`) records a behaviour difference the rule ID alone does not show, such as "Java's null-argument exceptions are not reproduced"; the log below renders it. An adapted entry's `rules` cite rules (`R4`) or deviations from the table above (`D-7`, `D-JPA-2`).

**The user-facing log.** [java-differences.md](java-differences.md) lists every adapted and excluded element, and counts the deferred ones, generated from all `api/*/mapping.json` by `python3 tools/api_differences.py --write`. The API gate (`tools/gates.py --gate api`) fails when the page is stale, or when an adapted entry cites a rule or deviation this page does not define. So a slice that adds or changes an adapted or excluded entry regenerates the page in the same commit.
