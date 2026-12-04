# ADR-038 — The compiler is the source of truth for all library code

**Status** Accepted, owner, 2026-12-04.
**Author** coordinator.
**Extends** ADR-037 (the Java-to-D compiler). **Supersedes** the parts of ADR-030, ADR-036 and the porter program
that treat hand-written library code as the product.

## Context

Flint's libraries were written by hand, with the porter filling skeletons and some bodies: flint:java and the other
JDK packages, the Spring framework and Boot ports under `framework/` and `boot/`, and the third-party APIs (Jackson,
Jakarta, Micrometer, ...). ADR-037 made the porter a compiler, with a javac front end, a Flint IR, optimizer passes
and the Temurin oracle.

On 2026-12-03 the compiler reached the point where its main obstacle was the hand-written world itself:
- **Fact refusals.** About 940 of the candidate bodies stop on "declaration facts". Most are gaps between what
  Java code calls and what the hand-written D types declare: missing members, different names and signatures.
- **Reconciliation.** Much of the day's friction came from fitting compiler output into hand ports: `port:hand`
  blocks, adopted types, porter-baseline divergence counts, the `Any` override mismatch, lazy-template hand members.

The owner (2026-12-04): "our goal is to properly compile the jdk library to flint d that plus our custom engine
should be the focus; the existing flint libraries were research", and "the intention is to fully replace any hand
generated code with our optimized compiler code."

## Decision

1. **Library code is compiled, never hand-written.** Every library Flint ships comes out of the compiler, from its
   pinned upstream Java source:
   - the JDK (OpenJDK 21.0.13);
   - Spring (Framework, Boot and the portfolio, at their pinned tags);
   - the third-party Java APIs Flint ports.

   The compiler regenerates them on every change.
2. **Hand-written D exists in only three places:**
   - **Engines.** The JDK internals and native boundaries (OS, OpenSSL, threads, monitors, atomics, locale data,
     reactor), reached only through `api/port-plan/engine-bindings.json`. They are designed for Flint's performance
     goals.
   - **The compiler and tools.**
   - **Explicit, reasoned overlays**, where the compiler genuinely can't express a Java construct. Each overlay
     carries its reason and shrinks as the compiler grows.
3. **The existing hand-written libraries are research.** They stay in the tree, and keep the apps working, until
   the compiled module that replaces them passes the gates. Then they are deleted. Nobody extends them except to
   keep the apps building meanwhile.
4. **The compiler declares the API itself, from Java's.** Names, signatures and types come from javac's resolution
   under the rulebook (R1–R28 and the B rules). Callee facts come from the compiler's own declarations of the whole
   library, not from hand-written types. Transitive emission becomes "emit the whole library".
5. **The gates measure compiler output:**
   - the whole compiled library builds on DMD and LDC;
   - every method body either passes the Temurin oracle (JVM differential replay) on both compilers or carries a
     listed reason;
   - Spring's ported upstream tests pass;
   - per-module size and template budgets are re-baselined on compiler output, and only shrink from then on;
   - the apps beat Go on the numbers ADR-030 lists (build time, size, throughput, p99, RSS, CPU per request).

   Gates that compare compiler output with hand ports retire with the hand ports: the porter gate's
   hand-reproduction shapes, `api/porter-baseline.json`, and hand-region byte identity.
6. **Layout and cutover.** Compiled output goes to a parallel tree, so main stays green while modules mature. A
   module cuts over when it passes the gates. Its users (other compiled modules, the apps) switch to it, and the
   hand module is deleted in the same landing. The JDK comes first, then Spring, then the rest.
7. **Optimizers are part of correctness for Flint.** A compiled module that's too large or too slow fails Flint's
   mission. The erased-engine pass (O4), finalization and devirtualization within O1's library rule, escape analysis
   (O3), exception lowering (O5) and string and boxing lowering (O6) are on the critical path, not later polish.
8. **Codex lanes stay retired for library code.** There is no hand-written library code left for them to write.

## Consequences

- **The remaining work is compiler work, engine work and migration.** The census that matters is the whole-library
  compile: types emitted, bodies compiled, oracle pass rate, sizes against budgets.
- **Apps and Spring move onto compiled modules as each one cuts over,** module by module. Each cutover verifies that
  the apps' behaviour (golden suites, allocation gates) and their numbers against Go hold or improve.
- **Mapping work changes meaning.** `api/*/mapping.json` records how each upstream element is compiled (rules,
  engine bindings, exclusions with reasons), never which hand-written symbol it points at.
- **Until a module cuts over, its hand-written code is frozen**, apart from fixes the apps need.
- **How a module cuts over** (where its compiled sources live, how they are declared and regenerated, when a package
  is ready): [compiler-ir.md 1.22](../spring/phase2/compiler-ir.md). Compiled modules take the hand modules'
  names, so users change no imports.
- **Risk:** the compiled API differs from today's hand-written API wherever the hand ports deviated. The cutover
  makes those differences visible and forces a decision for each: follow Java (the default), or keep a deviation
  with a reason in `java-differences`.
