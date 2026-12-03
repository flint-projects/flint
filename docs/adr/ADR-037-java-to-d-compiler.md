# ADR-037 — A Java-to-D compiler: typed front end, Flint IR, optimizer passes

**Status** Accepted, owner, 2026-12-03.
**Author** coordinator, JDK porter program.
**Builds on** ADR-030 (Flint is a Spring port), ADR-036 (JDK closure byte budgets), and the porter program
(`coordination/notes/jdk-porter-program.md`). **Changes** how the Go porter (`tools/porter`) reads Java, and the
rule for hand edits in generated code.

## Context

The Go porter translates the pinned OpenJDK 21.0.13 and Spring sources into D under a numbered rulebook:
- R1–R28 for declarations, B1–B33 for bodies;
- engine bindings (`api/port-plan/engine-bindings.json`) for JDK internals;
- the Temurin differential oracle, which replays every translated body against the real JVM on DMD and LDC;
- the porter, size and template gates.

After porter round 4 (2026-12-03), a whole-JDK emit gives 382 skeletons, 2,017 rows, 176 translated bodies (186
oracle-verified, counting hand bodies) and no compile errors. The rest is refused:

- **297 types.** 189 of them are mapping coverage (base, member type, source root or DUB dependency not yet mapped).
- **About 1,200 single bodies** (first refusal per body). About 750 (63 %) fail only for lack of type information:

| Count | First refusal |
|---:|---|
| 251 | generic type |
| 202 | unresolved type |
| 158 | instance call on a reference |
| 37 | call on super |
| 36 | `synchronized` |
| 36 | unresolved call |
| 31 | reference cast |

The porter reads Java through tree-sitter, which gives syntax only. Each type question is answered by a local
heuristic: which overload Java picks, inherited fields, inferred generics, lambda targets, nested and inner types.
Each heuristic refuses when it can't decide. About 4,700 method bodies would otherwise be written by Codex lanes
into `port:body` regions. That is hand code a future regeneration can't reproduce.

At the same time, the D rules that decide Flint's numbers against Go have been learned case by case, in reviews and
in memory, and are applied by hand:
- unused virtual methods stay linked, so classes are final by default;
- each template instance costs size, so engines are erased under typed facades;
- a package's first-sorted object shifts module records;
- request paths allocate nothing;
- control-flow exceptions skip backtraces.

## Decision

The porter becomes a **compiler**, mechanical end to end, with these stages.

1. **Front end: the pinned Temurin `javac`.** A javac plugin (`tools/porter/javac-plugin/`, Java, built and run with
   the pinned Temurin 21.0.13) runs after attribution. It emits a fully typed tree per compilation unit, schema
   `flint.jtree/1`, which records:
   - every symbol resolved;
   - every call's chosen method (owner, name, erased descriptor, static, virtual, super or interface dispatch);
   - implicit conversions (boxing, unboxing, widening, string conversion);
   - inferred type arguments;
   - each lambda's and method reference's target functional interface and method;
   - captured variables;
   - constant values;
   - each expression's type.

   Writing a Java type checker is out of the question; javac is exact and already pinned for the oracle. The plugin
   is the only Java code in the toolchain. Like the Conan recipes in Python, Java is required by the tool it
   extends. It uses only the public `com.sun.source` / `jdk.compiler` API; running javac as a tool, and a plugin on
   its public API, are covered by the Classpath exception and add no licence obligation to Flint.
2. **Middle: the Flint IR, in Go.** A typed, structured IR between `jtree` and D. The rulebook becomes named
   **lowering passes**: each R/B rule is one pass or one table, with its tests. Rule tables (type mappings, plan
   options, engine bindings, `NO_EFFECT` annotations) are data files, not Go code.
3. **Optimizer passes,** each tied to a Flint metric. A pass lands only with a measured gain on the existing gates,
   and only if the oracle and the size gates stay green:

| Pass | Flint metric |
|---|---|
| Whole-corpus class hierarchy analysis: final classes and methods, devirtualized calls, cold members out of the vtable | binary size, template instances |
| Records and identity-free value classes become structs | allocations, RSS |
| Escape analysis: short-lived objects become `scope` or stack values | RSS, p99 |
| Generic types become an erased engine under a thin template facade | compile time, size |
| Control-flow exceptions become results or skip backtraces | p99 on error paths |
| String concatenation and boxing lowered | allocations, CPU per request |
| `nothrow`, `@nogc`, `pure` inferred | AGENTS.md hot-path rules |
| Engine bindings as intrinsic substitution | the hand engines |

4. **Back end:** the existing D emitter: dfmt-clean, one leaf module per type, licence headers, closure probes and
   leaf budgets (ADR-036).
5. **Correctness:**
   - the Temurin differential oracle;
   - ported jtreg and Spring tests;
   - the porter, size and template gates;
   - **translation validation**: optimized and unoptimized output give the same oracle results.

**Generated code is never edited by hand.** Hand-written D lives only in:
- engines;
- `// port:hand` overlay blocks (porter round 4), which the compiler merges and keeps through every re-emit;
- plan options.

`// port:body` regions are retired as the compiler covers their bodies. A body the compiler can't translate is an
overlay with a recorded reason, or a compiler gap.

**Go now, Flint later.**
- The compiler stays in Go while its design changes (Phases A–B).
- It is ported to Flint, as a `flint port` subcommand on Flint's own serde, cli and conc packages, once its pass
  set has been stable for a set period (about Phase C).
- To keep that port mechanical, `jtree`, the IR and the rule tables are documented schemas, and the tests are
  language-neutral data: golden corpus outputs and expected IR per pass.
- The D port is accepted when it reproduces the Go compiler's whole-corpus output byte for byte.

**Scope.** First target: the pinned JDK and Spring portfolio sources. Compiling users' own `.java` applications with
`flint build` is a separate product decision, taken once the corpus compiles mechanically.

## Phases and acceptance

- **Phase A — typed front end.**
  - The javac plugin and `flint.jtree/1`; the Go porter reads `jtree` instead of tree-sitter.
  - **Acceptance:** the whole-corpus output is byte-identical to the tree-sitter porter's (no regression), then the
    refusal counts are re-measured. Tree-sitter is retired when the outputs match.
- **Phase B — IR and rules as passes.**
  - Bodies translate at scale, with the oracle verifying them.
  - **Acceptance:** most of the ~4,700 remaining bodies translate mechanically and verify; every rule is a pass or
    a table.
- **Phase C — optimizer passes**, one at a time. Acceptance per pass: a measured gain on its metric, translation
  validation green, the gates green.
- **Phase D (later, owner's call):** users' Java through `flint build`.

## Consequences

- **Codex lanes stay paused** until Phase A is measured. After Phase B they write only what the compiler can't
  (overlays, engine gaps), never `port:body` text that a regeneration would discard.
- **Hand engines remain.** The designs that beat Go (erased cores, `nothrow @nogc` engines, arena request paths)
  are designed, not derived. The compiler makes everything around them consistent and efficient.
- **The rulebook docs (`jdk-port.md`) describe passes.** A rule change is a pass change with its tests, and it
  regenerates every affected region.
- **Following releases:** a JDK or Spring release becomes `flint api diff` plus a corpus recompile.
- **Risks:**
  - Java semantics the plugin must carry faithfully (class initialization order, inner-class captures, the memory
    model's `volatile` and `final` fields, string identity);
  - schedule estimates (Phase A in days, Phase B in weeks) that may move.
