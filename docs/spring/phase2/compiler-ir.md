# The Flint IR, its passes, and the port to Flint (ADR-037, Phases B and C)

**Status:** design. Coordinator workstream `coordinator/compiler-ir-design`, 2026-12-03.
**Decides nothing on its own.** It fills in [ADR-037](../../adr/ADR-037-java-to-d-compiler.md). Any change it implies
to a rule, a gate or a budget goes through its own decision.

**Inputs read:**
- ADR-037 (fp/main `11f5d1c9d7`) and ADR-036;
- the Go porter at that commit, plus porter round 4 on `fp/coordinator/porter-fixes-4-train` (tip `f953725d28`,
  not on main yet). Round 4 adds R13 nested types (`nested.go`), `port:hand` blocks (`hand.go`), overload aliases
  (`overloads.go`) and four plan options;
- the rulebook ([api-mapping.md](../api-mapping.md), R1–R28 and B1–B33), [jdk-port.md](jdk-port.md),
  [porter-plan.md](porter-plan.md), [jdk-engines.md](jdk-engines.md) and `api/port-plan/engine-bindings.json`;
- the round 4 refusal tables (coordination `notes/engine-reports/porter-p4.md`);
- the performance playbook and the size and allocation lessons recorded in memory.

Phase A, the javac plugin that emits `flint.jtree/1`, is being built in parallel on `coordinator/compiler-phase-a`.
This document assumes jtree carries what ADR-037 lists. Section 1.3 lists what else the IR needs from it.

**Contents**
1. [The Flint IR](#1-the-flint-ir)
2. [Rule inventory](#2-rule-inventory)
3. [Data, not code](#3-data-not-code)
4. [Optimizer passes](#4-optimizer-passes)
5. [Translation validation and golden data](#5-translation-validation-and-golden-data)
6. [The Go→Flint port](#6-the-goflint-port)
7. [Phase B work breakdown](#7-phase-b-work-breakdown)
8. [Findings in today's porter](#8-findings-in-todays-porter)

## 0. Overview

```
 .java ──javac + plugin──▶ flint.jtree/1 ──load──▶ FIR stage J ──lowering passes──▶ FIR stage L
                                                    (Java-typed)   R/B rules, tables     (D-shaped)
                                                                                            │
     D modules, rows, probes, budgets ◀──emit (existing back end)── FIR stage O ◀──optimizer passes
```

The compiler has one IR, the **Flint IR (FIR)**, in three stages that share one node set:
- **Stage J** is what the loader builds from jtree. It holds Java declarations, statements and expressions, every
  one typed and resolved, with javac's implicit conversions written out as nodes.
- **Stage L** is what the lowering passes leave. It holds D-shaped declarations, statements and calls. Every node
  records the R or B rules that made it.
- **Stage O** is stage L after the optimizer passes. Each optimizer fact a pass relied on is recorded with it.

The design follows six principles. Each one answers a failure in today's porter.

1. **Facts, not guesses.** Every Java type question is answered by javac, through jtree. Every D question is
   answered by the world (mapping rows, plans, D facts of hand-written code). No pass parses Java or D source
   text. Today, overload choice, inheritance, generics, nested-type lookup, constant folding and the
   accessor and constructor shapes are all heuristics over tree-sitter text and regular expressions. Section 2
   marks each one the front end retires.
2. **Every rule is a pass or a table.** A pass declares the node kinds it consumes and produces, the rule IDs it
   applies, and the tables it reads.
3. **Refusal is data.** A form without a rule becomes a `Refused` node, which the policy turns into a pending
   member or a refused type. Today a Go `panic` is recovered (`body.Translate`).
4. **Deterministic and language-neutral.** The serialized IR is canonical JSON with no floats, no
   map-iteration order and no host-language text semantics. It is designed so a Flint implementation reproduces it
   byte for byte. Section 1.5 gives the rules.
5. **The IR is the D symbol table for generated code.** Today `Porter.Emit` re-derives the whole batch in passes,
   and each pass compiles a D overlay to describe the bases it just generated (`Porter.baseFacts`). FIR stage L
   already knows every declaration it will emit. Only hand-written D is described.
6. **Optimizer facts are assumptions with a digest.** A whole-corpus fact (no subclass, no escape, no identity
   use) is recorded with the corpus digest it was computed under. Emission rechecks it (section 5.3).

## 1. The Flint IR

### 1.1 Corpus, units, world and symbols

A **corpus** is what one compiler run sees:
- **Units:** one per top-level Java type in the batch. Nested, inner, local and anonymous classes live inside
  their top-level unit, as in javac's compilation unit.
- **The world:** everything the batch refers to but doesn't compile.
  - external symbols, as jtree records them: owner, name, erased descriptor, flags and kind;
  - their mapping rows (`api/*/mapping.json` through the `Classifier`, today `universe.go`);
  - the port plans and the manifests, which give element IDs;
  - the **D facts** of hand-written D: a base's constructor overloads, members, mixin defaults and value kind. Today
    `Porter.baseFacts`, `basesig.go`'s `describedSignatures` and `BodyTranslator.valueKind` produce these;
  - the engine bindings and the rule tables (section 3).

  It is serialized once per run with a digest of every input file.

**Symbols** are strings derived from the JVM, so they are stable across javac, Go and Flint:

| Symbol | Form | Example |
|---|---|---|
| type | `T:` + binary name | `T:java.util.HashMap$Node` |
| field | `F:` + binary owner `.` name `:` descriptor | `F:java.util.HashMap.table:[Ljava/util/HashMap$Node;` |
| method | `M:` + binary owner `.` name + erased descriptor | `M:java.util.HashMap.put(Ljava/lang/Object;Ljava/lang/Object;)Ljava/lang/Object;` |
| type variable | `V:` + owner symbol `/` index | `V:T:java.util.HashMap/0` |
| local | `L` + index in the method, `L0` = `this` for an instance member, then parameters, then locals in declaration order | `L3` |

Every declaration symbol also carries its **element ID**, the key of `mapping.json` and the manifests
(`java.util.HashMap#put(K,V)`). The loader takes it from the manifest member with the same owner, name and erased
descriptor. It never re-spells it. The spelling rule is today's `accessors.go` `Signature`/`SignatureType`: erased
source names, with `[]` and `...` kept. That rule is used only for members the manifest doesn't list (private and
synthetic ones), and a mismatch is a load error.

### 1.2 Node set

Every node is a JSON object with a kind `k`. These fields are common to all nodes and optional:
- `line`, the source line;
- `r`, the rule IDs that produced the node (stage L);
- `x`, pass facts, keyed by pass name.

Expressions also carry `t`, their Java type, and `c`, their constant value when javac folded one.

**Declarations**

| Kind | Fields (stage J) | Added by lowering (stage L) |
|---|---|---|
| `Type` | `sym`, `element`, `javaKind` (class, interface, enum, record, annotation), `nesting` (top, static, inner, local, anonymous), `modifiers`, `typeParams[]`, `superclass`, `interfaces[]`, `permits[]`, `components[]` (record), `constants[]` (enum), `members[]`, `inits[]` (static and instance, in textual order), `annotations[]`, `javadoc`, `span` | `dKind` (class, final class, abstract class, interface, struct, enum, uda, static struct, module functions), `dModule`, `dName`, `bases[]` (marker interfaces dropped), `mixins[]`, `plan`, `rules[]`, `refused` |
| `Field` | `sym`, `element`, `type`, `modifiers` (static, final, volatile, transient, visibility), `constant` (javac's ConstantValue), `init`, `annotations[]`, `javadoc` | `dName`, `storage` (plain, R24 accessor, enum constant, static immutable, atomic word), `default` |
| `Method` | `sym`, `element`, `role` (method, ctor), `typeParams[]`, `params[]`, `returns`, `throws[]`, `modifiers` (incl. synchronized, native, default, abstract), `overrides[]` (javac's overridden methods), `body`, `bodyDigest`, `annotations[]`, `javadoc` | `dName`, `dHead`, `dispatch` (virtual, final, static, member template), `attrs` (pure, nothrow, nogc), `origin` (java, or synthetic: R7 façade, R8 null-cause, R28 forwarder, overload alias), `rules[]` |
| `Param` | `local`, `name`, `type`, `final`, `varargs`, `annotations[]` | `dName` (R19), `dType` |
| `EnumConstant` | `name`, `ordinal`, `args[]`, `body` (an anonymous `Type`) | — |
| `TypeParam` | `sym`, `name`, `bounds[]` | `dName` |
| `Annotation` | `type`, `values` (element values as constants, from javac) | `effect` (from the annotation table) |
| `HandBlock` | `type`, `names[]` (members it declares), `text`, `digest` | unchanged: opaque (`port:hand`) |
| `Alias` | — | `name`, `target` (R13 hoisting, overload aliases) |
| `Refused` | `form`, `detail`, `rule` | — |

**Statements**

| Stage | Kinds |
|---|---|
| J | `Block`, `Local` (`local`, `type`, `init`), `ExprStmt`, `If`, `While`, `DoWhile`, `For`, `ForEach` (with javac's `iterator()`/`hasNext()`/`next()` symbols, or the array), `Labeled`, `Break` (label), `Continue` (label), `Return`, `Throw`, `Try` (`resources[]`, `body`, `catches[]` of `{local, types[], body}`, `finally`), `Switch` (`selector`, `kind`: int, char, string, enum, pattern; `cases[]` of `{labels[], guard, body, arrow}`; `isExpr`), `Yield`, `Synchronized`, `Assert`, `LocalClass`, `CtorCall` (this or super, `ctor`, `args`, `outer`), `Empty` |
| L adds | `NullCheck` (B22, R8: `expr`, `helper`), `Hoist` (an evaluation-order temporary: `local`, `init`), `ScopeExit`, `GotoCase`, `GotoDefault` (B15), `DSynchronized` (the B27 fallback), `DForeach` (B37: `var`, `x`, `body`; B6) |
| J only | `ForEach`, `Labeled` with a jump, string and enum `Switch`, `Try` with resources, `Synchronized`, `Assert` |

**Expressions**

| Stage | Kinds |
|---|---|
| J | `Lit`, `Local`, `This` (`outer` depth), `Field` (`recv`, `sym`), `Static` (`sym`), `ArrayGet`, `ArrayLen`, `Call` (`recv`, `sym`, `dispatch`: static, virtual, interface, special, super; `args[]`, `typeArgs[]`, `varargs`), `New` (`ctor`, `args`, `outer`, `body`), `NewArray` (`elem`, `dims[]`, `init`), `ArrayLit`, `Unary`, `Binary` (`op`, `opType`, the promoted type), `Assign`, `CompoundAssign` (`op`, `opType`, `narrow`), `IncDec`, `Cond`, `InstanceOf` (`type`, `binding`), `Cast` (checked or primitive), `Conv` (`kind`: box, unbox, widen, narrow, string, unchecked; `from`, `to`), `Concat` (an n-ary string `+`), `Lambda` (`iface`, `method`, `params`, `body`, `captures[]`), `MethodRef` (`iface`, `method`, `impl`, `kind`, `recv`), `ClassLit`, `SwitchExpr` |
| L adds | `DCall` (`callee`: a D symbol, a `helper` ID from `helpers.json`, or a `binding` key; `args`), `DNew`, `Is` (identity, `neg`), `SliceIsNull` (B32), `AnyOf`, `AnyIsNull` (R23), `DynCast` (B25), `Cat` (`~`), `CheckedIndex` (B31), `Dup`, `Delegate` (R9), `Access` (R28 forwarder call) |
| J only | `Concat`, `Conv` of kind box, unbox or string, `Lambda`, `MethodRef`, `CompoundAssign` with `narrow` |

**Types.** A Java type is its JVM generic signature string (JVMS 4.7.9.1). Examples: `I`, `J`, `Z`, `C`,
`Ljava/lang/String;`, `Ljava/util/List<Ljava/lang/String;>;`, `TK;` (a type variable), `[I`, and wildcards `*`,
`+Ljava/lang/Number;`, `-TT;`. Two more forms are added: `N` for the null type, and `&A&B` for an intersection. The
syntax is an existing, language-neutral specification, so neither the Go nor the Flint implementation invents
one.

The `types` pass gives every type node a **D type** `d`. It holds:
- `spell`, the canonical D spelling the emitter writes: `string`, `Nullable!long`, `List!(Map!(K, V))`, `wchar`,
  `Any`;
- `kind`: prim, slice, string, class, interface, struct, enum, nullable, any, tparam;
- `imports[]`;
- `rules[]` (R5, R10, R14, R23, R26, R27).

### 1.3 Building FIR from `flint.jtree/1` (pass `load`)

**What the loader does with each item jtree carries:**
1. **Each jtree compilation unit** becomes one FIR unit, and resolved symbols become symbol references. The loader
   keeps no jtree node IDs.
2. **javac's chosen method** goes on `Call.sym` and `Call.dispatch` unchanged: owner, name, erased descriptor, and
   static, virtual, super or interface dispatch. No pass resolves an overload again.
3. **Implicit conversions** become `Conv` nodes around the operand, in javac's order (unboxing, then widening).
   Compound assignment's implicit narrowing (JLS 15.26.2) is `CompoundAssign.narrow`.
4. **Inferred type arguments** go on `Call.typeArgs` and `New.typeArgs`.
5. **Lambdas and method references** get their target functional interface and method in `iface` and `method`.
   Their captured variables go in `captures`.
6. **Constant values** become `c` on the expression, and the ConstantValue of a `static final` field becomes
   `Field.constant`. B33 then reads javac's verdict on JLS 15.29 and no longer computes it.
7. **Each expression's type** becomes `t`.
8. **String `+` chains** that javac types `String` become one n-ary `Concat`, with a `Conv` of kind string on each
   non-String operand (JLS 15.18.1). A chain javac folded to a constant stays a `Lit`.
9. **Lines** stay on each node, so refusals and region keys keep today's `(line, name)` key
   (`body.File.Find`).
10. **`bodyDigest`** is sha256 of the Java body's source text, exactly as `body.SourceDigest` computes it today.
    The existing goldens in `api/port-oracle/` therefore keep their keys and are not recorded again.

**What else the loader needs from jtree.** ADR-037 doesn't list these. Phase A should confirm them or add them:
- **Each method's overridden methods** (javac's `Elements.overrides`). They replace `accessors.go` `Overrides`
  and `ThrowableChainDeclares`.
- **Binary names** for nested, local and anonymous classes, and their enclosing-instance captures (R13).
- **Annotations with their element values,** for R2, R5's `@Nullable`, the `NO_EFFECT` table and `@ValueBased`
  (O2).
- **Source spans (offsets) of each declaration and body,** for digests, Javadoc and line keys.
- **Record components, enum constants with their arguments and bodies, the kind of each switch, and
  try-with-resources resources.**
- **The scope of each pattern binding** (flow scoping, JLS 6.3.1). It replaces `translator.bindingGuard`'s
  reasoning about `if (!(x instanceof T t)) return`.
- **Each method's declared and inferred thrown types.** O5 needs them.
- **`synthetic` and `mandated` flags:** the implicit constructor, enum `values`/`valueOf`, and record accessors, so
  the IR never emits a javac-synthesized member as a Java one.
- **The textual order of static field initializers and static blocks** (`<clinit>` order, JLS 12.4.2).

### 1.4 Invariants

`flint-porter --verify-ir` checks these after every pass. A pass that breaks one fails the run and is never
emitted.

1. **I1, typed.** Every expression has `t`, and every reference has a resolved symbol. No name-only node exists at
   any stage.
2. **I2, explicit conversions.** In an assignment, invocation, return, numeric or string context, an
   expression's `t` equals the context type, or a `Conv` is present. The verifier compares types; it never infers
   them.
3. **I3, closed symbols.** Every symbol is declared in the corpus or in the world. After `world`, every external
   symbol has a status: mapped, predicted (R1), unmapped or excluded.
4. **I4, stage purity.** Each stage admits a fixed set of node kinds (section 1.2). No J-only kind survives
   lowering, and no L kind appears before it.
5. **I5, evaluation order.** After `order`, every statement's effects appear in Java's evaluation order
   (JLS 15.7): receiver, then arguments left to right, then the call. No `Hoist` moves one effect across another.
   The verifier checks this through the effect summaries (section 4.1, A3).
6. **I6, provenance.** Every node a rule creates carries its rule ID. A body's rule list is the union of its
   nodes' rules (today's `// port:translated` line). A row's rules are the union of the R rules on its
   declaration.
7. **I7, refusals.** A `Refused` node appears only where policy allows one:
   - in a body, it makes the member pending;
   - in a signature, it makes the member pending;
   - in a type header, it refuses the type.

   The "first refusal" is the first `Refused` in pre-order source traversal, so refusal tables stay comparable with
   today's.
8. **I8, opaque overlays.** A `HandBlock` is byte-identical on the way in and out of every pass. Passes read only
   its `names` list, which the loader takes from `hand.go`'s `HandBlocks`/`memberNamesOf`.
9. **I9, determinism.** Lists are in source order or sorted by symbol. No value depends on map iteration, locale,
   time zone, clock or worker schedule. Floats are carried as bit patterns.
10. **I10, assumptions.** An optimizer fact that depends on the whole corpus carries the corpus digest it was
    computed under (`assume[]` per unit). Emission refuses a fact whose digest isn't the run's.
11. **I11, no silent Java difference.** A lowering whose observable behaviour differs from Java's records its R
    rule on the member's row, as `body.Result.Adapted` does today for R26.
12. **I12, analysis facts.** A fact an analysis pass wrote on a stage-J node (keys `hierarchy`, `pta`) is equal on
    every node built from that node, at every later stage (section 1.15).

### 1.5 Serialized form, `flint.fir/1`

**Files.** `--dump-ir <pass>|all` writes `<out>/fir/<NN>-<pass>/`, holding:
- `corpus.json`, the header: schema, compiler version, the pass list with versions, the digest of every input, and
  the unit list;
- `world.json`;
- one `<binary name of the top-level type>.json` per unit.

**Canonical JSON.** Both implementations must write exactly these bytes.
- UTF-8, and object keys sorted by code point.
- A field equal to its default (`false`, `0`, `""`, `[]`, absent) is omitted. The schema names each node kind's
  defaults.
- No insignificant whitespace, except one `\n` after each element of a unit's `decls` array and of `members`, so
  diffs show one declaration per line.
- Escaping: only `"`, `\` and control characters (as `\u00xx`, lower case). No HTML escaping (Go's
  `SetEscapeHTML(false)`, as `body.GoldenFile.Marshal` already uses). Non-ASCII is written as literal UTF-8.
- Integers are decimal int64. **No JSON numbers with a fraction or exponent.** A Java `float` or `double` is a
  string, `f:<int bits>` or `d:<long bits>`. A Java string (stage J) is `s:` followed by its UTF-16 units in
  lower-case hex. Both are the oracle's `body.Value` convention, so lone surrogates survive. A D string (stage L)
  is a JSON string of valid UTF-8, with R14's U+FFFD already applied.
- Symbols, types and element IDs are plain strings (sections 1.1 and 1.2).

**Schema and versions.** `api/compiler/schema/fir-1.json` is the JSON Schema. Adding an optional field raises
`"minor"` in the header. Removing or renaming a field, or changing a default, is `flint.fir/2`.

**For people.** `--dump-ir … --format text` prints an S-expression view for review. It is derived, not normative,
and not golden-tested.

### 1.6 As built in B0 (`tools/porter/internal/ir`)

B0 fixed the node set and the serialized form. Where it differs from 1.2 and 1.5, this section is normative.

**Package and command.**
- The package is `tools/porter/internal/ir`, not `internal/fir`.
- It runs beside the existing pipeline. Nothing in `internal/porter` reads it, and the porter's output is unchanged.
- The command is `flint-porter ir --jtree DIR [--passes P,...] [--stop-after P] [--disable-pass P]... [--verify-ir]
  [--dump-ir P|all]... [--output DIR]`, plus `flint-porter ir --golden [DIR] [--update]`.

**Node set.** The kinds, their stages and their required and optional fields are the table in `kinds.go`. Its
language-neutral copy is `tools/porter/testdata/ir/schema/kinds.json`, and the golden runner keeps the two equal.
It changes 1.2 in these ways:
- **Names in one namespace.** Every kind has one name, and every field has one meaning across kinds:
  - the local-declaration statement is `Var`; `Local` is only the expression;
  - field reads are `GetField` and `GetStatic`, because `Field` is the declaration;
  - the common fields are `k`, `by`, `rules`, `line`, `p`, `implicit` and `facts`. `r` and `x` (1.2's rule IDs and
    pass facts) are free for operands;
  - `If`, `While`, `DoWhile`, `For` and `Cond` use `cond`, `then` and `else`, because `c` is an expression's
    constant;
  - operands are `x`, `i`, `l`, `r`, `lhs`, `rhs`, `recv` and `outer`.
- **Provenance.** `by` names the pass that produced a node. When it is absent, the node takes its parent's value. A
  unit's declaration always has one, and the checker requires every `by` to name a pass that ran. Rule IDs go in
  `rules`.
- **Positions.** `p` is `[start, end]` in UTF-16 offsets, as jtree gives them, with -1 for an unknown end. Every
  node has `p` unless it, or an ancestor, is `implicit`. Declarations also have `line`.
- **Members.** A `Type`'s `members` hold every member in source order: types, fields, enum constants (`EnumConstant`),
  methods, and static and instance initializers (`Init`). Class-initialization order is therefore kept (1.3). 1.2's
  separate `constants[]` and `inits[]` lists are not used.
- **Variables.** `ForEach`, `Catch` and a pattern `InstanceOf` declare their variable as a `var` field, a `Var`
  without `init`. `Catch` also lists its `types`. A multi-catch variable's type is a union, `|A|B`.
- **Captures.** A lambda shares its method's locals, so its `captures` are `L<n>`. A local or anonymous class lists
  the enclosing locals it captures in `captures`, and its bodies refer to the n-th one as `K<n>`.
- **Constructor calls.** `this(...)` and `super(...)` are `CtorCall` statements: `kind` is this or super, and
  `outer` is set for `outer.super(...)`.
- **Inferred type arguments.** `inferred` holds `NAME=signature` entries, sorted by name. Explicit ones go in
  `typeArgs`, in order.
- **Compound assignment.** `CompoundAssign.conv` lists javac's conversions as `kind:signature`, for example
  `widen:I narrow:C`. That replaces 1.2's `narrow` flag.
- **Types.** JVM signatures, plus `N` (null), `&A&B`, `|A|B`, and `!*`, `!+X`, `!-X` for javac's captured
  wildcards.
- **Constants.** `c` is a string in the oracle's `body.Value` text:
  - integral and `char` values in decimal;
  - `true` or `false`;
  - `f:`/`d:` with the decimal `floatToIntBits`/`doubleToLongBits`;
  - `s:` with UTF-16 units in hex.

**Files.** A dump is `NN-<pass>/` holding:
- `corpus.json`: `schema`, `minor`, `stage`, `passes` (name and version), `inputs` (path and sha256 of each jtree
  file) and `units`;
- `world.json`: the external symbols with `kind` (type, field, method) and sorted `mods`;
- one `<binary name>.json` per top-level type: `schema`, `unit`, `source`, `package`, `module` and `decls`.

**Canonical bytes.**
- Keys are sorted by code point. A field equal to its default is omitted.
- An array named `decls`, `members`, `symbols` or `kinds` is written as `[` + `\n` + elements joined by `,\n` + `\n` +
  `]`. Nothing else has whitespace.
- Strings escape `"`, `\` and U+0000–U+001F (as `\u00xx`, lower-case hex), and nothing else.
- Numbers are decimal integers.
- Each file ends with `\n`.
- The reader rejects any file whose bytes differ from what the writer writes for the same content.

**Invariants checked** (`--verify-ir`, `ir.Verify`):
- **schema:** known kinds, allowed fields, required fields, and one `Type` per unit;
- **pos:** positions, as above;
- **I1:** expressions typed; calls, field accesses and method references resolved to M:/F: symbols;
- **I3:** no dangling symbol:
  - every T:/F:/M: symbol, and every class a signature names, is declared in the corpus or the world;
  - every local is declared in its method, and every `K<n>` is a capture of its class;
- **I4:** stage purity, including 1.2's conditional J-only forms (box, unbox and string `Conv`; resource `Try`;
  string, enum and pattern switches; narrowing `CompoundAssign`);
- **I6:** provenance;
- **I9:** sorted, unique units and world symbols, and no symbol declared twice.

The checks still missing:
- I2 needs the context types (B4);
- I5 needs effect summaries (B5);
- I7's policy comes with B8;
- I8 with B3's hand blocks;
- I10 in Phase C;
- I11 with B3.

**Passes.**
- A `Pass` declares its `Needs` and `Gives` artifacts (`jtree`, `fir`, and later facts such as `world`), the
  passes it must run `After`, its `Stage`, and a version stamped into `corpus.json`.
- The manager checks the pipeline before running anything:
  - every pass is known and listed once;
  - `After` constraints hold;
  - every need is given by an earlier enabled pass.
- It stops after `--stop-after`, skips `--disable-pass` passes, runs the checker after each pass with
  `--verify-ir`, and dumps after the passes named by `--dump-ir`.

**Load (L0) as built.** The pass is called `load`. It loads only units that javac attributed cleanly.
- A form it has no node for becomes `Refused`: record patterns, a static member read through an expression, and
  unknown jtree kinds.
- It drops `parens`. It writes javac's `conv` as `Conv` nodes, which are `implicit`.
- It flattens a left-nested string `+` into one `Concat`. A folded chain stays a `Lit`.
- It records every external symbol in the world.

It needs these from jtree, for B1:
- **binary names** of external owners and types. A nested type outside the corpus is spelled as if it were top-level
  until then;
- **external fields' descriptors.** A field typed by a bounded type variable erases to Object;
- **javac-synthesized members:** enum `values`/`valueOf`, and record accessors, `equals`, `hashCode` and `toString`.
  A call to one is reported as dangling (I3);
- **lone surrogates:** Go's JSON decoding of jtree strings loses them;
- element IDs, `overrides`, annotations, Javadoc and `bodyDigest` (1.3).

**Golden data.** It lives in `tools/porter/testdata/ir/`, not `api/compiler/golden/`:
- `schema/kinds.json`;
- `cases/<case>/case.json`, schema `flint.fir-case/1`, which lists the passes;
- `cases/<case>/java/` and `cases/<case>/jtree/`;
- `cases/<case>/ir/NN-<pass>/`.

There are two seed cases:
- `sample` is Phase A's golden `Sample.java`;
- `forms` adds enums, records, an interface default method, try/multi-catch/finally, labelled loops, string and
  enum switches, and float, double, char and non-ASCII constants. Its jtree was recorded with the Phase A plugin on
  Temurin 21.0.13.

### 1.7 Stage L as printed, as built in B8 (`tools/porter/internal/porter/ir*.go`)

B8 adds the printer, `Derived` and D facts read from stage L, and `settle`. Where it differs from 1.2, 2.1 and 7,
this section is normative. Nothing in the existing pipeline calls it: `Porter.Emit` stays the only path, and no
generated file changes.

**Fields (`flint.fir/1` minor 1).** Stage L gives the printer every D word; the printer decides nothing.
- **Declarations:** `element` (the row, region and pending key), `dName`, `dType`, `dKind` (a Type's class,
  interface, struct, union or enum), `dMods` (the D words before a declaration, in order: `deprecated(...)`,
  visibility, `static`, `override`, `abstract`, `final`, `enum`), `attrs` (after a function's parameters), `bases`,
  `mixins`, `doc` (D documentation text, before wrapping), `imports` (a Type's `NAME=D symbol`, sorted) and
  `annotations` (`Annotation` nodes; one with a `dName` prints as a UDA, one without has no run-time effect).
- **`origin: implicit`** on a constructor: D supplies it (a row, no text).
- **Bodies:** a `Block` (translated statements, under `// port:translated <element>: <rules>`, the rules being the
  union of the body's nodes' rules, I6); a `HandBlock` of `kind: body` (a `port:body` region; an unwritten one holds
  the placeholder statement); or an expression (`=> x`, R24's accessors). A member's `HandBlock` without a kind is a
  `port:hand` block.
- **References:** `dName` on `GetField`, `GetStatic` and `Call`, `callee` on `GetStatic`, `Call` and `Access` (a D
  spelling that isn't the Java name), `dType` on `Var`, `Hoist`, `New`, `NewArray`, `Cast`, `Conv`, `InstanceOf`,
  `ClassLit` and `DynCast`, and `init` on `Param` (a default argument).
- **A new kind, `DSym`** (`callee`): a D symbol by name, such as an enum member, a D type's static, or `__FILE__`.
- **Units:** `dModule`, `upstream` (`project@tag`), `licence` (the Java file's leading comments), `licenceLine` and
  `leaf` (a JDK leaf module). In stage L a unit's `Type` may be followed by module-level `Method`s (R28's
  forwarders).
- **I7** is checked: after lowering, a `Refused` node sits only in a Type's `members`, with its `element` (a pending
  member or nested type).

**The printer** (`Printer`, `irprint.go`) prints a D module per `dModule` (units in type-id order), with
`ModuleHeader`'s licence header, the selective imports the code names, `@safe:` and one `port:generated` region per
type. A type's text is `LayOut` of its documentation, head and blocks:
- mixins;
- each run of fields (or enum members) as one block;
- each other member;
- R3's `mixin template Defaults` (an interface's `default` methods);
- the `// port:pending` lines, sorted by element.

Then come its module-level functions. Statements and expressions print as the body translator spells them: an
operand is parenthesized unless it is an atom. Literals print from javac's constant (`c`) through the body
translator's spellers (`body.Spell*`), the one literal printer of finding 8.3. A UDA goes on its own line, a label on
its statement's line, and a blank line follows a local class, as the pinned dfmt lays them out. A form with no D
spelling is an error: `Yield`, `SwitchExpr`, J-only forms, an instance `Init`, and a `Refused` in a body.

**`Derived` from the IR** (`DerivedFromIR`): the printed text, a row per declaration with an `element` (adapted when
its `rules` are set), the pending members, the unwritten bodies, the imports and the type parameters.

**D facts from the IR** (`IRFacts`, `irderive.go`): what `describe!(T)` reports of a generated type, read off its
declarations:
- its constructors' parameters, spelled as a description spells them (`size_t` as `ulong`, a `__LINE__` default as
  `cast(ulong)__LINE__`);
- its non-private function names (with the members `mixin JavaObject` and `mixin I.Defaults` add, overload aliases,
  and the names a `port:hand` block declares);
- whether it declares `mixin template Defaults`;
- its functions' signatures;
- its base class.

`AssembleFacts` turns them into the `Facts` a derivation reads, as `Porter.baseFacts` does from descriptions, and
`DFactsFromDescription` reads a real description into the same form. A test compiles the printed goldens and compares
the two. The one difference found is that `describe!(T)` drops a protected constructor, because it reads
constructors through `getOverloads(T, "__ctor")` from its probe module. The IR keeps it, so a subclass's
`super(...)` to it is no longer refused.

**`settle`** (`Settle`, `irsettle.go`) runs lowering rounds over the batch. Each round reads the facts of the
types the previous round generated from their stage-L declarations, and only hand-written D is described. It stops
when a round repeats the previous one's types and bytes (canonical FIR), with `Porter.Emit`'s rule for types that
trade places: once a generated set repeats, the batch restarts from the union and only shrinks. The lowering is a
parameter: B3–B7's passes, and until then the measurement bridge (`TrivialLower`).

**Golden data:** `tools/porter/testdata/ir/print/<case>/`:
- `case.json` (`flint.fir-print/1`, with the expected error of a negative case);
- `fir/` (a stage-L corpus);
- `d/<module path>.d.expected` (not `.d`, which the porter gate and the D tools read as source);
- `derived.json` (`flint.fir-derived/1`);
- `facts.json` (`flint.fir-facts/1`: each type's facts, and the assembled `Facts` of each type with bases).

The cases are `decls`, `stmts`, `exprs`, `no-yield`, `no-switch-expr` and `refused-body`. Together they hold every
kind stage L admits (`TestPrintGoldenCoverage`). Every printed module is the pinned dfmt's fixed point
(`TestPrintGoldenDfmt`).

### 1.8 Load and world, as built in B1 (`tools/porter/internal/ir/load.go`, `world.go`)

B1 closes B0's jtree gaps and adds the `world` pass. Where it differs from 1.1 and 1.3, this section is normative.

**jtree (Phase A's plugin and schema, `jtree-schema.md`).**
- **Binary names.** A unit's `binaries` maps every member type it names (corpus or not) to its binary name, where the
  two differ. The loader spells external nested types with it: `T:java.util.Map$Entry`, not `T:java.util.Map.Entry`.
- **Field descriptors.** Field declarations and field symbols carry `desc`, javac's erased descriptor. `F:` symbols
  take it, so an external field typed by a bounded type variable erases to the bound.
- **Members javac declares.** An enum's `values`/`valueOf` and a record's accessors, `equals`, `hashCode` and
  `toString` follow the source's members as `implicit` methods with `origin: mandated` and no body, and an implicit
  constructor carries `origin: mandated` too. The loader keeps `origin` on the `Method`, so a call to one of them is
  no longer dangling (I3), and the IR never takes one for a Java-written member.
- **Lone surrogates.** The reader decodes `const` itself (`jtree.Str`): a Java string is UTF-16, and Go's JSON decoder
  would replace a lone surrogate. `s:` constants keep javac's units.
- **Operation types.** A reference `==`/`!=` has `opType` `java.lang.Object` (javac's operator), and a string `+`
  or `+=` has `java.lang.String`, so every `Binary` and `CompoundAssign` has its required `opType`.

**Load additions.** `Outer.super` and `Iface.super` (javac's made-up `super` field) load as `This`, of the enclosing
instance or of `this`, typed as the superclass or the interface. A `case T v` label is a new J-only kind,
`TypePattern` (`var`), so the binding is a declared local. Record patterns stay `Refused`.

**The `world` pass** (`--passes load,world`, needs `fir`, gives `world`). It reads the API data from `--api DIR`
(default `api/`; a golden case's own `api/`):
- `upstreams.json` (each project's mapping repository);
- every `upstream/*.json` manifest, in file-name order (the first listing a type wins, as `Universe` does);
- the `mapping.json` of each repository a corpus unit's project, or a manifest type the world names, maps to.

Every file read is a corpus input, with its sha256, after the jtree inputs.

- **Element IDs of corpus declarations.** Each `Type`, `Method`, `Field` and `EnumConstant` outside a local or
  anonymous class gets `element`. A type's is its canonical name. A member's comes from the manifest member with the
  same owner, name and erased descriptor: a manifest parameter matches a descriptor parameter when the dimensions
  agree (varargs counts one) and the spelling is the class's canonical name or a dotted suffix of it, a type
  variable through its erased bound (the member's, then its type's, then each enclosing type's). Arity and the
  manifest kind (field or constant, method, constructor or annotation element) must agree. A manifest member that
  matches nothing, or two declarations, is reported, never guessed.
- **The spelling rule** (`accessors.go` `Signature`) spells only the members no manifest lists: erased source names
  without the package, type variables by name, `[]` and `...` kept, and an annotation element without `()` as the
  manifests write it. An element given twice in one type is a load error.
- **World symbols** get `element` (the manifest's when its type lists the member, else the rule's from the
  descriptor), `status` (`mapped`: a ported or adapted row classifies the element; `excluded`; `unmapped`), and the
  row's `d`, `category` and, for a pattern row, its key in `row`. The classifier is the porter's, moved to
  `internal/classify` and shared. `predicted` (R1) is a batch fact and waits for B3's `select`.
- **Checks** (I3, after `world`): every declaration outside a local or anonymous class has its element, and every
  world symbol its element and a status.
- **The report** (`--elements-report FILE`, `flint.fir-elements/1`): manifest types and members in the corpus,
  matched, unmatched and ambiguous members, the spelled declarations by why (`mandated`, `private`, `package`,
  `unlisted-type`, and `listed`: public or protected in a listed type yet missing from the manifest), the matched
  members whose rule spelling differs from the manifest's (`respelled`), local-class declarations, and the world's
  statuses. The CLI prints the sha256 of `world.json`.

**Whole JDK corpus** (1,175 jtree files, 1,195 units, the porter gate's cached corpus): `load,world --verify-ir`
gives 0 problems; 14,035 of 14,035 manifest members of the 1,170 manifest types it declares match, none
unmatched or ambiguous, and no public or protected member of a listed type is missing from the manifest. The rule
spells 16,970 other declarations (mandated 415, private 4,838, package-private 1,403, in unlisted types 10,314), and
1,848 sit in local or anonymous classes. 232 matched members spell differently by the rule (the manifest's
`ProcessBuilder#redirectError(Redirect)` against the rule's `redirectError(ProcessBuilder.Redirect)`: the manifest
keeps the source's own spelling), which is why the IDs come from the manifests. Two runs give byte-identical dumps and world digests. Load and world take 3.8 s
(2.7 s for load), 10.5–11.2 s with `--verify-ir` and a dump after each pass.

### 1.9 Expressions and conversions, as built in B4 (`tools/porter/internal/ir`: `convert.go`, `operators.go`, `calls.go`, `control.go`, `pending.go`, `attrs.go`)

B4 takes method bodies from stage J to stage L, form by form, as the body translator spells them. Where it differs
from 1.2, 1.5, 2.1 and 2.3, this section is normative. `Porter.Emit` stays the only emit path; nothing generated
changes.

**Passes** (`--passes load,world,convert,operators,calls,control,pending,attrs`), each per member with code (a method
or initializer body, a field initializer, an enum constant's arguments; javac's `mandated` members are skipped):
- **`convert`** (L8): widening stays implicit; a constant narrowed in an assignment gets its D cast (`dType`); boxing
  and unboxing are the new rule **B35** (api-mapping.md, jdk-port.md rule 8): `Nullable!int(n)`, and
  `i.isNull() ? throwNullPointerException() : i.get()` for a variable operand (any other operand waits for `order`);
  B14's primitive casts (`d2i`, `d2l`, then a narrowing cast); B34's upcast keeps its operand; the assignment and
  return contexts: `null` into a String is refused (R26), `null` into R23's Any is `Any.init`.
- **`operators`** (L9): B2 (the one literal printer prints javac's `c`), B4, B5 (`Is`, B32's `SliceIsNull`, R23's
  `AnyIsNull`), B6 (a branch javac widened or narrowed is cast), B9, B13 (masked distances), B17 (boolean `&` cast
  back to `bool`), B19 (`Cat`, left-nested as the translator concatenates, adjacent literals folded), B20 (`DCall` of
  `idiv`/`irem`/`ldiv`/`lrem`). Decisions read javac's `opType`; nothing is promoted again.
- **`calls`** (L10), its B3 part: locals and fields by their D names; `This{implicit}` for a bare field, an explicit
  `This` where a local of the field's D name hides it; another type's static through its row (`callee`); an array
  variable's `cast(int) a.length` (R26). Calls, `new`, `instanceof`, B26 and B30 are refused for B5; array access
  and creation, lambdas and switch expressions for B6.
- **`control`** (L13), its B1, B7, B8 and B10 part: locals' D names (a clash with a visible D name takes a trailing
  underscore, as the translator does), their D types from the facts, conditions without javac's own parentheses,
  javac's implicit `super()` dropped (a Throwable's is refused, R8). `throw`, `this(...)`/`super(...)` are refused
  for B5; switch, try, synchronized, labels, for-each, assert and local classes for B6.
- **`pending`** (I7): a member whose code still holds a `Refused` node, or a form no pass lowered, becomes a pending
  member: a `Refused` in its type's members with its element and the first refusal in source order. The corpus is
  then in stage L. When B5 and B6 add passes, `pending` stays after the last lowering pass.
- **`attrs`** (L15): `pure`, `nothrow`, `@nogc` from the lowered body (`Method.attrs`); none for a virtual member. B4's
  forms call nothing, so no callee fixpoint yet.

**A refusal names its owner.** A `Refused` node's `why` starts with the slice that takes the form (B5, B6, B7, B3/B7
for a signature, or B4 for a refusal B4 keeps), and `rule` names the rule. The R26 a body's difference needs goes on
its `Method`'s `rules` (the row, I11), never on the body's rule line.

**Declaration facts** (`ir.Decls`) are what B3's passes will give: a field's D storage and flags, a type's D
spelling, a method's parameter D names (R11's `other`), D value types, Throwables, virtual dispatch. Until B3, a golden
case reads them from its `decls.json` (`flint.fir-decls/1`), and the porter's comparison bridge from the body
translator's own environment (`irbodies.go`). Without facts every spelling is refused as B3's.

**Schema (`flint.fir/1` minor 3).**
- **`parens`** on an expression counts the parentheses Java wrote. It has no semantics; the printer keeps one pair,
  as the translator keeps `(a + b)`. The loader sets it (B0 dropped `parens`).
- **Stage `JL`**: the corpus between the first lowering pass and `pending`. The checker admits stage J's and stage
  L's kinds and leaves I4's J-only forms and I7's policy to stage L.
- **`Concat` keeps its operands** when javac folded the chain, with javac's value as `c`: `PREFIX + "x"` prints as the
  concatenation the source wrote, and a chain of literals folds to one literal in `operators`.
- **Loader fix:** a compound assignment's `conv` is its own; B0's loader also wrapped the assignment in `Conv` nodes.

**Printer changes (B8's):** a string constant is the oracle's text (units joined by spaces; B8's goldens had them
packed), a negative floating literal is not an atom, a conditional's lowered branch cast is unparenthesized, a
widening `Conv` with a `dType` is a cast, and a compound assignment's right operand is parenthesized unless it is an
atom (`x += (a * b)`), all as the translator writes them.

**The comparison** (`flint-porter --emit … --translate-bodies [--jtree DIR --typed] --ir-jtree DIR --ir-bodies
REPORT`, `flint.fir-bodies/1`): every body the translator considers is also lowered by `ir.LowerMember` from the
same javac tree, printed by `Printer.BodyLines`, laid out by the same dfmt, and compared with the module the emit
wrote. Whole-JDK result, 42 packages: see `coordination/notes/engine-reports/compiler-b4.md`.

**Not done in B4:** I2 (context types are checked for `null` only; B5 adds the invocation contexts); string
conversion of a non-String operand (String.valueOf's rules); R23's `AnyOf`; the lowering of `volatile` reads and
writes (coordinator decision 4) waits for B3's ProcessSlot/ProcessWord declarations.

### 1.10 Calls, nulls and order, as built in B5 (`tools/porter/internal/ir`: `calls.go`, `nulls.go`, `order.go`)

B5 lowers calls, object creation, `throw`, `this(...)`/`super(...)`, `instanceof`, and the null checks and
evaluation order they need, as the body translator spells them. Where it differs from 1.2, 2.1 and 2.3, this section
is normative. `Porter.Emit` stays the only emit path; nothing generated changes.

**Passes** (`--passes load,world,convert,operators,calls,nulls,control,order,pending,attrs`):
- **`calls`** (L10), B5's part. javac's resolved method (the call's `sym`) is mapped to its D target by the
  declaration facts (`Decls.Callee`): a method of the class, a mapped member of another type through its row, or an
  engine binding. javac's symbol owner decides B30 (a supertype's member named without a type, by its D member
  name) and B34 (another type's static named without its type); nothing walks the supertypes and no overload is
  chosen again. The shapes: a call of the class's own method or a static (`DCall`, or R28's `Access`); a call
  through a variable (B22: `DCall` with `recv`); on a call's result (B29); `super.m()` (B34, `recv` the `DSym`
  `super`); an engine binding (`DCall` with the binding's template in `text`, `$0` the receiver); B21's
  `s.isEmpty()` (`DMember` length `== 0`) and `s.equals(t)` (`==`), B24's `s.length()` (`cast(int) javaLength(s)`),
  B31's array `clone()` (`Dup`); `new` (B12, the constructor javac chose, its D type in `dType`; B11 when thrown);
  `this(...)`/`super(...)` (B23, a `CtorCall` with R8's `file`, `line` placed by `CalleeFact.complete` for a
  Throwable, javac's implicit `super()` of a Throwable included); `Objects.requireNonNull(x[, "msg"])` as a
  statement or assigned, and the String/array guard `if (x == null) throw new NullPointerException(...)` (B18: a
  check, or for a String or array nothing, R26); a field of another object of the class (B26) and a supertype's field
  (B30, `Decls.Inherited`); `instanceof` gets its D type (B25). Every argument is checked in the invocation context
  (JLS 5.3, I2) against the D parameter: identity, primitive widening, `null` to a class reference (never to a
  String, R26), an array to its supertypes; a class reference passed as a supertype is B34's.
- **`nulls`** (L11): Java's NullPointerException check points (R8): a call through a reference (B22), on a call's
  result (B29) and another object's field (B26) are marked (`facts.nulls`), unless D can't hold `null` there (a
  struct or enum) or a guard `if (!(o instanceof T t)) <jump>` left the binding non-null. `instanceof` without a
  binding becomes `Is(DynCast, null)` (B25).
- **`order`** (L14): each statement's expressions are walked in Java's order (JLS 15.7), and in front of the
  statement go, in that order, the `NullCheck`s, B29's `Hoist` temporaries (`auto receiver1 = a.b();`) and B25's
  bindings (`T t = cast(T) x;`). This is the translator's rule where it applies, so every body it translates comes
  out the same. Where the translator refuses, the temporaries keep Java's order instead: a check after an effect in
  its statement moves every operand Java evaluated before it into a temporary (`auto operand1 = f();`) first, in
  Java's order (outermost first), unless it reads the same at any time (a constant, a local, `this`); a compound
  assignment of a field above such a check is refused. An `else if` whose condition needs something in front becomes
  an `else` block; an if's, else's or loop's single-statement body that needs it gets braces. A check in a
  conditionally evaluated operand, a loop's condition or update, or a constructor call's arguments is refused for
  B6 (desugar turns those into statements).
- **`attrs`** now meets each callee's attributes (`CalleeFact.attrs`); `throw`, a `NullCheck`, `new` and `dup` take
  what they take in the translator. The class's own callees carry their facts' attributes until B8's `settle`
  iterates the batch.

**Declaration facts** (`ir.Decls`, B3's to give): `Callee(owner, sym, recv)`, `Delegation(owner, sym, self, n)` and
`Inherited(owner, sym)`, answered by `CalleeFact` (`d`, `params` as signatures with `?` for an unresolved type,
`static`, `varargs`, `member`, `attrs`, `inherited`, `access`, `template`, `imports`, `complete`). A golden case's
`decls.json` gives them under `callees` and `inherited`; the porter's bridge asks the translator's environment by
element (`ir.SymElements`, the world's element IDs) and refuses a pending member as the translator does.

**A refusal B5 keeps** names slice `B5` (String methods other than B21/B24's, a downcast that needs a
ClassCastException helper, `throw` of anything but a `new` or a caught local, `Objects.requireNonNull` as an
expression); the forms it hands on name `B6` (above; arrays, lambdas, anonymous classes), `B3` (`varargs call`, R7's
facade; a field of another class's object) and `B7` (explicit type arguments, a generic `new` or `instanceof`).

**Schema (`flint.fir/1` minor 4):** a `DCall` keeps javac's method (`sym`) and a binding's template (`text`); `DMember`
(a D member of a value, B21). B4's `calls` pass is version 2.

**The comparison** adds `--ir-adopt`: a body only the IR lowers is emitted in the translator's place (never one an
earlier pass's compile check or oracle refused), so `--oracle` verifies it against Temurin; the report counts
`adoptedWritten` and `adoptedDropped`. Whole-JDK result: `coordination/notes/engine-reports/compiler-b5.md`. Since
1.20 it is a landing mode, not a measurement only.

### 1.11 Declarations, as built in B3 (`tools/porter/internal/ir`: `decl.go`, `dtype.go`, `members.go`, `constants.go`, `declfacts.go`, `declare.go`)

B3 takes declarations from stage J to stage L: the passes `select`, `place`, `types`, `members` and `constants`
(L2–L6), between `world` and the body passes. Where it differs from 1.2, 2.1 and 2.2, this section is normative.
`Porter.Emit` stays the only emit path; nothing generated changes.

**Inputs** (`ir.DeclInputs`). The passes read the corpus, the world and the rule tables, plus what only the batch
knows. The porter serves them from an emit's final batch (`porter/irdecls.go` `porterInputs`); a golden case from
`inputs.json` (`flint.fir-decl-inputs/1`, hand-written JSON):
- each Java type's row (mapped, or R1's prediction for a batch type), plan kind and storage, manifest type
  parameters with their bounds, D template arity, Throwable chain, superclass, default methods and value kind;
- a batch type's port plan (kind, storage, method and accessor attributes, plan v2 `defaults`, `interfaces`, `state`);
- the D facts of hand-written bases (`Facts`: base constructors, members, Defaults, signatures, each base's
  signatures);
- `port:hand` blocks and the names they declare;
- **source facts jtree doesn't carry yet:** annotations (with `CheckAnnotations`' refusal and the `deprecated` and
  `pragma(inline)` prefixes), `@Nullable`, Javadoc, a literal initializer as written, R6's accessor shape, and
  javac's `overrides` (the manifests' superclass chain until then). A member no manifest lists has B1's spelled
  element ID; where the source spells a parameter type otherwise (`Signature#isSpi(Service)`, not
  `isSpi(Provider.Service)`), the source's spelling keys the row, as the porter keyed it.

**The passes.**
- `select`: a Type's `dKind` (class or interface; R3's D-3 interface as an abstract class) from its plan; a Java
  enum, record or annotation, a missing plan, a plan kind that doesn't fit, a D-3 interface that extends interfaces,
  templated storage and an unknown annotation refuse the type (`State.Declared.Refused`; the Type keeps no `dKind`).
- `place`: a unit's `dModule` from its type's row; `dName`s by R19, R24's `name_`, a field named like a method's
  `_`, R13's `<Outer><Name>` for a generic type's nested type.
- `types`: the D spelling of every field, parameter and result signature (`dtype.go`): the type map, rows with R13's
  spelling through an outer type, R27's type parameters, template instances, wildcard bounds and raw-type and arity
  refusals, R5's `@Nullable` forms. A form without a rule is the porter's refusal text.
- `members`: the declaration shapes of `Derive`, `deriveFields`, `deriveMethod`, `deriveConstructor`,
  `DeriveAccessor`, `genericMethod`, `withHand` and `overloadAliases`: `dMods`, `attrs` (plan and plan defaults),
  R3, R7, R8's file and line (`DSym` defaults) and R26 message, R11's heads, R24, R26's base signatures, R27 member
  templates and erased storage, `HandBlock` (its `type` is the owner's signature) shadowing the Java members it
  names, `Alias` nodes, the `mixins`, and a pending member as a `Refused` with the porter's reason. A refused nested
  type stays (undeclared, so its members' symbols resolve, I3) with a `Refused` beside it.
- `constants`: B33. A literal as written; else javac's folded constant (`Field.c`) lowered by `convert`,
  `operators` and `calls` (so it prints as the translator's B33 text, `Other.LIMIT - 1`); a floating expression
  takes javac's folded value. Without a value the field is pending.
- **`volatile`** (coordinator decision 4): `storage: atomic`, `dType` `shared ProcessWord` (a primitive) or
  `shared ProcessSlot!(T)` (a reference). The body passes refuse its reads and writes (`B4: volatile field`) until
  they lower them to `get`/`set`.

**Schema (`flint.fir/1` minor 4):** `storage` on a lowered `Field` (`plain`, `accessor`, `constant`, `atomic`,
`skipped` for `serialVersionUID`). The decl passes leave stage `JL` (`Alias` and `DSym` are stage-L kinds).

**Declaration facts** (`ir.DeclFacts`, `State.Facts`): the body passes' `Decls` from the declared corpus: a field's
D name, storage and flags (a pending field, a skipped `serialVersionUID` and an atomic field are refused), another
batch type's or a mapped world static spelled through its type, locals' D types, parameters' D names, value types,
virtual dispatch and R8's Throwables.

**The superset check** (`flint-porter --emit … --ir-jtree DIR --ir-decls REPORT`, `flint.fir-decls-check/1`): after
the emit, the passes run over the jtree corpus with the final batch's inputs (every type an attempt derived is in
the batch), and every declaration and row `Derive` wrote (`Derived.Heads`, `Derived.DeclRows`: the D declaration
without documentation or body, and the row without the rules a translated body or the oracle adds) is compared with
the IR's, printed by B8's printer. With `--ir-bodies` too, every candidate body is lowered a second time with the
IR's own facts (`irDecl` in `flint.fir-bodies/1`, and `unblocked`: where B4's declaration refusals now stop), and the
body passes then run over the declared corpus with `--verify-ir`'s checks. Results: see
`coordination/notes/engine-reports/compiler-b3.md`.

**Goldens:** `testdata/ir/cases/decl-<pass>-{positive,refusal,hazard}` (15 cases; jtree recorded with the Phase A
plugin), each with its dumps and `decls.expected` (every element's declaration, row and pending reason,
`TestDeclarationsGolden`).

**Not done in B3:** R13's hoisted nested types beside a generic outer type are named but not moved to module level;
R2, R12, R15–R18, R20–R22 and R25's own test are B10's; `@disable this()` and the computed `this()` region, R8's
`typeof(null)` overloads and the R28 forwarders are text the printer doesn't get from B3 yet; the jtree items above.

### 1.12 Statements and new forms, as built in B6 (`tools/porter/internal/ir`: `desugar.go`, `arrays.go`, `statements.go`)

B6 lowers the statements the body translator writes (B15, B16, B27, B28, B31) and adds the forms it refuses, each
under a new rule (B36–B42, api-mapping.md "Body forms"). Where it differs from 1.2, 2.1 and 2.3, this section is
normative. `Porter.Emit` stays the only emit path; nothing generated changes.

**Passes** (`--passes load,world,desugar,convert,operators,calls,nulls,arrays,control,order,pending,attrs`):
- **`desugar`** (L7), first: B16 drops `assert` with its condition and message, which Java never evaluates (an
  `Empty` keeps the rule); B39 splits a multi-catch into one clause per class, each with a copy of the block whose
  variables get fresh local symbols (I3); B41 turns a switch statement's arrow cases into case groups ending in
  `break` unless the case always jumps.
- **`arrays`** (L12), after `nulls`: B31's `a[i]` on a variable is `CheckedIndex` (`checkIndex`, R26 on the row);
  `new T[n]` gets `checkSize` and its D element type (refused for `char`, `float`, `double`, whose D default differs,
  and for several dimensions); an initializer is a D array literal, an empty one `null` (R26); a store or compound
  store whose value has an effect is refused (the index check moves). `calls` no longer refuses arrays.
- **`control`** (L13) gains B27, B28, B15 and the new statements:
  - B27: through the engine-binding rows `java.lang.Object#monitorenter()`/`#monitorexit()` (asked as
    `Decls.Callee` of `M:java.lang.Object.monitorenter()V`), a block is `Block{Hoist monitor = x;
    enterSynchronized(monitor); ScopeExit{exitSynchronized(monitor)}; ...}` and a synchronized method's body starts
    with the two calls on `this`; without the rows, `DSynchronized`. `nulls` marks the lock's check on the statement
    (`facts.nulls = B27`) and `order` places it before the block. The scopes name the monitor local (`monitor`, a
    suffix when visible) so a Java local of that name inside takes `monitor_`, as the translator names it. A row that
    doesn't resolve refuses; a static synchronized method and an R23 `Any` lock are refused (B6 keeps them).
  - B28: a catch's D type from the facts (`Exception` for Java's), its variable named by the scopes; `Error`,
    `Throwable` and a jump out of `finally` are refused; try-with-resources waits (no rule yet).
  - B15: an int, short, byte or char selector (cast to `int` when narrower), labels as decimal ints (`DSym`), Java's
    fall-through as `GotoCase`/`GotoDefault`, a default `break` when Java has none; B40 (String) and B42 (an enum whose
    D type is a value type) are the same switch on D's string or enum; a local declared in a case group is refused.
  - B37: a for-each over an array is `DForeach` (new kind, stage L; the variable's D type from the facts); a
    conversion per element and an `Iterable` are refused. B38: a label on a loop or switch, and labelled jumps; a label
    on another statement is refused.
- **`order`** places what goes before the new statements (a switch's selector, a foreach's array, a synchronized
  lock) and walks their blocks and case groups in their scopes. **B36:** a check point that can't go in front of its
  statement (a conditionally evaluated operand, a loop's condition or update, constructor-call arguments) is now made
  in place when its receiver is a variable: `Cond{Is(x, null), throwNullPointerException(), x}`.
- **`nulls`**: a pattern binding the left operand of `&&` tested is non-null in the right operand (no check), unless
  the right operand assigns it.
- **`attrs`**: B27's nodes drop `pure` and `nothrow`; `CheckedIndex` and `new T[n]` drop `nothrow` and `@nogc`, an
  array literal `@nogc`.

**Lambdas, method references, local and anonymous classes (R9, R13)** stay refused, now after their interface or
supertypes' D declarations are checked (`Decls.TypeD`): a missing or generic declaration is the first refusal (B3's
facts, B7). Lowering them needs the declaration passes (B3) to declare a local class's members and R9's delegate
overloads; B6 records the forms. A call of a local class's method is refused with its declaration (I3).
Switch expressions, pattern switches, guarded cases and try-with-resources also wait.

**Schema (`flint.fir/1` minor 6):** `DForeach`. The `lower` and `calls` cases run the new pass list; new case
`statements` (Statements: positive and hazard forms; Refusals: one pending member per refused form).

**Translator fix (same slice):** an unbraced if, else or loop body whose statement needs something in front of it
gets braces in `body/translate.go` too (B5's finding 1).

Whole-JDK result: `coordination/notes/engine-reports/compiler-b6.md`.

### 1.13 Generic bodies, as built in B7 (`tools/porter/internal/ir`: `declfacts.go`, `calls.go`, `control.go`, `declare.go`, `members.go`; `porter/bodies.go`, `porter/basesig.go`)

B7 lowers bodies over type variables and generic types, and fixes R27's override headers. Where it differs from
1.2, 2.1 and 2.3, this section is normative. `Porter.Emit` stays the only emit path; no body the translator writes
changes (the translator refuses every generic form).

**Bodies (B43, B44; api-mapping.md "Body forms").**
- **Locals** (`control`, through `Decls.TypeD(owner, member, sig)`, which now takes the member): a type variable or a
  parameterized type is spelled by the declarations' own `spelling` (`dtype.go`), with the type's parameters and the
  member template's in scope, so a local reads as its declaration would: `E x = peek();`, `List!(E) m = l;`. R27's
  refusals stay B7's (an enclosing type's type variable, a raw use, a template's arity, a wildcard over a generic
  bound); an unmapped type argument is a mapping fact.
- **`new`** (`calls`): a generic class's constructor (javac's choice, B12) on the instance of the type javac inferred,
  diamonds included; the callee's D type must be the template the instance names.
- **Callees of generic types** (the porter's bridge, `typeEnv.generics`): while the IR asks for a callee, a manifest
  parameter or result typed by a parameterized type or by the declaring type's type variable reads as an unresolved
  reference (`?`), not a refusal. javac typed the call, so the invocation check (I2) still refuses a primitive or an
  R23 `Any` argument there. The translator never sets the flag, so its output is unchanged.
- **Own members** (`DeclFacts.Callee`): a parameter typed by a type variable keeps its signature (`TE;`), the D
  parameter being the template's own; an argument of that type matches it, any other is a conversion the check
  refuses.
- **R23's `Any[]`** (`isAny`): an element of Java's `Object[]` is R23's `Any`, so storing a type variable's (or any
  class reference's) value there, or calling through it, is refused until `AnyOf`.

Still refused, by design: an unchecked cast to a type variable or a parameterized type (D's `cast` is checked and
gives `null` where Java's succeeds; B5's `reference cast`), `instanceof` a parameterized type (D instances are
distinct classes), explicit type arguments, generic methods Java dispatches virtually (R27), and storage over type
parameters (erased storage, jdk-port.md rule 3): a body that reads such a field stops at its pending field.

**R27's element signatures** (`members`, and the porter's `Derive`, alike). A one-parameter generic type whose bases
are each instantiated with its own parameter, or declare no member of the name, overrides a base member that the hand
port declares with its type parameter where Java declares `Object` by taking the parameter for R23's `Any`
(`override bool contains(E o)`, `override E[] toArray()`). The bases' descriptions instantiate templates with
`Object`, so the rule reads the chain's described signatures (`BaseFacts.Methods`) and refuses to guess when a base
has no description (`elementBaseMethods`); the row moves from R23 to R27. Checked against the hand-written
`AbstractList!E` on DMD and LDC: a scratch `Vector(E)` with the four headers the porter now writes, and a `Stack!Object`
over it, compile; with R23's `Any` all four "override nothing".

**Goldens:** new cases `generics` (the declaration and body passes over Box and Refusals: positive forms, and one
pending member per refused form; `bodies.expected`) and `decl-members-generic` (the element signatures; `decls.expected`
and `bodies.expected`). `lower`'s generic `new` now stops at its callee facts (the case has no declaration facts).

**Schema:** unchanged (`flint.fir/1` minor 6): B7 adds no kind or field.

Whole-JDK result: `coordination/notes/engine-reports/compiler-b7.md`.

### 1.14 Transitive emission, the batch fixpoint's constructors and static initializers (`porter/transitive.go`, `nested.go`, `bodies.go`; `ir/constants.go`)

The batch emits what its bodies need when the porter can derive it, and settles across the batch. Where it differs
from 1.7, 1.11 and R13 (2.2), this section is normative.

- **Member types the manifests leave out** (R13). A private or package-private nested class or interface of an emitted
  type is pulled into the batch when a declaration or body of its outer type (or of another pulled member type) names
  it: a field's type or initializer, a signature, a body, a supertype (`neededNested`, a fixpoint). It gets a manifest
  entry synthesized from its declaration (every member, private ones included; in the run's own copy of the type map,
  so a clone such as the porter gate's never sees another run's entries) and is emitted under R13 in its outer type's
  region and module. Its placement, DUB reachability (the emit's unreachable-package check), closure probe and leaf
  budget are therefore the outer type's. Not pulled: enums, records, annotations, an inner class of a generic type,
  serialization proxies, a type a `port:hand` block declares, and the member types of a type whose plan says
  `"nested": "pending"`. After a derivation, a pulled type that the outer type's text names nowhere but in its own
  declaration, its R13 alias, `// port:pending` lines and `port:body` regions is left out again, and its rows are
  forgotten (`unusedPulled`, `forgetDeclared`): the batch never pays for a type only pending members need. A pulled
  type that doesn't derive keeps the pending line the batch wrote before (`a nested class (R13)`). `--emit` reports
  the pulled types it emits with the declaration that needs each (`pulledTypes`); `--no-transitive` turns it off.
- **Constructors in the batch fixpoint.** A constructor another type of the batch declares (derived in an earlier
  pass) is called as it will land, as methods already were (`Constructors` reads the batch rows).
- **Hoisted member types** carry no `static` in the IR's head either (the porter's form; a hoisted type is module
  level).
- **B45, static initializers** (O13's lowering half, `constants`). A static final reference field whose initializer
  is not a constant becomes a `private static shared ProcessSlot!(C) NAME_` and a getter `static C NAME() @property
  nothrow` that publishes the value once (`setIfAbsent`), computed in a nested `pure nothrow` function. Readers keep
  the field's spelling. Java runs a class's static initializers once, in order, at first active use (JLS 12.4); the
  getter runs one initializer at its field's first read. They agree when the initializer has no effect but the new
  object: D's `pure` rejects any other effect, including a read of another lazy static, so no initialization cycle can
  form. Taken only for `new C(constants)` of a type declared in the same unit, in a class without a static
  initializer block, in a DUB package that depends on flint:conc (`TypeInfo.noSlot`). Everything else keeps the field
  pending, with the blocker in its reason (`a constant whose initializer is not a literal (B45: ...)`): primitives
  and Strings, other initializers and static blocks wait for O13's class-initialization guard. Cost: one atomic load
  per read, one `ProcessSlot!C` instance per field type, nothing linked a program doesn't read; a module constructor
  would run every initializer at start-up, link them all, and abort on a module cycle. **Not emitted yet:**
  `Porter.Emit` leaves the field pending. The D purity check works as intended but refuses the whole type: an
  `--ir-adopt` run that emitted ECPoint's getter failed with "`pure` function `initial` cannot call impure
  constructor", because the porter declares ECPoint's private constructor without `pure`. Emission waits for the
  attrs pass to prove the constructor `pure nothrow` before the field is declared (the landing path's step).

In the whole-library compile (round 8): a pure constructor that may throw keeps the getter without `nothrow` (CL72);
Java enums' constructors are compiled (CL74), so their constants take this form or the snapshot's (CL78); and a field
this form refuses is a run-time static of its class's Java initializer (CL75, JLS 12.4), which also takes the class's
lazy statics so that its initializers run in source order.

**Golden:** `testdata/ir/cases/decl-static-init` (Point: two lazy statics and their readers; one pending field per
refused form, including a `noSlot` type). Whole-JDK result: `coordination/notes/engine-reports/transitive-emit.md`.

### 1.15 The analysis before emit, as built in G0–G2 (`tools/porter/internal/analysis`; `ir/facts.go`)

The design is GraalVM native-image's points-to analysis restated over FIR stage J (coordination
`graalvm-design.md`). Where this section differs from that design, this section is normative. Nothing in
`internal/porter` reads the analysis yet, and no generated file changes: O1 and O4 consume it later.

**Passes** (`analysis.Registry()`, flint-porter's registry; `flint-porter ir --passes ...,hierarchy,pta,...`):
- `hierarchy` (G1, needs `world`, gives `hierarchy`) and `pta` (G2, needs `hierarchy`, gives `pta`) run on stage J,
  after `world` and before the lowering. They refuse any other stage.
- `census` (needs `pta` and `lowered`, after `pending`) reads each pending member's first refusal for the census.
- `flint-porter analysis --jtree DIR [--lower] [--k N|inf] [-j N] [--report FILE] [--hierarchy-report FILE]
  [--precision] [--verify-ir] [--dump-ir P|all --output DIR]` runs `load,world,hierarchy,pta` (with `--lower`, the
  declaration and body passes and `census` after them) and prints time, heap, sizes, precision and the census.

**Facts across lowering (G0, I12).** `Node.Facts["hierarchy"]` and `Node.Facts["pta"]` are written on stage J and
sealed in a ledger the corpus keeps in memory. The pass manager applies one rule after every pass: a node a pass
puts in place of a child carrying analysis facts takes the facts it lacks, and the child's J origin becomes its
origin (a list child matches by index when the list kept its length, a Type's member by symbol). `copyNode` records
the original as a copy's origin (B39's multi-catch clauses, a receiver read twice). The verifier checks I12 on every
node: an analysis fact equals its J origin's. A corpus read back from a dump has facts but no ledger, and I12 is then
not checked. A pass declaring `Keeps` (the analysis passes) puts no node in place of another and is not
snapshotted.

**G1: the universe and the extension policy.**
- Dense IDs in symbol order: every corpus type (nested, local and anonymous included), a class per lambda and
  method reference (`T:<owner>$$Lambda@<offset>`), every world type, and every array type the corpus names
  (`T:<element>[]`); every method (with a synthetic `<clinit>()V` and `<instinit>()V` per corpus type, and each
  lambda class's functional method) and every field.
- Supertypes are reflexive and transitive bitsets. A type with a supertype outside the corpus has unknown further
  supertypes; the subtype test then answers "unknown" only when the other type's cone is open or outside the corpus,
  and, for a class, when the superclass chain leaves the corpus. External types are interfaces or classes by how
  the corpus uses them (implemented or an interface call's owner; extended, a virtual call's owner or allocated).
- Overriding is JLS 8.4.8.1 with generic supertypes' type arguments substituted before erasure, so
  `String.compareTo(String)` overrides `Comparable<T>.compareTo(T)`. Dispatch is JLS 15.12.4.4: the superclass
  chain, then the maximally specific default method.
- The extension policy is `api/compiler/extension-policy.json` (`flint.compiler.extension-policy/1`): per mode
  (library, app) and element kind (type, method entry, method targets, field writes), conditions in order with
  the policy and reason of the first that holds. The conditions are the analysis's vocabulary, checked at load. A
  type's cone is open when it or a subtype in the universe is open. A method entry is `escaped` when it overrides
  a method outside code can name (or may: a supertype is outside the corpus) in a type outside code can't name:
  it is an entry once its class is instantiated.
- Facts: `type:<policy>:<condition> cone:closed|open[:T:via]` on a Type; `entry:… targets:… [overrides:M|M]
  [overriders:N]` on a Method; `writes:…` on a Field. `--hierarchy-report` writes `flint.fir-hierarchy/1`
  (`api/compiler/schema/fir-hierarchy-1.json`). Not built: A1's `dmd -X` scan of hand-written D subclasses
  (ADR-038 retires hand-written library D; app mode, G11, takes Flint AOT's classes).

**G2: reachability and points-to, library mode.**
- Graph construction builds a template per method with code, on `-j` workers; templates name universe IDs only,
  so they are the same on any worker count. Each local has one flow; every expression flow is filtered by its
  erased static type (javac's checkcasts make it hold). Lambda bodies share their enclosing method's template
  (their captures are its locals); a local class's `K<n>` reads the enclosing method's local.
- Modelled beyond calls, fields and arrays: string conversion (`toString` on a non-String operand), boxing
  (`valueOf`) and unboxing (`xValue`), for-each over an Iterable (`iterator`, `hasNext`, `next`),
  try-with-resources (`close`), varargs packing, `Array.clone`, a record's implicit canonical constructor's field
  stores, a default constructor's `super()`, enum `values`/`valueOf` and record accessors. A catch parameter is
  open. Throw flows (A5) are G3's.
- States: at most K exact types and a null bit, then saturated (every instantiated subtype of the declared type),
  then open (types outside the universe too). An open value of a closed cone reads the instantiated subtypes of
  its type, so it stays precise while there are at most K of them. A saturated flow's uses read the
  all-instantiated flow; a saturated receiver's invoke reads its target's one saturated invoke.
- Roots: L1's open entries (public or protected members of types outside code can name; parameters open,
  receivers open for an open type, results escaping; a public constructor of an instantiable class instantiates
  it), L1's escaped entries on instantiation, L2's open fields, L3's unknown calls (an open receiver on an
  overridable method, or a receiver class outside the corpus), and L5's class initializers of reached types. An
  open receiver also links the target and its overrides in open classes: an outside subclass runs what it
  inherits. L4 (engine callbacks) and L6 (snapshot objects) wait for bindings v2 and G4.
- Escape: a value passed to an unknown or external call, returned from an entry or stored in an open field
  escapes; an escaping array (or a saturated or open escape under a type arrays belong to) opens its elements.
- Facts (`pta`): on a reference expression `exact:T`, `types:T|T`, `sat`, `open`, `null` or `empty`, then
  `nonnull` when null never reaches it; on a call also `targets:M|M`, `targets:sat`, `targets:none` and `unknown`;
  `unreachable` on a method nothing reaches; `instantiated` on a Type; a field's state on its Field.
- `--report` writes `flint.fir-analysis/1` (`api/compiler/schema/fir-analysis-1.json`): the corpus digest (I10),
  the universe's and solver's sizes, fact counts, reach counts and the unreachable methods, the precision table,
  the census, the unit-to-unit module edges of reachable code (`names`: what the code names; `links`: what its
  calls dispatch to) for compile-library's DAG, the call graph and the most saturated declared types.
- The census ranks unsupported features by the public entries that reach a member having one (strongly connected
  components of the call graph, entry sets as bitsets) with one shortest trace: native methods without a usable
  engine binding, unmapped or excluded callees outside the library (by owner), load refusals, and, after
  `census`, each pending member's first refusal.

**Goldens:** `tools/porter/testdata/analysis/cases/` (`flint-porter analysis --golden`, `go test
./internal/analysis`): `library` (every policy condition the case's types reach, a local allocation through an
open interface, an open parameter, a private field, a cast never taken, a lambda, a local class escaping as a
Runnable, an abstract class only an outside subclass instantiates, records), and `lowering-generics` and
`lowering-decl-static-init`, which run the analysis and then every declaration and body pass with `--verify-ir`:
the facts survive to stage L on DCall, Assign, Local and Refused nodes. 1 and 8 workers give the same bytes. The
whole-JDK measurement (budget, determinism, precision table, census) is `coordination/notes/engine-reports/
g2-analysis.md`; `FLINT_ANALYSIS_JDK=<jtree dir> go test ./internal/analysis -run TestWholeJDK` enforces the
budget (10 s and 1 GB allocated above the loaded corpus) and 1-against-N byte identity.

### 1.16 The whole-library compile (ADR-038; `porter/library*.go`, `tools/compile_library.py`)

`flint-porter compile-library --jtree DIR --out DIR [--prefix flint.jdk]` compiles every type of a jtree corpus into
a parallel tree. It is a mode of its own: `Porter.Emit`, the committed regions and every gate that regenerates them are
unchanged (the Go changes it needs are guarded by `ir.Library(inputs)` / `libMode(decls)`).

- **Universe.** load and world over the corpus. The world's mapped statuses are cleared: no hand-written row is ever a
  compiled type's callee. Every top-level and member type of the corpus gets its D symbol from the compiler: the
  leaf module `<prefix>.<java package>.<lower-case name>` (jdk-port.md rule 1 under the tree's prefix), R13's
  `<Outer><Name>` hoisted to module level for a member type of a generic type, R19's underscore for druntime's
  reserved class names (`Error_`) and a leaf named like a package. The type map's language types (String, the boxes,
  Object, Throwable, Exception, Class) are never declared; its library types (List, Set, Collection, Map, Optional)
  yield to the compiler's declarations.
- **Generated sources (M7).** The corpus also holds the OpenJDK sources the JDK build generates, which
  `tools/porter/jtree_corpus.py`'s `GENERATED_SOURCES` extracts from Temurin's `src.zip`: java.lang's `CharacterData*`,
  and java.nio's X-Buffer typed buffers (ByteBuffer, CharBuffer, Short/Int/Long/Float/DoubleBuffer and their heap and
  read-only heap implementations) and genExceptions' exceptions of java.nio, java.nio.channels and java.nio.charset,
  with CharsetDecoder and CharsetEncoder (cutover 5, round 10). The direct and byte-view buffers (`Direct*`,
  `ByteBufferAs*`) stay out: Unsafe and ScopedMemoryAccess memory, an engine's. The corpus's other jtree files
  regenerate byte for byte.
- **Declarations** (`libraryInputs`, an `ir.DeclInputs` built from the corpus): the default plan per Java kind with
  state `compiled` (a pending private field keeps its type), javac's type parameters and bounds, the Throwable chain,
  and the D facts of each base read off the previous round's stage-L declarations (`collectFacts`). The five
  declaration passes run in rounds over a fresh copy of the corpus until refusals and facts repeat; a type refused for
  good (an enum, a refused base) is excluded from later rounds' spellings, so no declaration names a type that isn't
  emitted.
- **Bodies.** Every body, field initializer and instance initializer goes through `ir.LowerMember` with the IR's own
  declaration facts plus `libCalls`: callees, constructors, delegations and fields of any declared type as the compiler
  declared them, JDK internals only through `api/port-plan/engine-bindings.json` (a binding's primitive parameter is
  its JVM letter, so a primitive argument passes by identity or widening, and a reference is checked by the engine's D
  signature; the row's `attrs` are the callee's, so a caller keeps `pure nothrow @nogc` through it; a row binds the
  calls from other classes, while a class's own pending native is still answered by its own declaration facts).
  A body with a refusal becomes a stub
  (`throw compilerStub("<form> [<slice> <rule>]: <detail>")`, Java's UnsupportedOperationException from the generated
  `<prefix>.internal.compilerstub`); a refused field initializer makes the field pending; a refused instance
  initializer stubs the constructors. Attributes are inferred to their greatest fixpoint over the whole library.
  **CL57** (`ir.FoldInstanceInitializers`, pass `initfold`, run on the loaded corpus before the declaration passes;
  golden `initfold`): a class's instance variable initializers and instance initializer blocks run, in source
  order, in every constructor that doesn't start with `this(...)`, right after its `super(...)` call, as Java runs
  them (JLS 12.5); the field is declared with Java's zero default, an initializer that is that default is dropped,
  javac's mandated default constructor that receives statements is printed, and a block's locals are renumbered past
  the constructor's. Before CL57 the declaration pass, which keeps only initializers it can copy as literals (none in
  library mode), dropped every one: `ZipEntry`'s `size = -1`, `Adler32`'s `adler = 1`, `IntSummaryStatistics`'s
  `min = Integer.MAX_VALUE` (oracle triage, 2026-12-04).
- **Pre-emit analysis** (`library_analysis.go`, rules CL1–CL25, graalvm-design.md section 8's V-rules): each class of
  D compile error the first builds hit is a rule that corrects a declaration to the rulebook's D form or refuses the
  construct before any D is written, counted in the census. A D error the analysis passed is a surprise: it is closed
  by a new rule with a test (`library_test.go`), never by patching the output. CL11 is the hook for build-time
  initialization (G3/G4): static initializer blocks are not emitted as D static constructors.
- **Layout.** One leaf module per top-level type; DUB sub-packages are the strongly connected components of the Java
  package graph the printed imports give (one large `core` component holds java.lang, java.util, java.io and their
  cycle); `probes.json` lists every generic type's instantiation, which the build compiles.
- **Driver** (`tools/compile_library.py`): `emit` runs the mode; `build` type-checks the tree on DMD and LDC
  (`-o- -verrors=0 -preview=dip1000`) over the module graph's components in dependency waves, `--jobs` at once, with a
  content-hash cache per component (its modules' text, the compiler and flags, the rule tables, and the interface text
  of every module it reaches; a module with a template counts whole); `sizes` measures LDC -O3 and -Oz leaf objects
  beside today's hand modules. Results stream to `build-progress.jsonl` and merge into `census.json`
  (`flint.compile-library-census/1`) in a fixed order: the same inputs give the same tree and census whatever the job
  count.
- **Object and the boxes (ADR-038 decision 2, R5 and R23 for compiled code).** `java.lang.Object` is the compiled root
  class `Object_` every compiled class extends (its overlay, CL50: `opEquals`/`toHash` reach `equals`/`hashCode`, the
  native `hashCode` is the identity hash); an interface or type variable converts to it through D's dynamic cast,
  a String, array or druntime Throwable is refused. The boxes are compiled classes: boxing is `valueOf`, unboxing
  `xxxValue()` with the receiver's NullPointerException check. An interface the library doesn't declare leaves the D
  base list (CL51). The body passes' throwing helpers are the tree's own (CL52, `<prefix>.internal.{division,arrays,
  nullcheck}`), so a body throws the compiled exception classes. Lambdas (B50) and local classes (B49) are lowered as
  the library's too: they extend `Object_`, or their interface's adapter when it has default methods (CL56), and a
  generic body that converts a type variable to `Object_` compiles only in the instances D can convert (CL55).
- **Oracle** (`compile-library --oracle CENSUS`, `tools/compile_library.py oracle`): every compiled body of the
  modules the build found clean is recorded on Temurin (body.JavaDriver, 16 JVM shards, every corpus package opened)
  and replayed by a `port:oracle` unittest appended to a scratch copy of its module, run by a runner per module and
  compiler linked against an archive of every tree module that compiles alone and one of the hand-written packages the
  tree imports. Verified means it passes on DMD and LDC; `oracle.json` has each body's verdict or noOracle reason.
  Receivers and comparisons follow `api/compiler/oracle.json` "library": an instance body's object is made per case
  by a compiled constructor of its class with sampleable, reference-free parameters (the same one on Temurin and in
  D; javac's default constructor when the source declares none), else without a constructor on both sides, D's object
  zeroed field by field as `allocateInstance` leaves Java's (`body.UnconstructedReceiver`); a constructed run that
  gives no verdict (a stub, no receiver) falls back to the unconstructed run's. The inputs carry R14's twins. A body
  whose replay disagrees runs again in record mode, and its verdict names the first differing case with both
  outcomes; a body whose differences are all R26's on a null field (Temurin's NullPointerException with no null
  argument, D's empty array or String) is a deviation, counted apart from verified, failing and noOracle; when the
  rest differ only where D reaches a compiler stub, the body counts as reaching a stub, not as a different result
  (oracle triage, 2026-12-04).
- **Oracle coverage** (oracle-coverage-2, 2026-12-04; `porter/oracle_library.go`, the same "library" row):
  - a member of a generic class runs on the class's erased D instance (each template parameter bound to its
    erasure's compiled class, else `Object_`), its parameters and result typed by their erasures (`erasedSig`);
  - an abstract class's or an interface's instance body runs on a compiled concrete subclass or implementation that
    G2 marks instantiated and that reaches it by Java's dispatch (`concreteFor`); G2's hierarchy and pta passes run on
    the loaded corpus after the tree is written, so their facts never reach the compile. An abstract class's
    constructor, and a body no concrete class reaches, run on the minimal subclass;
  - a constructor body's object, and a void body's object made per case, are compared field by field after the call
    (`body.FieldProbe`, read through `tupleof` by base-class depth); a non-null result of a compiled class by its
    `typeid` and fields; a box result through its accessor;
  - the no-run list is data (`noRun`), followed through the compiled calls; a runner the compiler rejects drops the
    replays its errors name and builds again (DMD with `-allinst`); each module's runner binaries are deleted after it
    runs;
  - every noOracle reason the census reports is either a declared reason (`noOracleReasons`, counted as
    `noOracleDeclared`) or counted as `noOracleUndeclared`, which ADR-038's gate must bring to zero; `byCompiler`
    gives each compiler's own verdicts.
- **Replay spelling** (oracle-coverage-3, 2026-12-04):
  - a call through a class's name (`C.f(...)`) skips an overload set's first member when it is private or protected,
    on DMD and LDC (a call through an object doesn't): it fails to compile, or resolves to another overload by an
    implicit conversion. A private or protected static body that shares its name is called through a forwarder the
    module copy inserts into its class (`privateForwarders`), resolved inside the class as the class's own code is;
  - an abstract class's object is the oracle's own minimal subclass, declared in the module copy
    (`body.MinimalSubclassD`, `ownMinimalSubclass`): it forwards every constructor with its default arguments and
    implements the abstract methods introspection sees. `__traits(getOverloads)` skips a non-public first member too,
    so an abstract method that heads such a set has a declared reason;
  - a typed null names its type as the receiver's class instantiates it and imports it; a compiled `Object`'s null
    is `cast(Object_) null`;
  - a String result's identity hashes (a qualified class name, `@`, 1 to 8 hex digits) are masked on both sides
    (`identityHashes`).
- **Evidence strength** (oracle-coverage-4, 2026-12-04): a verified body's verdict is graded by what its replay
  compared (`body.Evidence`): a result, state (a constructed object's or a void body's object's fields, a throwable's
  message, cause and class through the tree's runtime, the arrays passed in, the statics a static body writes), only
  exceptions, or only a constructor not throwing. The last two count as `verifiedExceptionOnly`, by cause, not as
  verified (`evidenceBuckets`). Statics are set to Temurin's values before each call and compared after it
  (`staticEffects`), so the order the bodies run in doesn't matter; reference arguments are sampled only as null or a
  menu lambda, so arrays are the arguments a body can change (`argumentEffects`).
- **Inputs** (oracle-coverage-5, 2026-12-04; `porter/oracle_inputs.go`): besides the sampled boundary inputs, each
  body is recorded with up to two argument lists that pass its preconditions (`validInputs`): its top-level guards
  (an if that throws, a checkIndex/checkFromToIndex/checkFromIndexSize/Arrays.rangeCheck call) evaluated over
  candidates (small distinct counts and indexes, arrays and Strings of length 8, object samples), or with no readable
  guard its parameters' names (an offset and a length stay inside the array). A reference parameter's candidate is an
  object of its class (a public constructor of primitives and Strings, else a public static factory such as `of`,
  else a concrete subtype's); a class no such constructor makes gets its receiver from a constructor taking those
  objects, else from its own static factory (`OracleBody.Factory`). A receiver whose class has an `advanceWith`
  method calls it once before the body in extra cases (`Case.Prepared`).
- **Objects and verdicts** (oracle-coverage-6, 2026-12-04): an object sample is built from its parts to
  `objectDepth` (`body.ExprValue`: declared `valueSamples` (static factory calls; object and enum constants are pending
  fields in the tree, B45), a public constructor or factory taking objects, a concrete subtype, an inner class through
  its outer instance; Temurin builds it by reflection); a reference field's object has `nestedFields` of its own fields
  compared (`FieldProbe.Parent`); a body whose sole action is throwing an exception made from literals compares its
  message too and counts as full evidence (`soleThrows`, "contract"); a constructed receiver's run that reaches a stub
  is the body's verdict, never the fallback's (`stubVerdictStands`).

### 1.17 Build-time class initialization, as built in G4, G5 and G8 (`tools/porter/internal/buildinit`)

GraalVM's build-time initialization adapted to D (design: coordination `notes/engine-reports/graalvm-design.md` §7).
A static initializer runs at build time only where the analysis proves it safe; its values become D source. Where it
differs from the design, this section is normative. Nothing in `Porter.Emit` or the whole-library compile calls it
yet: it writes artifacts the compile reads (§10's interface).

**Command.** `flint-porter init-plan --jtree DIR [--out DIR] [--no-temurin] [--readers FILE] [--emit-d DIR
[--names FILE | --library]] [--policy FILE] [--java DIR]` loads the corpus (`load`, `world`), classifies, evaluates and writes
`init-plan.json` (`flint.init-plan/1`) and `snapshot.json` (`flint.snapshot/1`); `--emit-d` writes each D module's
declarations (`forms.json`, and text for review). The whole JDK takes about 7 s with Temurin and 3 GB.

**Policy as data:** `api/compiler/init-policy.json` (`flint.compiler.init-policy/1`): the forbidden classes (S5:
never allocated by a build-time initializer), the stateful classes (allocated, never snapshotted: Throwable), the
unsafe call prefixes (S3: System, Runtime, Class, reflection, Object.hashCode/getClass, ServiceLoader, the default
locale and time zone), the pure calls outside the corpus, String's value members (CL83: no effect but their result,
no class initialized, as the compiled tree's runtime and the simulator hold String), the B47 accessors (field accesses on the object they name),
the R29 handle types and handle-making calls (VarHandle, MethodHandle, Unsafe, `objectFieldOffset`: such a static is
form `handle`, its initializer is not run), the budgets, and the perturbation environment.

**Classification (G4).**
- **Effects** are A3-lite summaries over the class-hierarchy graph (no PTA): per method, and per exact receiver type
  for calls on `this` (`new HashMap<>().put(..)` dispatches HashMap's hooks exactly). A receiver is exact when it is
  a local only ever assigned `new C(..)`, a final (or effectively final) static initialized by `new C(..)` or by a
  static factory whose every return is `new C(..)`. Each method has one local summary (its own effects and callees);
  an initializer's effects are its local summary closed over the callees it reaches, breadth first.
- **The world is closed for initializers.** The extension policy's open types (§4.1 of the design) don't apply: an
  initializer has no parameters, and every object it reaches was allocated by corpus code at build time (reflection,
  `Class.forName` and `ServiceLoader`, the ways to bring in another class, are unsafe calls). So a virtual call takes
  the corpus cone's implementations.
- **Rules:** S1 relevant supertypes; S2 effect-safe (no write of another class's static; a mutation of an object the
  initializer didn't allocate is unsafe when it also reads another class's mutable reference static, and a mutation
  of an object another class's static holds always is); S3 unknown is unsafe (natives, calls outside the corpus,
  refused bodies, the policy's prefixes, javac's generated record `equals`/`hashCode`/`toString`, an enum's
  `valueOf`); S5 forbidden allocations; S10 effectively final statics (private or package-private, never assigned
  outside the initializer: otherwise form `mutable`, shared storage, not data, and not snapshotted); a class is
  build only if every class its initializer triggers is (or has nothing to initialize), re-checked after evaluation.
  S8 cycles of the trigger graph among build classes are recorded per class (`order`).
- **Forms before evaluation:** `S0` (javac constant), `handle`, `mutable`, `S4` (run-time class), `pending`.

**Evaluation (G4 tier 1, G5 tier 2).**
- **Simulator:** an interpreter of the static initializer over stage J (Java arithmetic with JLS 5.1.3 conversions,
  shifts and division, string concatenation of integral, char, boolean and String operands, 1-D and n-D arrays,
  loops, labelled jumps, int, char and String switches, `new` with field initializers and `this(..)` chains, javac's
  record constructors and accessors, enum constants, box caches, String's value methods, calls dispatched on the
  receiver's exact class, other build classes initialized first). Anything else aborts the class to tier 2.
- **Temurin:** a generated `InitDriver.java` in source-launch mode on the pinned `temurin-jdk-21.0.13+9`, with
  `--add-opens` for every corpus package: `Class.forName(c, true, ..)` in trigger order, then a reflective walk of
  each static into the canonical form (S5 and S6 refusals, objects outside the corpus, lambdas). A second walk over
  every initialized corpus class's statics finds objects a build class shares with another class (V16): a root
  another build class's static holds becomes an alias (`r:`), an interior object refuses that static.
- **Checks:** a second JVM in the perturbed environment (`user.*`, `TZ`, `LANG`, line separator, encoding, another
  working directory, `-Xshare:off`, `-XX:hashCode=2`) and another valid trigger order must give the same canonical
  bytes (else `envdep`, S4); an S8 cycle (at most 4 classes) runs once per first trigger (else `order`); tier 1 and
  tier 2 must agree byte for byte (else `disagree`). An initializer that throws is S9 (`error`). Temurin only
  demotes; a demoted class's values aren't kept (they may be the build machine's).
- **Snapshot format:** per class, its statics in source order and its objects numbered in depth-first pre-order;
  values in the oracle's `body.Value` text (`s:` UTF-16 hex, `f:`/`d:` raw bits), `@id`, `e:` enum constant, `r:`
  alias; object fields from the top superclass down, each class's sorted by symbol.

**D forms (G8),** as the probe settled them on DMD 2.114 and LDC 1.43 (`testdata/snapshot-probe`,
`TestSnapshotFormsProbe`):
- **S1:** `enum T NAME = v;` for a primitive, String or null (floats as exact hex literals, `nan` only canonical);
  `static immutable T[] NAME = [..];` for a primitive array only read by element and length.
- **S2:** the design's `private static C NAME_ = new C(..);` is rejected by both compilers ("is a thread-local class
  and cannot have a static initializer"). The form is one private thread-local **holder struct** per D module,
  initialized by one compile-time expression (a CTFE builder function when objects are shared or cyclic), and a
  getter of the field's name, `static C NAME() @property nothrow @nogc { return snapshot_.C_NAME; }`. The objects
  land in `.data` (not the GC heap), every thread's holder points at the same objects, the GC scans them, cycles and
  interface-typed roots work, and a monitor works on them. Each class a graph instantiates gets
  `package(flint) this()(SnapshotTag, fields..) pure nothrow @nogc`, which emits no symbol unless used; LDC's
  `--gc-sections` drops the instance and the holder's generated `__xopEquals`/`__xtoHash` (DMD keeps them).
  `SnapshotTag` lives in `flint.jdk.internal.snapshot`.
- **Refused to S3 by the emitter:** an array two references share (D duplicates array literals in static data), an
  object of another module's graph (CTFE can't read another module's static), a class the tree doesn't spell, a
  cycle through a private field of another module, a non-canonical NaN (CTFE quiets signalling NaNs).
- **Java enums (CL78):** an enum's own constant is its snapshot's object (Enum's `hash`, `name`, `ordinal`, then its
  fields), built by its snapshot constructor through `Enum`'s; any other reference names it (`e:`). A graph may hold a
  constant of its own module (a local of the CTFE builder), not another module's. An alias root is kept only when its
  target is static data.
- **Readers of an S2 static aren't `pure`** (a pure function can't read mutable static data): V4 and the attrs pass
  must treat a snapshot getter as impure, as they treat B45's.
- **Names:** the emitter spells through `Names` (a class's D spelling, a field's D name and type, a module).
  `porter.LibraryInitNames` (`library_init.go`) reads them off the whole-library compile's settled stage-L
  declarations (`init-plan --library`, which also writes `names.json`, `flint.init-names/1`); a refused, generic,
  local or anonymous class spells nothing, so the static that needs it is refused to S3. `--names FILE` takes a table.
- Arrays a holder's roots and objects hold are static data too: one array for every thread (probe
  `arrays-across-threads`).

**Golden data:** `tools/porter/testdata/buildinit/<case>/` (`java/`, `jtree/`, `case.json` with policy additions;
`plan-sim.expected`, `snapshot-sim.expected`, `forms-sim.d.expected` without a JVM, `plan.expected` and
`snapshot.expected` with Temurin; `FLINT_INIT_UPDATE=1` rewrites them). Cases: `simulator` (arithmetic, arrays,
nested `new`, cross-unit), `forms` (S1, S2, an alias, a cycle; `TestEmittedFormsCompile` compiles and runs the
emitted D on both compilers), `demote` (one class per rule, S9 included), `perturb` (a seeded `System.getProperty`,
an identity-hash-keyed map and a two-class order cycle, each caught by tier 2).

### 1.18 The Java forms J1–J4, as built (`tools/porter/internal/ir`: `functional.go`, `forms.go`, `foreach.go`, `calls.go`, `statements.go`)

The forms B6 refused, lowered with J2ObjC's algorithms (google/j2objc, Apache-2.0; the pass catalog is coordination
`notes/engine-reports/j2objc-passes.md`), re-implemented on the FIR, not transcribed. Where it differs from 1.2, 1.12
and 2.3, this section is normative. `Porter.Emit` stays the only emit path; the translator refuses every one of these
forms, so no body it writes changes.

**Where each form is lowered.** `desugar` (L7) rewrites a form into statements the later passes already lower, so
every expression inside still goes through `convert`, `operators`, `calls`, `nulls`, `arrays`, `control` and `order`:

| Rule | Form | Lowering |
|---|---|---|
| B48 | `Outer.this`, an enclosing instance's member (inner member class) | `calls`: D's `this.outer` (R13's nested class), the enclosing class's facts; B27 on `this.outer` |
| B49 | local and anonymous classes | `desugar`: a `static final` local class with B50's capture fields and `outer_`; its methods lowered by the whole body pipeline with the class's own members as facts (`localClassDecls`); `calls` reads `Outer.this` as `outer_` |
| B50 | lambda, method reference | `desugar`: a `static final` local class before the statement; its method is lowered by the whole body pipeline with the enclosing member's facts (a synthetic method, its fresh locals above the enclosing member's) |
| B51 | switch expression evaluated first in its statement | `desugar`: a variable and a statement switch before the statement, `yield` assigns it and breaks (through a label when nested) |
| B52 | pattern switch, arrow cases | `desugar`: an if-chain over `InstanceOf` with bindings (B25), the selector once, a `NullCheck` unless `case null` |
| B53 | for-each over an Iterable | `desugar`: `Hoist iterator = x.iterator()`, a `NullCheck`, `while (hasNext())` with the variable from `next()` (unboxed through a variable) |
| B54 | try-with-resources | `desugar`: per resource `scope (success)` close (`ScopeExit` with `kind: success`) and a catch of `Exception` that closes with `addSuppressed`, then rethrows |
| B55 | a label on a block | `control`: `Goto` to a unique label after the block; reused loop labels renamed (B38) |
| B56 | boxed `x op= v`, `x++` as statements | `desugar`: `x = box(op(unbox(x), v))` with javac's `conv`; `convert` lowers the boxing |
| B57 | varargs call | `members` declares a non-Object varargs parameter as a plain array; `calls` packs the trailing arguments (`NewArray`, B31) |

**Capture shapes and their D forms (B50).** Java captures values; D's closures capture variables, and a delegate
that escapes allocates its frame on the GC heap (not `@nogc`). The choice per shape, as built and as the next
slices extend it:

| Capture shape | Built form (J1) | Allocation per evaluation | Where a cheaper form applies (not built) |
|---|---|---|---|
| none | `static final class LambdaN : I` without fields, `new LambdaN()` | one object (Java may reuse one; JLS 15.27.4 leaves identity unspecified) | an S2 static object once G8 lands: zero run-time allocation; a D `function` literal where the compiled API takes a function pointer |
| effectively final locals | one field per capture, holding its value; the constructor copies them | one object | a `scope` delegate literal where the callee's D parameter is a `scope` delegate (A4 proves it doesn't escape): zero; a templated functor struct only inside an engine's hot path (A7's template cost) |
| the enclosing instance (`this`, an implicit member, `this::m`) | an `outer_` field; every `this` in the body is `outer_` | one object | `&this.m` (a bound D delegate, no allocation) where the API takes a delegate |
| a bound receiver other than `this` (`expr::m`), `super::m` | refused | — | a `receiver` field evaluated at creation with Java's null check there |

A D delegate literal or a frame-capturing nested class is never generated for an interface-typed context: the
interface keeps Java's behaviour (identity per evaluation, `Object` methods, defaults through R3), and a frame closure
would allocate where the class form allocates the same one object. The class is `static` (no frame pointer) and
`final` (no vtable beyond the interface's).

**Locals.** `nextLocal` reads a floor for a lambda's synthetic method (the enclosing member's next free local), so the
passes' fresh locals inside the lambda never reuse an enclosing local's symbol. The classes are named `LambdaN` per
member (D's names are per function), their symbols carry the expression's source offset (I9).

**Schema (`flint.fir/1` minor 7):** `ForEach.conv` (an array element's conversions, from jtree), `Lambda.returns`,
`MethodRef.returns` and `MethodRef.types` (javac's `mtype`), `ScopeExit.kind` (`success`), and the stage-L kind `Goto`.

**Local and anonymous classes (B49)** reuse B50's class form: the captured locals (javac's `K<n>`) become fields
named like the locals, `Outer.this` (depth 1) becomes `outer_`, and the class's own members are the facts of its
methods' lowering. Built for a superclass of Object, declared interfaces, methods and fields with no initializer or
a constant one, javac's implicit constructor; the enclosing body may only create it (a variable of its type or a call
of its methods would need its facts in the enclosing passes).

**Not built (refused, with their own reasons):** a local class used beyond its creation, an anonymous class with
constructor arguments or an explicit constructor; an enclosing instance two steps out; a pattern switch with colon cases, constant labels or record
patterns; a switch expression after an effect in its statement; Object varargs (R7's `Any[]` facade).

**Goldens:** `j2objc-enhanced-for`, `j2objc-labels`, `j2objc-resources`, `j2objc-switch`, `j2objc-autobox`,
`j2objc-varargs`, `j2objc-outer`, `j2objc-local` (Java inputs derived from J2ObjC's translator tests, with the attribution line in
each source) and `forms-lambda` (Flint's own), each with `bodies.expected`. Their oracle check (the case's Java on
Temurin against the expected D on DMD and LDC) is in coordination `notes/engine-reports/java-forms/oracle/`.

Whole-JDK result: `coordination/notes/engine-reports/java-forms.md`.

### 1.19 Pre-emit validation on instances, and the surprises metric (G9; `porter/library_instances.go`, `library_findings.go`, `api/compiler/validation.json`)

G9 (graalvm-design.md section 8 and 13) finishes the whole-library compile's analysis: the D errors left after CL1–CL25
were all in generic code, where D checks overrides, interface implementations, covariant results and overload sets
once per **instance**, with the template arguments substituted, and in function bodies (DMD runs body semantics only
when the declarations of a whole compile are error-free, so fixing the declarations of the large `core` component
unmasked a layer of body errors). Where it differs from 1.16, this section is normative.

- **Instances.** `supertypes(spelling)` reads a D spelling such as `PrimitiveIterator!(int, IntConsumer)` to its
  library type and walks its base lists with the arguments substituted; `instances()` are the instances D compiles:
  every instance the declared tree names (declarations, bodies, base lists), each template's Object instance (the
  build's probe), closed over the base lists.
- **The rules** (each with its V-rule in `validation.json`'s `analysisRules`, a test in `library_g9_test.go`, and the D
  probe that motivated it in the G9 report):

| Rule | V | Decides |
|---|---|---|
| CL2c (amended) | V2 | covariance through instances (`supertypes`) and through a type parameter's Java bound |
| CL13 (amended) | V3/V1 | a stub constructor's `defaultOf!(T)` takes the base's parameter types substituted, imported as the base binds them; a private base constructor of the same module is callable. The stub is made and thrown before that base call (`auto stub_ = compilerStub(...); if (stub_ !is null) throw stub_; super(defaults);`): called first, a base that checks its arguments threw its own exception (oracle round 5: DeflaterOutputStream's NullPointerException for GZIPOutputStream's stub) |
| CL14 (amended) | V5 | a generic interface's rewritten `I!(args).Defaults!(args)` mixin is checked again in later rounds |
| CL14i (amended) | V1 | a Defaults body's names are imported inside the mixin template; importing them at the mixing module's level reorders DMD's analysis into a template cycle |
| CL21a / CL21r | V3 / V11 | no forwarder to a base function declared abstract, hidden behind a same-named member of a mixing class, or whose result doesn't convert (re-checked once CL2c settles) |
| CL25 (amended) | V5 | a Defaults body names a generic interface's statics through its instance |
| CL26 | V6 | a class that declares one of an interface's defaults, or whose type parameter the generic Defaults' alias would shadow, takes the other defaults as its own members instead of the mixin (D keeps a mixed-in copy as a second virtual function, and dispatch through the interface reaches it) |
| CL27 | V3 | a body that calls a member template one of whose parameters no argument determines (or only through a module-qualified instance) is stubbed |
| CL28 | V3 | R11's JavaObject only where the class (or its D chain) declares equals(Object) and a compareTo that takes the class |
| CL29 | V7 | a synthesized function that collides with another in an instance is declared under `static if` (with the class's own declared `override` where the forwarder it replaces did) |
| CL30 | V9 | a protected member another module reaches from a non-subclass, and R24's private storage another module's body uses, are public |
| CL31 | V11 | a body that uses the value of a call whose result CL2c widened is stubbed |
| CL32 | V11 | an engine binding whose D function speaks a hand-written type the tree compiles is unusable |
| CL33 | V6 | a concrete class implements every function its D base chain leaves abstract (a stub) |
| CL34 | V3 | a `this(...)` that would resolve to the calling constructor once Java's upcast is gone is stubbed |
| CL35 | V11 | R23's Any is a struct: no `is`, cast, Any[] from another array, or a type parameter's Object value as an Any argument; R14's string is no class |
| CL36 | V5 | `new` of a template without arguments (a raw type) is stubbed |
| CL37 | V11 | an instance passed, returned or initialized where another instance of the same template is expected is stubbed |
| CL38 | V5 | a constant of a generic type is inlined (javac's value, JLS 13.1) or spelled through its Object instance |
| CL39 | V12 | no Object probe for a template whose type parameter's Java bound Object breaks, when the tree instantiates it |
| CL40 | V3 | R8: a Throwable constructor whose (String) would match another's (String, String) takes no file and line |
| CL41 | V7 | a body whose helper (B31's checkIndex, B20's division) the class's own member shadows is stubbed |
| CL42 | V11 | a template body that compares a type parameter's value with null or returns null for it, where an instance binds the parameter to a value type, is stubbed |
| CL43 | V1 | a body that names its outer instance from a type R13 declares at module level is stubbed |
| CL44 | V13 | a local class's functions (B49, B50's lambda classes) say `@safe`: D infers no attribute for them |
| CL45 | V6 | a local class implements its interfaces: their Defaults mixins (not inside an interface's own default body, where the mixin would recurse or miss imports: stubs there), Object's equals and hashCode with identity semantics, other functions by stubs; a default body records the imports its local classes' mixins need |
| CL46 | V3 | a call whose argument converts to two overloads' parameters without an exact match (D: "matches multiple overloads") is stubbed |
| CL47 | V6 | a body whose local class would implement one function with two incompatible results is stubbed |
| CL48 | V8 | an import only function bodies need is declared in those bodies (a Defaults body's in the default method): module-level import edges decide the order DMD analyses an import cycle in, and through them a class deriving from a template instance was analysed while the instance's module was still importing |
| CL49 | V11 | the IR's library-mode conversion refusals are findings on the member |
| CL50 | V2 | the compiled root class `Object_` carries R11 once (`opEquals`, `toHash`) and its native `hashCode` and `toString` (ADR-038 decision 2); a call javac resolved to Object's own `equals`/`hashCode`/`toString` is `Object_`'s member, never the hand library's engine binding (`flint.java.lang.objectmethods`, D's `Object` only); Object's other bindings (monitorenter, wait, notify) stay |
| CL51 | V1 | an interface the compiled library doesn't declare (`java.lang.constant.Constable`, a refused one) leaves the D base list |
| CL52 | V1 | the body passes' throwing helpers are the tree's own (`<prefix>.internal.{division,arrays,nullcheck}`), throwing the compiled exception classes |
| CL53 | V13 | a Java enum is a final class extending `Enum!E`: constants are static finals built at build time, `values()`/`valueOf(String)` overlays, the Java constructors stubs |
| CL54 | V3 | a class given a snapshot constructor keeps an explicit default constructor (D would take the implicit one away from its subclasses) |
| CL55 (amended) | V11 | a body converting a type variable's value to `Object_`, or reading CL97's erased storage back as the variable (the condition is then `is(T : <erasure>)`), is printed under `static if (is(T : Object_) \|\| is(T == interface))`: an instance whose argument is a String, an array or a druntime Throwable (no D conversion, R23) gets the stub. A constructor's stub branch calls the base constructor after the throw, CL13's call, when the base has no constructor callable without arguments (D wants the base call on every path; round 11) |
| CL56 | V6 | an interface with default methods, or one redeclaring `equals`/`hashCode`/`toString`, gets `abstract class <Name>_Adapter : Object_, I` beside it, mixing `Defaults` in once and forwarding the root class's methods; a lambda's class (B50) or a local class (B49) extends it (a lambda inside the interface's own default method would otherwise mix `Defaults` in recursively). Refused (R3): a local class implementing two such interfaces, an interface inheriting a default it doesn't redeclare. CL45 leaves a class extending an adapter alone (its declaration carries the `R3.adapter` fact): nothing is mixed in or stubbed a second time |
| CL57 | V13 | a class's instance variable initializers and instance initializer blocks run in each constructor that doesn't start with `this(...)`, after `super(...)` (JLS 12.5; pass `initfold`); javac's default constructor receives them and becomes an ordinary one |
| CL58 | V1 | a Java element `api/compiler/library.json` lists as an intrinsic calls the compiled tree's runtime (`<prefix>.{arrays,strings,names,throwables,locks}`) instead of its compiled body. Its `engineTypes` (M3) spell a JDK-internal type as a runtime type: `jdk.internal.misc.InternalLock` is `<prefix>.locks.InternalLock` under the JDK's `-Djdk.io.useMonitors=true` path (stub-engines decision 3). It is never made: `newLockOrNull()` is null and `newLockOr(o)` is `o`, so the streams synchronize on the monitor engine (B27), and `lock()`/`unlock()` on the null field throw Java's NullPointerException |
| CL59 | V13 | retired by cutover-2 (R8): a compiled `java.lang.Error` derives from D's `Exception`, so a catch of an `Error` subclass is `@safe` and no longer stubs the body |
| CL60 | V1 | an engine binding that throws is called through the tree's boundary (`<prefix>.boundary`, M2), which rethrows the compiled exception class |
| CL61 | V2 | the topmost class declaring `fillInStackTrace` calls it in its constructors, as Java's Throwable does (R8), through a private final unlocked copy `fillInStackTraceUnlocked` |
| CL62 | V6 | (CL81 replaces the declared members with the runtime's `JavaThrowable` base) a Throwable class over druntime's declares Java's Throwable members (`ThrowableMembers`): the cause in its own field `cause_`, moved out of D's `next` after a cause-taking `super(...)` (`takeCause_`), suppressed exceptions in `suppressed_` (`addSuppressed`/`getSuppressed`, disabled by the four-argument constructor's `enableSuppression`), `initCause`'s Java checks, and Java's `toString` (`getClass().getName()`, then `": " + getLocalizedMessage()` when it isn't null); a class extending `java.lang.Throwable` directly (`Error`, `Exception`) extends D's `Exception` (R8) |
| CL63 | V3 | a throwable with a `(String, Throwable)` constructor also gets `this()(string message, typeof(null) cause, file, line)`, so `new X("msg", null)` picks the cause form as javac does instead of being ambiguous (R8) |
| CL64 | V3 | a mixed-visibility overload set is printed public, package, protected, private (stably, in the slots the set had). A call through the type's name, `C.f(args)`, resolves from the member DMD's `mostVisibleOverload` returns: the first one more visible, as the caller's module sees it (`package` is public inside the package, private outside), than every member before it; DMD and LDC skip each member declared before it (oracle-coverage-3: `StringConcatHelper.prepend(2L, buf, false)` ran the char overload with `'\0'`, its boolean head being private). In CL64's order the members a caller skips are ones it can't reach. Calls through an object, unqualified calls and `this.`/`super.` calls resolve correctly either way. Runs after `widenProtected`, on the declarations the printer writes |
| CL65 | V3 | counts each call through a type's name whose javac-resolved target DMD skipped in the declared order (`skippedFrom`, DMD's rule for the caller's module): D resolved it among the other members, to another overload or an error |
| CL66 | V8 | a throwable class's non-virtual member (static or private, not an override) whose signature names a compiled class outside the throwable family is a `()`-template spelling it `imported!"module".Name` (druntime's `object.imported`), so the throwable's module doesn't import that class; only a caller instantiating the member reads it. NumberFormatException's package-private `forCharSequence(CharSequence, ...)` and the private serialization hooks `readObject(ObjectInputStream)`/`writeObject(ObjectOutputStream)` of ClassNotFoundException and ExceptionInInitializerError had put ~500 core modules into a compiled throwable's closure (cutover-2 item 8). The module's imports ignore the lazy spellings; the build cache key (`text_imports`) counts them |
| CL67 | V11 | an engine binding whose engine function's D result isn't an array where the Java method returns one is refused (`Security.getImpl`'s row answers with the engine's `Service` where Java returns `Object[]`); before B25's downcasts the call sites were stubbed for their casts |
| CL68 | V1 | M4: an engine binding whose only waiting rule is a result cast to a compiled class (`{"cast": "java.lang.Thread"}`) binds, its call `(cast(Thread) currentJavaThread())` with the class as the caller spells it; a class's own pending static (Thread's `currentThread()`) takes it, as M5's natives do |
| CL69 | V6 | M4's startup half: `java.lang.Thread` registers flint:engine-reactor's thread factory in a `shared static this()` (linked wherever Thread is) and attaches a logical thread as HotSpot does: the first is "main" in a "main" group under "system" (made once per process, a function-static `ProcessSlot`), later ones join it as Thread-N. A private `(ThreadGroup, string, bool attach_)` constructor adopts the object before the platform constructor's `currentThread()`; ThreadGroup gets a package `newSystemGroup_()` for its private constructor. Added only when the binding resolves and the three constructors are declared |
| CL70 | V2 | every compiled class answers Java's `getClass().getName()` with javac's binary name, `javaClassName_()` returning the literal from the class's symbol: a keyword-escaped class (`Error_` is `java.lang.Error`), C7's module map, a member class's `$` (`CryptoPolicyParser$ParsingException`), an anonymous or local class's `$1` (B49), and a lambda's class as `Outer$$Lambda` (HotSpot's hidden-class address is left out). The root class declares it, a throwable over druntime's implements the runtime's `JavaNamed` (through `ThrowableMembers`), every other class overrides its base's. The runtime's `javaNameOf(o)` reads it, and derives a name from the D spelling only for a class the tree doesn't compile. Oracle round 4: `new Error("m").toString()` had printed `java.lang.error.Error_: m`. **C14:** the literal is the declaring class's only (`typeid(this) is typeid(typeof(this))`, still `pure nothrow @nogc`); for an object of a subclass that doesn't override the member, a hand-written D class over a compiled one, it is null and `javaNameOf` derives the name from the object's own D type. `Object_.toString` and a throwable's `toString` read `javaNameOf(this)`. The cutover's hand `NoSuchElementException` had printed `java.lang.RuntimeException: ...` |
| CL71 | V9 | engines-6's file natives: a binding row's `{"field": "fd.fd"}` argument reads the receiver's field path, as JNI's `GET_FD` does (a null descriptor object reads as -1, which the engine reports as "Stream Closed"), and a `"result": {"field": "fd.fd"}` stores the engine's result into it, as `SET_FD` does (`open0`). A field on the path that is private to another module prints `package` (FileDescriptor's `fd`, which Java's natives read through JNI). A class's own instance native takes a binding that names its receiver (M5 for instance natives), and a name the engine module imports selectively (`FileOpenMode`, from flint.os.file) is imported from its own module. Write-backs: `"result": {"field": "fd", "value": -1, "before": true}` writes the field before the call, which reads its old content (`close0`: `javaFileClose(javaExchange(this.fd, -1))`, as `fileDescriptorClose` resets fd before closing, so a closed stream never reaches a recycled descriptor even when the close throws); `"also": [{"field": "fd.append", "value": "$2"}]` writes further fields after the call, skipped when it throws (`FileOutputStream.open0`'s append flag, which FileChannelImpl reads) |
| CL72 | V4 | a B45 lazy static whose constructor is `pure` but may throw (TimeUnit's division by its scale) gets a getter that isn't `nothrow`, and its readers lose `nothrow`: the getter throws at the field's first read, where Java's class initialization would throw at the class's first use (a constructor that throws leaves the slot empty, so a later read tries again where Java would throw NoClassDefFoundError; no enum constructor of the corpus throws on its constants' arguments). Before CL72 such a field was pending (CL17) |
| CL73 | V8 | C13b: the runtime's Float/Double.toString is `javaFloatingString(F)`, apart from `javaString`, a template naming flint:serde through `imported!`; a throwable's constructor or non-virtual member that calls it (`AssertionError(float)`, `AssertionError(double)`) is a `()`-template, so only a caller that uses it instantiates the conversion. DUB compiles a package whole, so an ordinary member instantiated it in java-throwables' own module, which then needed flint:serde to build and link. `tools/compile_library.py closure --out TREE MODULE...` follows import declarations, `imported!` outside templates, and calls from non-template code to a template that imports lazily (by name) |
| CL74 | V13 | a Java enum's constructors are compiled: each takes javac's synthetic name and ordinal first (`this(string enumName_, int enumOrdinal_, ...)`), as javac's Lower gives them, and passes them to `Enum`'s `(String, int)` constructor through its implicit `super(...)` or to the constructor its `this(...)` delegates to; javac's mandated default constructor becomes an ordinary one; each constant's `new E(args)` passes its own name and ordinal. A constant with a class body (javac's anonymous `E$1`) stays as written (the tree refuses anonymous classes there). The constants are then built by the build-time snapshot, B45's lazy getter or CL75's initializer. CL53's `valueOf(String)` is a `switch` on the constants' names: an enum may declare a field `name` that hides `Enum.name()`. Until CL74 every enum constructor was the R15 stub, so no constant was declared (184 bodies waited on CL17) |
| CL75 | V16 | run-time class initialization (JLS 12.4): a class whose statics neither the snapshot nor B45 holds gets Java's `<clinit>`, its static field initializers and static blocks in source order, as `private static void clinit_()`, lowered like any body. Its run-time statics (B45's pending finals, its mutable statics, and B45's lazy statics of the same class, so the initializers run in order) are fields of one statics object per class, process-wide in a `shared ProcessSlot`, each read and written through `static ref T NAME() @property`. The accessor runs the runtime's `classinit` protocol once: one thread initializes and the others wait (`ClassInit.enter`, a process-wide `ParkLock` held only around state changes), the initializing thread's own reads during `clinit_` see the statics as they are (step 3: recursion and cycles end as Java's do), the nearest compiled superclass with an initializer runs first (step 7), an exception becomes `ExceptionInInitializerError` (a compiled `Error` as it is) and every later use throws `NoClassDefFoundError("Could not initialize class C")` (step 5). The trigger is the first read or write of a run-time static of the class or a subclass's initialization, where Java's also counts `new C` and static calls: a static block that writes another class's static is refused, so what the initializer does is only observable through its class's statics; an initializer that throws does so at that first read. Readers aren't `pure` or `@nogc`, and are `nothrow` only when `clinit_` is. A refused `clinit_` puts its statics back to pending (B45's lazy ones back to their getters) and stubs their readers, repeated with CL17 until nothing changes. Not taken: a generic class or a member of one (D gives each instance its own statics), a language type or throwable, an interface, a class with build-time (snapshot) statics. The census counts `clinit_` apart (`classInit`), not as a body |
| CL76 | V7 | B50/B49: a capture's Java name and type are its declaration in the enclosing function, never a parameter of a lambda's or local class's class already lowered into the body (whose constructor numbers its own parameters L0, L1, ...): TemporalAdjusters' `dayOfWeekInMonth` printed its second lambda's capture `ordinal` as the first lambda's `dowValue`, a duplicate field and, with distinct types, a silent miscompile |
| CL77 | V14 | M6, the constants pass's second round in library mode: a static final primitive or String whose initializer javac didn't fold because it calls a native (Math's `negativeZeroFloatBits = Float.floatToRawIntBits(-0.0f)`, `negativeZeroDoubleBits`) is lowered again with the library's call facts; when it reads only literals and javac constants and calls only bindings of a module D's compile-time evaluation runs (`flint.engine.aot.floatbits`), it is a manifest constant (`enum`), so its readers (Math.max/min on float and double) keep `pure nothrow @nogc`. It runs before CL75 |
| CL78 | V16 | build-time initialization of Java enums (G4/G5/G8): an enum's own constant is walked as the object it is, Enum's `hash`, `name` and `ordinal` first, then its fields (the driver's `checkObject`/`selfRoot`, the simulator's `simWalk.self`); every other reference still names it (`e:`), and V16's sharing walk enters a constant only from its own static. The snapshot constructor passes Enum's three fields to `Enum`'s (`java.lang.Enum` is no longer a root class; a corpus without it, a golden case, gets them from Temurin's order). An enum constant gets its D name (`pendingNames`), so the constants are S2 roots of their module's holder. A graph that holds a constant of its own module names the constant's object by its CTFE builder's local (always a local: one object however many graphs name it) and is refused unless that constant is a root there too; one of another module's is refused (CTFE can't read another module's static). An alias root's getter is kept only when its target is static data (`settleAliases`): a getter returning a B45 or CL75 static would allocate and throw. Golden case `enums` (`TestEmittedEnumFormsCompile` runs the forms on DMD and LDC) |
| CL79 | V11 | in library mode `new float[n]`, `new double[n]` and `new char[n]` are `zeroed(new T[checkSize(n)])`: D's float, double and wchar start as NaN and U+FFFF, Java's as zero; `zeroed` is the tree's arrays runtime. Every type's helper imports are mapped to the tree's runtime before printing (`runtimeImports`): a default method's body imports its own names (CL14i) and had imported flint:java's `checkSize`, which throws the hand NegativeArraySizeException |
| CL80 | V3 | in library mode an integral constant expression (literals and operators) that Java widens to float or double is printed with an explicit cast: D converts one implicitly only when its value is exact, and otherwise resolves the call to another overload. Hashtable's `Math.min(initialCapacity * loadFactor, MAX_ARRAY_SIZE + 1)` took `min(double, double)`, so its threshold was 2147483640 where Java's float arithmetic gives 2147483647 (found by the oracle once Math's float `min` compiled, CL77) |
| CL81 | V4 | the compiled throwables over druntime's extend the runtime's `JavaThrowable` (in `throwables`, over `names`' `JavaNamed`, both classes): Java's Throwable members are its ordinary virtuals, not an interface every class implements (the `ThrowableMembers` interface cost a 72-byte interface vtable in each exception class, 5–9 KB in the apps; `ThrowableMembers` stays an alias for hand code). Its fields are Java's cause (null while none was given, the object itself for a given null, Java's `cause = this` inverted) and a suppressed list made by the first `addSuppressed`, so an object is druntime's Exception plus two references. Its `getMessage` and `getLocalizedMessage` are `nothrow` and `getCause` `pure nothrow`, library.json's attributes for their intrinsics: the strongest every override in the corpus meets (`const` would need const-correct bodies; `@nogc` and `pure` on getMessage are blocked by bodies that concatenate, read a static or call a virtual member). Every override is held to them. One whose body may throw keeps Java's results through the nothrow bridge: its body runs in a `try` whose `catch (Exception e)` throws the runtime's `JavaNothrowEscape(e)`, a D Error carrying the exception (the one deviation: Java code catching a RuntimeException from getMessage doesn't catch it). One that can't meet another attribute is refused (pending, so the root's member answers), and a body javac resolved to it becomes a stub. Any other carries the root's attributes and `override`. The census lists both (`rootOverrides`: `bridged`, `refused`, with the attributes each misses) |
| CL82 | V13 | in library mode a throwable's no-argument constructor is plain and out of line: `pragma(inline, false) this() <attrs> { this(size_t.max, null); }` beside R8's protected `(line, file)` constructor, where C3 had a template taking the caller's `__FILE__` and `__LINE__`, so `throw new X()` passed a file and a line at every site (17 bytes each). `size_t.max` fits no other two-argument overload's integral parameter (ArrayIndexOutOfBoundsException's `(int index)` took a literal 0). Java has no file or line; a compiled throwable's `toString` is Java's. With CL81's smaller object, `throw new IllegalStateException()` is 105 bytes at LDC -O3, the hand port's 104 (it was 143) |
| CL83 | V14 | build-time initialization (G4) holds String as the compiled tree does, as a value (D's string, R14; the runtime's intrinsics): init-policy.json's `values` lists String's value members (`toCharArray`, `length`, `charAt`, `isEmpty`, `equals`, `hashCode`), whose only effect is their result and which initialize no class, so the effects walk doesn't follow Java's implementation into StringUTF16 (a native `isBigEndian`) and Preconditions. The simulator answers `toCharArray` (a new char array of the units). CharacterData00, 01, 02, 03 and 0E (`static final char[] X = ("...").toCharArray()`, their `A` built from `A_DATA.toCharArray()` in a static block) and DigitList become build classes: their tables are S1 `static immutable` data (CharacterData00's `charMap`, 8 KB, stays S3 over the 4 KB budget). Golden case `values` |
| CL84 | V11 | in library mode `throw` of a call's result, a field, a cast, a conditional, a parameter or a local other than a catch clause's variable, of a class type (a factory's exception, Pattern's `throw error(...)`, CertStore#handleException's `throw e` of its parameter) is D's `throw javaRequireNonNull(x)`: Java's `throw null` is a NullPointerException, which the tree's runtime nullcheck throws (D's `throw null` dereferences it). A type variable's value (Optional's `orElseThrow(Supplier<X>)`) stays refused |
| CL85 | V1 | java.lang.String's members are runtime intrinsics over Java's view of a D string, its UTF-16 code units (R14): library.json's rows on the runtime's new `stringmembers` module (indexOf and lastIndexOf of a char or a String, with and without fromIndex; substring; startsWith, endsWith, contains of a String; trim; toCharArray; getChars; codePointAt, codePointBefore; compareTo; hashCode; concat; replace of a char; regionMatches), OpenJDK 21's results and Preconditions' StringIndexOutOfBoundsException messages (`Range [b, e) out of bounds for length n`). An ASCII string's UTF-16 index is its byte index, so those take no conversion; a substring that cuts a surrogate pair holds U+FFFD (R14); a null String is empty (R26). The module is apart from `strings`, which flint:java-throwables holds, so only a caller reads it. A String member on an operand that isn't a variable (a literal, a concatenation, a call's result, an element, another object's field, any of them parenthesized) is the runtime call over it: D evaluates a call's arguments left to right, so the receiver comes before the arguments as in Java; a literal's `toCharArray()` is its exact UTF-16 units as an array literal, lone surrogates included. toUpperCase, toLowerCase and equalsIgnoreCase wait for Unicode case data (jdk-port rule 4) |
| CL86 | V9 | in library mode an instance field of another compiled class's object (`node.next`, `mc.precision`, `val.mag`) is read through its D storage, B26's form (nulls places Java's NullPointerException check): a plain field or R24's private storage, never static, atomic or pending, that D lets the reader's module see (a private or protected field from its own module, which is Java's top-level type; a package field from its D package; a public one from anywhere). A write (`pred.next = newNode`) compiles when it is a whole statement whose value has no effect and can't throw (literals, locals, this object's fields, operators other than division, primitive conversions): Java's NullPointerException for a null object comes after the value, which then can't be observed, so order's check before the statement is Java's; any other write, and a compound one, stays refused (`assignment target`) |
| CL87 | V10 | in library mode a `for` with several initializers is D's: Java's `for (int i = 0, n = a.length; ...)` is one D declaration of the variables (one D type; D initializes them in order, as Java does), and `for (i = 0, j = n; ...)` a comma expression, which D evaluates left to right |
| CL88 | V11 | in library mode a simple array store that is a whole statement and whose value has an effect (`a[j++] = data[i++]`, `buf[n] = read()`) is the runtime's `javaStore(array, index, value)` (new `arraystore` module): D evaluates a call's arguments left to right, so the array, the index and the value are evaluated in Java's order and the index is checked after them (JLS 15.26.1), where `a[checkIndex(i, a.length)] = v` would check before the value in D's order. A compound store with such a value stays refused (Java reads the element before the value) |
| CL89 | V10 | B9 in library mode also takes an in-expression assignment or `++`/`--` of a field of this object (`buf[count++] = b` with a field `count`) when the field is named once in the statement's expression and the expression makes no call, constructor call, lambda or object string conversion (any of which could read the field): no operand can observe Java's order against D's. A local keeps B9's rule (named once), calls or not |
| CL90 | V7 | Q14: a class the tree doesn't name (a hand-written class, a hand subclass of a compiled one, C14) gets Java's `getClass().getName()` from its D name by R1 backwards, in the runtime's `names` (`javaClassName`): D's `object.Throwable`/`Exception`/`Error`/`Object` are java.lang's; under the tree's prefix the rest is the JDK's package; under `flint.` the root is the upstream's (library.json `javaRoots`, the one table: `flint.web` is `org.springframework.web`, `flint.jackson` `com.fasterxml.jackson`, `flint.java` `java`; Flint's own runtime, `flint.engine`, `flint.os`..., keeps its D name); the module that holds one type is dropped, a nested class follows its outer class after `$`, a keyword's `_` goes. flint.java.lang's `javaClassNameFor` (Q14's framework derivation) forwards to it, so a hand Spring exception's own `toString` and the error attributes print one name |
| CL91 | V11 | in library mode an argument of a parameterized type passed to a parameter whose Java type has an unbounded wildcard (`Iterator<?>`, spelled `Iterator!Object_`) is refused unless every type argument is a wildcard or Object: D's template instances are invariant (AbstractCollection#toArray's `finishToArray(r, it)` with an `Iterator!E`, reached once CL88 compiled the body). A bounded wildcard (`? extends E`, `? super E`) is spelled with its bound, which the argument's instance meets |
| CL92 | V9 | a member D declares `package` is refused from another D package: Java's package access spans one package, but a cut-over class (C7) lives under `flint.java.*` while the rest of its Java package stays under the tree's prefix (Integer's `throw NumberFormatException.forInputString(s, radix)`, reached once CL84 compiled the throw) |
| CL93 | V11 | in library mode a conditional whose arms are two different non-generic classes (`fair ? new FairSync() : new NonfairSync()`) casts each arm to javac's result type (a supertype of both): D's `?:` finds no common type for two siblings |
| CL94 | V13 | a throwable constructor without R8's file and line (CL6, CL40: its parameters would make another constructor's ambiguous) records no position, as CL82's no-argument constructor doesn't: its `super(...)` passes `null` and `size_t.max`, not its own module's `__FILE__` and `__LINE__`, which disagreed with the sibling taking the caller's position (HttpRetryException's `(String, int)` beside `(String, int, String)`, cutover 4) |
| CL95 | V7 | in library mode a field takes the `_` when a supertype in the corpus declares a method of its name, as when its own type does (ByteBuffer's `isReadOnly` field beside Buffer's `isReadOnly()`: D's field hid the inherited function), and CL41 counts an inherited function of a body helper's name (HeapByteBuffer's `checkIndex(i)` is Buffer's, which the body's `checkIndex` import hid). Both surfaced with M7's java.nio sources. Amended (round 11): a non-private field also takes the `_` when a subclass in the corpus declares an instance method of its name, which D's lookup finds in the subclass first (ConcurrentHashMap.Traverser's `next` beside KeyIterator#next(), declared once CL97 declared `Node<K,V> next`) |
| CL96 | V1 | M5 for static natives: a pending method keeps its Java modifiers (`Refused.mods`, FIR minor 8; a pending field keeps none), so `DeclFacts.Callee` sees that a class's own pending member is static and takes its engine binding (CRC32's and Adler32's `update(int)` call their own `update(int,int)`, bound to flint:engine-codec; Double's and Float's bit conversions). Before it, `Refused` carried no modifiers and the M5 branch never fired for a binding with a template. An own pending instance member still takes only a binding that names its receiver (`$0`) |
| CL97 | V11 | the coordinator's decision on templated storage (round 11): in library mode an instance field of a generic class whose type is one of its own type variables (`E item`) is declared at the variable's erasure, as javac erases it (`Object_`, or the bound's class; field fact `compile-library.erased`), not as D template storage. A read is the runtime's `javaCast!(T)(field, "<erasure>")` back to the variable's instance, or to the context's type (`node.item` read as an Integer), which is the value itself when the instance is the erasure (casts' `static if (is(S : T))`, so the erased instance does no dynamic cast and stays `nothrow`); a read the context converts to Object is the storage itself; a write converts its value to the erasure (CL55's dynamic cast of a type variable); `++`/`--` or a compound assignment of one is refused. A parameterized class type over the variables (`Node<E> next`, `Node<K,V>[] table`) is declared as written: a class reference, or an array of them, whose storage is one pointer whatever the instance. Kept refused: an array of a type variable (`E[] a`), a volatile field (flint:conc's slot is typed), an R24 accessor's storage, a variable whose bound erases to a generic class (`T extends Comparable<? super T>`, a raw type) |
| CL98 | V11 | in library mode an argument to a member template's own type variable whose type is a subclass of javac's inferred type argument is cast up to it, so D's deduction instantiates what javac inferred: `Collections.singleton(new SimpleImmutableEntry<>(k, v))` returning `Set<Map.Entry<K,V>>` (Collections.SingletonMap#entrySet, compiled once CL97 declared `k` and `v`). A static upcast, no run-time check |
| CL99 | V11 | in library mode `new T[a][b]` and `new T[n][]` are D's `new T[][](checkSize(a), checkSize(b))`, every dimension allocated as Java's and the rest null. Java evaluates every dimension before it checks any (JLS 15.10.2), D checks each as it is evaluated, so a dimension after the first must be quiet (literals, locals and statics under operators other than `/` and `%`); a float, double or char array allocated to its last dimension stays refused (D's start values; `zeroed` is one-dimensional). An element of an array of arrays (`tables[k][i]`, its inner index without effect) is read and stored as any element, and its length read (`tables[0].length`). CRC32C's class initializer (`byteTables = new int[8][256]`, `[[I` storage) compiles, so `update(int)` does |
| CL100 | V1 | a binding form for formatter fields: library.json's Preconditions intrinsics (`checkIndex`, `checkFromToIndex`, `checkFromIndexSize`, on int and long) carry `formatters`, the static fields their last argument may be (`AIOOBE_FORMATTER`, `SIOOBE_FORMATTER`, `IOOBE_FORMATTER`) or null. The calls pass drops that argument and calls the runtime's new `preconditions` module with the field's template argument (`javaCheckFromIndexSize!"AIOOBE"(off, len, b.length)`), which throws that exception class with outOfBoundsMessage's text; the field read itself never lowers, so no BiFunction object is made. Any other formatter keeps the field's refusal. CRC32, Adler32 and CRC32C's `update(byte[],int,int)` compile (11 stubs on main), CRC32C's onto engines-8's `crc32cUpdateBytes` |
| CL101 | V1 | M3 for java.nio (cutover-5): library.json's engine type `java.lang.foreign.MemorySegment` is the runtime's new `segments.MemorySegment`, a class nothing makes, so Buffer's `segment` is declared and is null in every buffer the library makes, as a Java heap buffer's is (only java.lang.foreign's `MemorySegment.asByteBuffer()`, outside the library, gives a buffer a segment). Buffer's `SCOPED_MEMORY_ACCESS` and the heap buffers' `ARRAY_BASE_OFFSET` (Unsafe's `arrayBaseOffset`) are the next roots, left for an engine (round 11's report) |
| B30 (library) | V9 | a class writes a compiled supertype's field it names unqualified, as Java does (GZIPOutputStream's `usesDefaultDeflater`), when the field is a plain D field: not final, static, atomic (B46) or another type's spelling; the pre-IR translator and a hand-written supertype keep R24's refusal |

  The IR's library-mode argument check (`ir/calls.go`, `libMode`) also refuses an array, `null` or a string where
  R23's Any or a class is expected.
- **Findings** (`findings.json`, `flint.findings/1`): every finding with its CL rule, V-rule, element, type and D
  module, by rule and by V-rule. `compile-library --validate off` turns the refusing rules off (the corrections stay).
- **The surprises metric** (`tools/compile_library.py surprises --out TREE [--unvalidated TREE2]`,
  `flint.surprises/1`): every D error of the validated tree is a surprise; each error of a `--validate off` tree is
  predicted when a finding names the member it falls in (the body markers), or a finding of its module has a V-rule
  whose `predicts` patterns match the message, or it is a cascade (an instance failing elsewhere, `cascades`) of a
  module whose own errors are predicted. The command exits 1 while any surprise remains. `build` writes every error
  to `build-errors.json` (`flint.compile-library-errors/1`).
### 1.20 Landing the IR's bodies and decision 4, as built in B11a (`tools/porter/internal/porter`: `irbodies.go`, `oracle.go`, `gate_skeletons.go`, `cli.go`; `ir`: `members.go`, `declfacts.go`, `calls.go`, `attrs.go`)

B11's first step puts the IR's verified bodies into the committed regions; `Porter.Emit` stays the emit path, with the
IR adopting where the translator refuses. Where it differs from 1.10 and 1.11, this section is normative.

**Adoption is gated** (`--ir-adopt`, which needs `--oracle` and `--jtree DIR --typed`; with `--pipeline` too).
- A body only the IR lowers (with the IR's declaration facts, `compareDecls`) is written in the translator's place.
  It lands only when its Temurin replay passes on DMD and LDC. A body the translator writes is unchanged: the identity
  check (1.10) keeps the IR's text equal to it.
- An adopted body the oracle can't check (noOracle) is refused, so the translator's refusal stands, unless its reason
  starts with one of `api/compiler/oracle.json`'s `adoption.noOracleReasons`, which is empty. A replay that disagrees
  refuses it as any body; neither is adopted again in the run.
- **The porter gate regenerates the same way.** It loads the corpus from the same digest (`jtree_corpus.py
  --cached`, the gate's `--jtree`) once, at the first body it needs. A committed region's translated body that the
  translator refuses is lowered through the FIR passes with the IR's declaration facts for the file's batch, and
  adopted only when the region carries its committed `port:oracle` replay (or its static noOracle reason is in the
  allowlist). An IR-only body without its replay doesn't regenerate, so the region fails the gate. Files without such
  a body never load the corpus.
- Landing runs over type selectors (`--pipeline --emit <type>...`): a package selector also lands the package's
  new types and the new oracle replays of unrelated hand bodies, and java-security's still stops on three hand bodies
  Temurin disagrees with (oracle-coverage.md). Caps follow the pipeline's audit.

**Volatile (coordinator decision 4, B46).**
- `members` gives a volatile instance field flint:conc storage: `shared ProcessWord` (an integral or a boolean) or
  `shared ProcessSlot!(T)` (a class or interface reference), with Java's default value. It refuses a public or
  protected one, a `float` or `double`, an `Object`, `String` or array, and an initializer other than the default's
  literal. The emitter declares the field the same way and imports the storage.
- `calls` lowers a read to the sequentially consistent load (`spi.getVolatile()`, `readOnly.get() != 0`,
  `cast(int) state.get()`, `count.get()`) and an assignment statement to the store (`spi.setVolatile(s);`,
  `readOnly.set(true);`). A compound assignment, `++`/`--` and an assignment used as a value are refused. `attrs`
  drops `pure` from any body holding a B46 access. A field reached through B48's enclosing instance takes the
  enclosing class's facts, so `this.outer.readOnly` is lowered the same way (`this.outer.readOnly.get() != 0`). The body translator refuses these bodies, and an accessor over such a field is a body, not R24's.
- **`ir.AtomicSlots` is off:** a reference's ProcessSlot costs its leaf 6 to 10 DMD template instances (KeyFactory 53
  to 63, KeyGenerator 53 to 59, SecretKeyFactory 51 to 57, each above the +10 % stop), and its instance lands in the
  package's first object. Until the coordinator decides the cap, a volatile reference keeps main's handling: `members`
  declares its ProcessSlot for the comparison, the emitter writes a plain field, and its accesses wait (`B4: volatile
  field`). `ProcessWord` is no template, and the primitives land (PermissionCollection.readOnly).
- Golden case `volatile`; `TestAtomicSlotsLowering` lowers it with `AtomicSlots` on.
### 1.21 VarHandle and Unsafe accessors on flint:conc storage, R29 and B47 (`ir/handles.go`, `constants.go`, `calls.go`, `load_body.go`; `porter/bindings.go`, `irbodies.go`)

Section 1.15 is coordinator/ir-bodies-land's (decision 4's reads and writes, B46). Coordinator decision 4 gives a
volatile field flint:conc storage; OpenJDK's concurrent classes reach those fields through handles, and this is the
rule for them (O8's first rows).

- **R29 (`constants`).** A static final field whose initializer makes a handle has storage `handle`: no declaration,
  no row, rule R29 on the field, its spec from `HandleOf`: `unsafe` (`Unsafe.getUnsafe()`), `offset C.f`
  (`U.objectFieldOffset(C.class, "f")`), `field C.f` / `static C.f` (`findVarHandle` / `findStaticVarHandle` on
  `MethodHandles.lookup()`), `array T` (`arrayElementVarHandle(T[].class)`). A VarHandle a static block assigns once
  from `MethodHandles.lookup()` takes that value as its initializer (`handleInits`; the block's local becomes the
  `lookup()` call). The body passes don't lower a handle's initializer; the printer and the superset check skip it;
  the declaration golden lists it (`handle C#F: spec`). The static block itself still lowers as a body (and refuses
  at its `lookup()`).
- **B47 (`calls`).** `handleScan` marks a member's handle reads and those a call on a handle takes (its receiver and
  its handle arguments); any other read of a handle is refused (`handle as a value`). A call on a handle asks the facts
  for its callee as any call does; the porter's bridge reads the engine binding row:
  - a row with `"on"` (`AtomicFact`: the ProcessWord member, the `int` field's when it differs, the ProcessSlot member,
    which argument is the handle and which the object, and the value arguments) becomes `DCall` on a `GetField` of
    the named field's storage: `state.compareAndSet(e, n)`. The field must be the batch's, volatile, with decision 4's
    storage (`DeclFacts.AtomicField`); the object `this` of the field's class or a local of it (B26's null check). A
    ProcessWord result that is a long becomes the field's Java type as decision 4's reads do (`Conv narrow`; `!= 0`
    for a boolean). Attributes: `nothrow @nogc`, not `pure` (shared storage).
  - any other Unsafe row (`park`, `unpark`) stays B12's binding with `U` dropped, as the translator writes it; its row says `"receiver": "ignore"`,
    so the translator's callee keeps javac's instance dispatch too (the jtree cross-check's two "static"
    disagreements in AbstractQueuedSynchronizer and AbstractQueuedLongSynchronizer).
- **Signature-polymorphic calls (`load`).** A VarHandle access mode (or `MethodHandle.invoke`/`invokeExact`) is
  invoked with its arguments' own types (JLS 15.12.3): the load pass drops the box conversions the plugin records
  against `Object...`, and the call isn't varargs.
- **Refused, with the reason:** a field that isn't volatile (plain storage), an array element VarHandle (its elements
  would need flint:conc storage: a retyping of the array, and `:java`, which holds the atomic arrays, has no DUB
  dependency on flint:conc), a static field's handle, fences (`loadFence`, `storeStoreFence`), `compareAndExchange` on
  a word, `getAndAdd` of a byte, short, char or boolean, a result used as another type (`(Node) U.getAndSetReference`).
- **The translator** refuses every `"on"` row (`Waits`): only the IR lowers them, as B46's accesses.

**Golden:** `testdata/ir/cases/decl-handles` (Gate: Unsafe offsets on int, long and reference fields, a nested class
through its outer class's U, park; Slot: VarHandles from a static block, a boolean, a local object; one refusal per
form). Whole-JDK result: `coordination/notes/engine-reports/unsafe-varhandle.md`.

### 1.22 Cutover: a compiled package replaces a hand package (ADR-038 rule 6; `tools/jdk_cutover.py`, `policy/compiled-packages.json`)

A hand JDK package cuts over when the compiler's modules for its Java types can take its place: the hand sources are
deleted and the compiled ones take their names, in one landing. Coordinator decisions of 2026-12-04 (coordination
`notes/engine-reports/cutover-1.md`, which also holds the readiness ranking): the namespace stays `flint.java.*` (Q1),
budgets re-baseline once per package at cutover (Q3), the compiler writes the doc comments (Q6), and the train checks
regeneration (Q5). Cutover 1, flint:java-concurrent (`Callable`, `TimeoutException`), lands on C7.

- **Where the sources live.** In the hand package's own directory, `framework/<package>/source/`, at the compiled
  tree's paths, byte for byte the `compile-library` output (O4 on, build-time initialization on: the census's options).
  Nothing else is under `source/`. The package keeps its DUB name, its policy entry, its `bench/`, `closure/`,
  `closure.json`, `leaf-budgets.json` and `tests/`: tests, probes and benches are not library code. The
  `compile-library` tree under `.flint/compile-lib` stays the parallel tree for everything not cut over.
- **Module names (Q1, C7).** Public import paths stay stable (AGENTS.md). The compiler's prefix map, driven by
  `policy/compiled-packages.json`, emits a listed type's module under the hand module's name
  (`flint.java.util.concurrent.callable`); the types not cut over keep the parallel prefix `flint.jdk`. Users change
  no imports, and the package's `module`/`also` in `policy/framework.json`, its closure probes and its leaf budgets
  keep their keys.
- **How it is declared.**
  - `policy/compiled-packages.json` (`flint.compiled-packages/1`) lists, per cut-over package, the Java top-level
    types it holds. That list is the only hand-written input: the files follow from it. One package says
    `"runtime": true` (flint:java-throwables, cutover 2): it also holds every module of the compiler's generated
    runtime (`flint.java.internal.compiled.*` once the policy lists types; C6/item 6) that a listed type reaches,
    so every later package depends on it.
  - `policy/framework.json` keeps the package's entry; its `licence` is `GPL-2.0-only WITH Classpath-exception-2.0`
    (OpenJDK code, with LICENSE and NOTICE), and its `dependencies` are what the compiled modules import (the
    structural gate checks them). `policy/packages.json`, the 37 engine packages, is unchanged: a compiled JDK package
    is a framework module (ADR-030).
  - `dub.sdl` keeps the package's name and configurations; only `license` and `description` change. DUB users keep
    their dependency, so locks change only when the compiled closure adds one (`flint lock` each project, then
    `tools/check_locks.py`).
  - The mapping rows (`api/framework/mapping.json`) of the cut-over elements record how each is compiled and every
    difference from Java (regenerate `docs/spring/java-differences.md` with `tools/api_differences.py --write`).
- **Region tags (C6).** The whole-library compile's regions carry `// port:generated compile-library/1 ...`, emit
  mode's `port-skeleton/1`. The porter gate (C4, `porter/gate_compiled.go`) leaves every region of a package listed
  in `policy/compiled-packages.json` to `jdk_cutover.py check`, drops the listed types from its hand-reproduction
  corpus, and fails a `port-skeleton` region inside a compiled package or a `compile-library` region outside one. Its
  digest check still reads every region (the library printer digests the final text, C12). Dropping a type from the corpus leaves its rows in
  `api/porter-baseline.json` (divergences, skeleton divergences) stale, which the gate reports as "fewer than
  listed": the cutover landing removes them with `gates.py --gate porter --write-baseline`.
- **When a package can cut over.**
  - Every member its users call is compiled and oracle-verified on DMD and LDC, or has a listed reason (a declared
    noOracle reason, an R26 deviation, a declaration without a body).
  - Its size stays within the package's and leaves' caps; the re-baseline at cutover is one measured commit, hand
    → compiled, with `Budget-Raise-Approved: api-growth-rule` (Q3); after that the caps only shrink.
  - **Its compiled import closure is its own:** every compiled module its modules import is in the package or in a
    cut-over package it depends on (`jdk_cutover.py` refuses any other closure). A compiled class extends compiled
    bases (`Object_`, the compiled `IOException`, `RuntimeException`), which are not the hand world's, so a hand
    user's `catch (IOException)` would miss a compiled subclass. Hence the next cutover is the compiled Throwable
    family (Q2).
  - An import cycle never spans two packages; the DUB package boundary follows the hand package where the compiled
    modules are acyclic across it (Q7).
- **How regeneration is checked.** `tools/jdk_cutover.py check` emits the whole library into a scratch tree from the
  whole-library jtree corpus (`.flint/compile-lib/jtree-full`; `--tree DIR` reuses an emitted tree) and compares
  every listed module with the committed file. A file that differs, is missing or isn't the output of a listed type
  fails, as does a type the compiler refuses or two packages claim, or a closure that leaves the compiled packages
  (exit 1). A missing input is an error, exit 2. `write --tree DIR` copies the output in, so a compiler, table or
  upstream change that alters a cut-over module lands with its regenerated files (and their tests, sizes and oracle
  verdicts). The merge train's local porter gate (`tools/merge_train.py` LocalPorterGate) runs the check beside the
  porter gate once a package is listed, reading the corpus from `~/.flint/cache/compile-lib/jtree-full`; red is red,
  exit 2 is "could not run". Tests: `tools/test_jdk_cutover.py`, `tools/test_merge_train_local_gate.py`,
  `porter/gate_compiled_test.go`.

## 2. Rule inventory

### 2.1 The passes, in order

Declarations go through stage J. Each pass lists what it applies.

| # | Pass | Applies | Tables |
|---|---|---|---|
| L0 | `load` | jtree → FIR J (section 1.3) | — |
| L1 | `world` | rows, `Classifier`, R1 prediction (`Universe.Predicted`), D facts of hand D, bindings | mapping, plans, manifests, D facts |
| L2 | `select` | the D kind per type: R3 D-3, R11 and R16 records, R15/R18/R20 enums, R25, R2 UDA, R1 static-only, R22 split | plans |
| L3 | `place` | module and names: R1, jdk-port rules 1 and 2, R13, R19, R22 `_runtime`, leaf imports | areas, identifiers |
| L4 | `types` | the Java → D type map: R4, R5, R8, R10, R14, R23, R26, R27 references | type map |
| L5 | `members` | declaration shapes: R3, R6, R7, R8, R11, R12, R17, R21, R24, R26 base signatures, R27 generic members, annotations, field defaults, overload aliases, `port:hand` merge | annotations, java-object, plans |
| L6 | `constants` | B33, from javac's constant values; R17 | — |

Bodies then go through these passes, from stage J to stage L:

| # | Pass | Applies |
|---|---|---|
| L7 | `desugar` | new forms: for-each, labelled jumps, try-with-resources, multi-catch, string and enum switch, lambdas and method references (R9), local and anonymous classes (R13), static initializers. B16 drops `assert`. |
| L8 | `convert` | `Conv` nodes: boxing and unboxing (R5), widening, string conversion (B19), B14 |
| L9 | `operators` | B2, B4, B5, B6, B9, B13, B17, B19, B20, B21, B24, B32 |
| L10 | `calls` | B11, B12 with engine bindings, B18, B23, B26, B30, R28, R7 varargs packing, R8 |
| L11 | `nulls` | R8/B22 `NullCheck` at Java's check points, B25, R26 slice rules |
| L12 | `arrays` | B31 |
| L13 | `control` | B1, B7, B8, B10, B15, B27, B28 |
| L14 | `order` | evaluation-order temporaries (B22, B25 and B29's hoists, generalized) |
| L15 | `attrs` | `pure nothrow @nogc` inference: today's per-class greatest fixpoint |
| L16 | `settle` | batch fixpoint: bodies over pending members drop, `--strip-pending`, R8's "Throwable constructor needs B23", R28 forwarders, final attribute suffixes |
| — | optimizer O1–O12 | stage L → O (section 4) |
| E | `emit` | the existing back end: layout and dfmt, regions and digests, rows, oracle replays, closure probes, leaf budgets (ADR-036) |

**Ordering constraints.**
- The declaration passes L0–L6 run in order. `place` precedes `types`, because types are spelled by module and
  name. `members` precedes the body passes, because bodies need every D signature.
- The body passes run in the order given. Two of them feed back into declarations:
  - `attrs` sets the attribute suffixes;
  - `calls` decides which R28 forwarders exist.

  `settle` applies both, as today's `Derive` does: it appends `accessText` after the members, and puts the
  translated attributes into `deriveMethod`.
- `settle` iterates across the whole batch until nothing changes. This replaces both today's per-class 32-round
  loop (`BodyTranslator.translateBodies`) and most of `Porter.Emit`'s batch passes. Generated D facts come from the
  IR (principle 5), so the only compile left is the final check (`Porter.CompileCheck`).

### 2.2 Declaration rules R1–R28

The "Front end" column says what javac's typed tree retires. "Not in Go" means the rule is applied only by hand
today: `Derive` refuses a Java enum, record or annotation (`"a Java %s"`), and `CheckAnnotations` refuses unknown
annotations.

| Rule | Today (Go file: function) | Becomes | Order | Front end |
|---|---|---|---|---|
| R1 names | `universe.go`: `Universe.Predicted`, `headPart`; `accessors.go`: `IsJDK`, `JDKLeaf`, `NestedRef`, `Scope.Resolve`; `leafimports.go`: `LeafResolver.Resolve`; `newpackages.go`: `AreaOf`, `AreaModule`; `emit.go`: `BatchItems`, `PlaceOf`, `PackageModuleText` | `place` + `areas.json`; package cycles become a plan `module` choice | after `select` | **Retired:** `Scope.Resolve`'s import-based name resolution. Prediction stays, computed from the IR. |
| R2 annotations as UDAs | not in Go; `skeleton.go` `deprecation` handles `@Deprecated` | `select` (kind `uda`) + `members` (elements as fields with javac's defaults) + `annotations.json` | `members` | element values and defaults come from javac as constants |
| R3 interfaces and defaults | `skeleton.go`: `Derive` (D-3 by plan kind), `deriveMethod` (`mixin template Defaults`), `context.defaultsOf` | `members` | needs the D facts of bases (`world`) | **Retired:** `defaultsOf`'s manifest scan for `default`; javac gives the flags |
| R4 `Class<T>` | `accessors.go` `DType` refuses Class ("needs a plan choice") | type-map entry with a per-member plan choice (`ClassRef`/`RuntimeClassRef`); `ClassLit` lowers to `classOf!T`/`runtimeClassOf!T` | `types` | — |
| R5 nullable | `accessors.go` `DType` (`Nullable!string`, boxed, `Optional`, structured plan kinds); `skeleton.go` `nullableDecl` | type map + `annotations.json` (`Nullable` effect) | `types` | type-use annotations exact |
| R6 accessors | `accessors.go`: `AccessorsOf` (`getterRe`, `setterRe` on body text), `DeriveAccessor`; plan `accessors`; `jdkGetter` | `members`: recognized on IR shape (`return this.f;`, `this.f = p;`) | `members` | **Retired:** regular expressions over body text |
| R7 overloads, varargs | `skeleton.go` `parametersOf` refuses varargs; `beans.go` `DeriveConstructor`; `bodies.go` `typeEnv.mapped`; body `translator.choose` refuses varargs calls | `members` (variadic façade over `Any[]`), `calls` (javac's varargs flag, packing) | `members`, then `calls` | **Retired:** overload choice. The D-side `null` test (R7) stays. |
| R8 exceptions, NPE | `accessors.go`: `dThrowables`, `ThrowableChainDeclares`; `beans.go`: `Throwable`, `ConstructorParameters`, `FileLineAt`, `SuperArguments`; `r8null.go`: `r8NullText`, `r8NullOverloads`; body: `requireNonNull`, `nullThrow`, `delegation`; `bodies.go` `translateBodies` (constructor needs B23) | `members` (families, null-cause overload), `nulls` (`NullCheck`), helper `nullcheck` | `members`, then `nulls` | **Retired:** `ThrowableChainDeclares`; javac's `overrides` decides |
| R9 functional interfaces | not in Go: a lambda is an unknown expression and refuses its body | `desugar` (`Lambda`/`MethodRef` → `Delegate`, or an anonymous class) + `members` (delegate overloads) | `desugar` | needs javac's targets and captures (ADR-037 list) |
| R10 collections | `accessors.go` `DType` (`collections`, Map) | type map | `types` | — |
| R11 identity, equality | `skeleton.go`: `javaObject`, `Derive` (`mixin JavaObject`), `deriveMethod`; `bodies.go` `derive` (`equals(Object)` takes D `Object`); `translate.go` `declare` (`other`) | `members` + `java-object.json`; records go to `select` | `members` | — |
| R12 builders | not in Go | `members` (`ref return` setters by plan kind) | `members` | — |
| R13 nested types | main: `Derive` marks every nested type pending. P4 train: `nested.go` `NestItems`, `DeriveTree`, `deriveEnum`, `embedNested`, `mergeNested`, `CommittedNestedDrops`; `Universe.Predicted` | `place` (names, `<Outer><Name>` hoisting, `Alias`) + `members`; anonymous and local classes in `desugar`; plan `nested` | `place` | **Retired:** "inherited member types (JLS 8.5) resolve in emit mode only". javac gives binary names. |
| R14 strings, `char` | `DType` (`char` → `wchar` in `java.*`/`javax.*` only); `literal.go`: `javaString`, `utf8Of`, `charD`; B24 | type map + one literal printer (`operators`) | `types` | — |
| R15 enums with fields | `gate_configprops.go` `cpDeriveEnum` (config properties only); P4 `nested.go` `deriveEnum` (constants-only nested enums) | `select` (the enum decision of R15/R18/R20, including the private-fixed-field allowance) + `members` | `select` | javac gives fields, interfaces and constant bodies |
| R16 sealed and records | not in Go | `select` (a record implementing an interface → final class + `JavaObject`, else struct) + `members` | `select` | `permits` from javac |
| R17 shared generic constants | not in Go (P4: `Spliterator.SIZED` bodies refuse) | `constants` + `members` (`statelessInstance` for fieldless classes, per-instantiation otherwise) | after `members` | — |
| R18 enums with interfaces | not in Go | `select` | `select` | — |
| R19 D keywords | `accessors.go` `DName`, `dKeywords`; **duplicated** in `body/expr.go` `dName`, `dKeywords` | `identifiers.json`, one function | `place` | — |
| R20 enums with methods | not in Go | `select` + `members` (UFCS free functions) | `select` | — |
| R21 return-only type parameters | not in Go (`generics.go` `genericMethod` makes the caller give it) | `members` (bound return + checked `m!T`) | `members` | javac's inferred type arguments at call sites |
| R22 annotation/runtime split | not in Go | `place` (`_runtime` sibling module) | `place` | — |
| R23 `Object` → `Any` | `DType`; body `coerce`, `equality`, `referenceCall`; oracle `dArgs`, `nullOf` | type map + `convert` (`AnyOf`) + `operators` (`AnyIsNull`) | `types` | — |
| R24 final fields | `skeleton.go`: `Derive` (`name_`), `deriveFields`; `accessors.go` `DeriveAccessor`; `bodies.go` `inheritedField` | `members` (`Field.storage = accessor`) | `members` | — |
| R25 library-only interfaces | plan kind `final class`, applied in `Derive` | `select` (the R25 test recorded in the plan) | `select` | — |
| R26 null arrays and strings | `basesig.go`: `describedSignatures`, `baseSignature`; `skeleton.go` `deriveMethod`; `beans.go` `DeriveConstructor`; body: `nullGuard`, `requireNonNull`, `stringCall`, `equality`, `arrayElement`; `bodies.go` `adaptedByOracle` | type map (slices) + `members` (base-signature conformance) + `nulls` (dropped checks recorded on the row) | `types`, `members`, `nulls` | — |
| R27 generics | `generics.go` (all of it: `genericReference`, `wildcardBound`, `resolveIn`, `rawGeneric`, `GenericBaseName`, `templatedStorage`, `genericMethod`, `instantiationProbe`, `probeCulprits`); `Derive`; `Plan.erased`; `emit.go` `baseFacts` | `types` (references, wildcards, raw types) + `members` (templates, member templates, erased storage); generic bodies get a Phase B slice (B7); O4 later | `types`, `members` | **Retired:** `wildcardBound`/`resolveIn` bound lookup and raw-use detection; javac gives declared bounds and flags raw types |
| R28 protected in package | `access.go`: `protectedAccess`, `accessText`; `bodies.go` `record` | `calls` (`Access`) + `settle` (forwarder class) | after `calls` | — |
| R29 VarHandle and Unsafe handles | not in Go (section 1.21) | `constants` (storage `handle`) | after `members` | javac's constant initializers and static blocks |

### 2.3 Body rules B1–B33

All of these live in `tools/porter/internal/body` today, as a recursive translator over tree-sitter nodes
(`translate.go`, `expr.go`). It refuses by panicking with a `*Refusal`, which `Translate` recovers.

| Rule | Today (`body/`: function) | Becomes | Order | Front end |
|---|---|---|---|---|
| B1 return | `translate.go` `statementBody` (`convert` to the return type) | `control` | — | assignment conversion comes from jtree |
| B2 literals | `literal.go`: `integral`, `intD`, `groupDigits`, `floating`, `floatD`, `javaString`, `stringD`, `charD`; `expr.go` `expr`, `unary`. **Second speller:** `porter/beans.go` `LiteralText`, `groupDigits` (declarations; decimal literals only) | one literal printer in `operators`, over javac's constant values | — | **Retired:** text parsing of literals |
| B3 names and fields | `expr.go`: `name`, `fieldRead`, `fieldAccess`, `dotted`; `bodies.go` `typeEnv.Field`, `StaticField`, `TypeName` | `Field`/`Static`/`Local` in `load`; spelling in `calls` | — | **Retired:** name resolution |
| B4 arithmetic | `expr.go` `arithmetic`, `unary`; `types.go` `Promote`, `Unary` | `operators` | after `convert` | **Retired:** promotion (javac's `opType`) |
| B5 comparison, identity | `expr.go` `binary`, `equality` | `operators` (`Is`; `==` on String still refused) | — | — |
| B6 conditional | `expr.go` `ternary`, `narrowConstant` | `operators` | — | **Retired:** JLS 15.25 typing |
| B7 if/else | `translate.go` `statementBody` | `control` | — | — |
| B8 locals | `translate.go` `local`, `declare` | `control` (D shadowing renames instead of refusals) | — | — |
| B9 assignment | `expr.go` `assignment`, `update`; `translate.go` `expressionStatement` | `operators` | after `convert` | **Retired:** compound narrowing deduced from text |
| B10 loops | `translate.go` `statementBody`, `forStatement`, `loop` | `control`; labelled jumps and multiple initializers in `desugar` | — | — |
| B11 throw new | `translate.go` `throw`; `expr.go` `newObject`, `choose` | `calls` | — | **Retired:** constructor choice |
| B12 calls, bindings | `expr.go`: `call`, `args`, `choose`, `invocable`, `arrayWidens`, `boundCall`; `bodies.go` `typeEnv.Methods`, `callee`, `supertypes`; `porter/bindings.go` | `calls`: map javac's method to a row, an engine binding or a helper | — | **Retired:** `choose`, `invocable`, `arrayWidens` (overload resolution) |
| B13 shifts | `expr.go` `shift` | `operators` | — | — |
| B14 primitive casts | `expr.go` `cast`, `assignment`; helper `flint.java.internal.primitives` | `convert` (`d2i`, `d2l` from `helpers.json`) | — | — |
| B15 switch | `translate.go` `switchStatement`, `defaultFirst`, `jumps` | `control`; string, enum and arrow switches in `desugar` | — | — |
| B16 assert | `translate.go` `statementBody` | `desugar` (dropped) | first | — |
| B17 bitwise | `expr.go` `binary`, `unary`, `assignment` | `operators` | — | — |
| B18 requireNonNull | `translate.go` `requireNonNull`, `nullCheck`, `nullGuard` | `nulls` | — | the callee is identified by symbol, not by name |
| B19 string concatenation | `expr.go` `concat`, `equality` | `operators` (`Cat`), with each conversion in `convert`; O6 later | after `convert` | **Retired:** the "operand isn't a String" refusal; javac's string conversion is explicit |
| B20 division | `expr.go` `arithmetic`, `assignment`; helper `division` | `operators` (helpers from `helpers.json`) | — | — |
| B21 String isEmpty/equals | `expr.go` `stringCall`, `charValue` | `calls` (symbol-keyed: `M:java.lang.String.isEmpty()Z`) | — | **Retired:** "on a String variable" text checks |
| B22 call through a reference | `expr.go` `referenceCall`, `nullThrow`; `translate.go` `statement` (the `pre` hoists), `stmtState`, `hoistable` | `nulls` (`NullCheck`) + `order` (temporaries keep Java's order instead of refusing) | `nulls`, then `order` | **Retired:** the "check may not move" refusal. The typed IR always introduces temporaries in Java order. |
| B23 this()/super() | `translate.go` `delegation`, `noEffect`; `bodies.go` `typeEnv.Delegations`; `beans.go` `SuperArguments` | `calls` | — | **Retired:** constructor choice and `SuperCallFits` text matching |
| B24 String.length | `expr.go` `stringCall`; helper `integers.javaLength` | `calls` (symbol-keyed helper) | — | — |
| B25 instanceof | `expr.go` `instanceOf`; `translate.go` `bindingGuard` | `nulls` (`DynCast`, binding `Hoist`); O1 turns a test on a final class into an exact type check | — | **Retired:** binding flow scoping (javac) |
| B26 other.x | `expr.go` `otherField` | `calls` + `nulls` | — | — |
| B27 synchronized | `translate.go`: `Translate` (synchronized methods), `synchronizedStatement`, `monitorBound`, `enterMonitor`; the `java.lang.Object#monitorenter()`/`monitorexit()` binding rows | `control` (`ScopeExit` over the binding calls; `DSynchronized` fallback) | — | — |
| B28 try/catch/finally | `translate.go` `tryStatement` | `control`; multi-catch and resources in `desugar` | — | catch types are symbols |
| B29 chained calls | `expr.go` `chainedCall` | `order` (a general temporary) | `order` | **Retired:** the "must be the first effect" refusal |
| B30 inherited members | `expr.go` `call`, `fieldRead`; `bodies.go` `typeEnv.Methods`, `supertypes`, `inheritedField`, `unlockPass` | `calls` (the owner is javac's symbol owner) | — | **Retired:** walking the supertypes |
| B31 arrays | `expr.go`: `arrayElement`, `newArray`, `arrayLiteral`, `zeroInit`, `referenceCall` (`clone` → `dup`) | `arrays` (`CheckedIndex`, helpers) | — | — |
| B32 slice null | `expr.go` `equality` | `operators` (`SliceIsNull`) | — | — |
| B33 constant expressions | `body/constant.go` `TranslateConstant`, `constantEnv`; `porter/constants.go` `constantInitializers` (fixpoint); `skeleton.go` `deriveFields` | `constants` reads `Field.constant` | `constants` | **Retired:** the fixpoint and the "floating arithmetic refused" rule. javac folds in IEEE double (JLS 15.29), and the D enum is written from the folded value, so precision can no longer drift. |

### 2.4 The other mechanisms

| Mechanism | Today | Becomes | Order |
|---|---|---|---|
| Engine bindings | `porter/bindings.go`: `LoadBindings`, `resolveBinding`, `argument`, `typeEnv.Bound`, `bindingParams`, `bindingOwner`; body `boundCall`; `Callee.Template` | the `bindings` table, schema v2 (section 3); `calls` treats a bound call as a `DCall` to an intrinsic; O8 extends it | `calls` |
| R13 nested types | P4 train `nested.go` (see R13) | `place` + `members` | `place` |
| Overload aliases | P4 train `overloads.go`: `baseChainSignatures`, `declaredParams`, `overloadAliases`, `objectForParams` | `members` emits `Alias` from the base chain's signatures: IR facts for generated bases, world D facts for hand ones | after `members`, within `settle` |
| `port:hand` overlays | P4 train `hand.go`: `HandBlocks`, `memberNamesOf`, `withHand`, `UnmarkedHandMembers`, `carryUnmarked`; `adopt.go` `Gate.Adopt` | `HandBlock` declaration (opaque, I8). `members` drops the Java members it names and the private instance fields beside it. | `load` (read), `members` (shadow), `emit` (verbatim) |
| Plan options | `universe.go` `Plan` (`kind`, `storage`, `accessors`, `methods`; P4 adds `oracleSamples`, `interfaces`, `state`, `nested`); `planattrs.go` `withCtorAttributes`; `tools/port_plan.py --seed/--check` | the plan table, schema v2 (section 3) | `select`, `members` |
| `NO_EFFECT` and inline annotations | `skeleton.go`: `Ignored`, `Inline`, `CheckAnnotations`; body `noEffect` (annotated locals) | `annotations.json` | `members`, `desugar` |
| Field defaults | `skeleton.go` `javaDefault` (`float`, `double` and `char` fields start at 0, as in Java) | `members` (a named rule, porter-plan M5 part 4) | `members` |
| Marker interfaces | `skeleton.go` `markerInterfaces` (`Serializable`, `Cloneable`) | type map (`base: drop`) | `select` |
| `port:body` regions and `--strip-pending` | `emit.go`: `WrittenBodies`, `Placeholders`; `skeleton.go`: `bodyRegion`, `Stripped` | retired in Phase B (B11). A body the compiler can't translate becomes a `port:hand` member with a reason, or a recorded compiler gap. | — |
| `--body-yield --unlock` | `bodies_cli.go`: `BodyYield`, `UnlockRanking`; `bodies.go` `unlockPass` (`Member.Assume`) | an IR query: for each refused body, the missing symbols it needs | after `settle` |
| Oracle | `porter/oracle.go`, `body/oracle.go` | section 5 | after `emit` |

## 3. Data, not code

Each table below moves out of Go into `api/compiler/` (or stays in `api/port-plan/`) with a JSON schema under
`api/compiler/schema/`. `tools/port_plan.py --check` grows a `--tables` mode that validates them all.

**What stays code:** the rules of Java and D themselves. Examples are `body/types.go` `Promote`/`Widens`, the
`compound` operator map, `hoistable` and `objectFinal`. Those are semantics, not policy, and most are retired
anyway once javac types the tree.

| File | Schema | Leaves Go from | Content |
|---|---|---|---|
| `api/compiler/type-map.json` | `flint.compiler.type-map/1` | `accessors.go`: `primitives`, `boxed`, `collections`, the Map/Optional/String/Object/Class branches of `DType`, `dThrowables`, `structured`; `skeleton.go` `markerInterfaces`; `body/types.go` `PrimD`, `AnyName` | Java type → D spelling, rules, import, nullable form, element form, scope restriction |
| `api/compiler/annotations.json` | `flint.compiler.annotations/1` | `skeleton.go` `Ignored` (with its `NO_EFFECT` comments), `Inline`; body `noEffect` | annotation → effect: `ignore` (reason required), `pragma`, `deprecated`, `nullable`, `uda`, `optimizer-fact`; anything absent is refused |
| `api/compiler/identifiers.json` | `flint.compiler.identifiers/1` | `accessors.go` `dKeywords`, `DName`; `body/expr.go` `dKeywords`, `dName` (the duplicate) | D reserved words, `$` → `_`, module-segment rules (`function_`, `templates`) |
| `api/compiler/areas.json` | `flint.compiler.areas/1` | `newpackages.go` `areaNames`, `AreaOf`'s default, `LicenceSibling` | Java package prefix → DUB package, default rule, licence sibling |
| `api/compiler/helpers.json` | `flint.compiler.helpers/1` | names written into `expr.go`/`translate.go` (`flint.java.internal.division`, `.primitives`, `.arrays`, `.integers`, `.nullcheck`) | helper ID → D module, function, attributes, rule (`idiv`, `irem`, `ldiv`, `lrem`, `d2i`, `d2l`, `checkIndex`, `checkSize`, `javaLength`, `throwNullPointerException`) |
| `api/compiler/java-object.json` | `flint.compiler.java-object/1` | `skeleton.go` `javaObject`, `dObject`; `body/expr.go` `objectFinal`, `arraySupertypes` | R11 heads, druntime classes never imported, the final `Object` methods, array supertypes |
| `api/compiler/oracle.json` | `flint.compiler.oracle/1` | `body/oracle.go` `parkReceivers` (`Blocking`), `MaxCases`, `CallTimeoutMillis`; `porter/oracle.go` `vmLimits` | blocking methods **by symbol** (`M:java.util.concurrent.locks.LockSupport.park()V`), case limits, VM-limit exceptions; the sampling and comparison rows (`arrays`, `results`, `interfaces`, `receivers`) |
| `api/compiler/control-flow-exceptions.json` | `flint.compiler.cfe/1` | new (ADR-030 §4, R-11) | exception classes thrown and caught as control flow (O5) |
| `api/compiler/facades.json` | `flint.compiler.facades/1` | new (O4, 4.4) | the hand-written generic façades: the members O4's façade rule made `()`-templates, the ones that stay functions and why, the engine, the cap on the naming cost |
| `api/compiler/rules.json` | `flint.compiler.rules/1` | `body/rules.go`; rule IDs scattered as strings | every R, B and O ID → rulebook anchor, pass, table, golden cases. The Phase B acceptance check reads it: every rule is a pass or a table, and has goldens. |
| `api/port-plan/engine-bindings.json` | `flint.engine-bindings/2` | v1's prose `args` | structured arguments, below |
| `api/port-plan/<upstream>.json` | `flint.port-plan/2` | `universe.go` `Plan`, `jdkGetter` | v1 plus the optimizer options, below |

**The type map.** Each row describes one Java type:

```json
{"java": "java.lang.String", "d": "string", "nullable": {"d": "Nullable!string", "rules": ["R5"]},
 "element": {"d": "string"}, "rules": [], "imports": []}
{"java": "java.lang.Integer", "d": "Nullable!int", "rules": ["R5"], "element": {"d": "int", "rules": []},
 "imports": [["Nullable", "std.typecons"]]}
{"java": "java.util.List", "arity": 1, "d": "List!($1)", "imports": [["List", "flint.java.util"]]}
{"java": "char", "d": "wchar", "rules": ["R14"], "scope": ["java.", "javax."], "outside": "refuse"}
{"java": "java.lang.Class", "plan": ["ClassRef", "RuntimeClassRef"], "rules": ["R4"]}
{"java": "java.io.Serializable", "base": "drop"}
```

**Engine bindings v2.** v1 has 76 rows. 20 of them carry prose `"args"`, which `resolveBinding` refuses, so today
they only document the engine call. v2 makes the arguments structured:

```json
"java.io.FileInputStream#available0()": {
  "d": "flint.os.file.fileAvailable", "module": "flint.os.file",
  "args": [{"field": "fd"}],
  "result": {"clamp": [0, 2147483647]},
  "throws": [{"java": "java.io.IOException", "when": "failed", "message": {"call": "fileErrorText", "args": ["error"]}},
             {"java": "java.io.IOException", "when": "closed", "before": true, "message": "Stream Closed"}],
  "receiver": "ignore", "attrs": [], "note": "..."
}
```

An argument item is one of:
- `"$N"`;
- a literal;
- `{"cast": T, "of": item}`;
- `{"call": name, "args": [...]}`;
- `{"field": name}`, a field of the receiver.

A row whose v1 arguments can't be expressed this way keeps `"status": "doc"`. It still documents the engine call,
but nothing translates through it.

**Port plan v2.** It keeps every v1 key (`kind`, `module`, `d`, `status`, `rules`, `storage`, `accessors`,
`methods`, `oracleSamples`, `interfaces`, `state`, `nested`) and adds the optimizer options:
- `"extensible": true | false` (O1). The default is derived: a class is closed when it is Java `final`, has no
  public or protected constructor, is private or package-private, is in `sun.*` or `jdk.internal.*`, or is an R25
  type. Otherwise it is open.
- `"value": true` (O2), which allows a final, identity-free class to become a struct.
- `"optimize": {"O3": false, ...}`, a per-type opt-out, like P4's `"nested": "pending"` cap opt-out.
- `"overlay"`: the reasons for a type's `port:hand` members (section 7, B11).

**The rule against new Go tables.** A Go test (`tools/porter/internal/lint_test.go`) fails on a package-level
composite literal of strings in a pass package, unless it is on a small allowlist of language-semantics tables.
That keeps the Go→Flint port mechanical (section 6).

### 3.1 As built in B2

- **Loader.** `tools/porter/internal/tables` reads every `api/compiler/*.json` once, strictly (unknown fields, a
  wrong schema, an annotation effect no code applies and a repeated row are errors), from the checkout the porter
  runs in (`tables.SetRoot` in `main`, else FLINT_ROOT or the nearest parent holding `api/compiler`). `porter` and
  `body` call it; no table is left in Go.
- **One copy each.** `DName` (R19), `GroupDigits` (B2) and `PrimD` are single functions over `identifiers.json` and
  `type-map.json`; `porter.groupDigits` and `body.groupDigits` keep only their parsing of a literal.
- **What moved.** The type map has 28 rows plus `valueKinds` (the plan kinds with a `Nullable!(T)` form) and the
  rulebook imports (`beanImports`). `jdkGetter` is the openjdk plan's `"defaults"` (plan v2). B8's
  `javaObjectMembers` and P4's overload `objectNames` joined `java-object.json`. `helpers.json` also gives B20's
  operator choice, and the B8 printer's `checkIndex` reads it. `body/rules.go` keeps only the IDs; titles are in
  `rules.json`.
- **Not moved yet.** The configuration-properties shape's own spellings (`gate_configprops.go` `cp*`) are listed in
  the lint's allowlist with that reason. Matching blocking calls by symbol waits for typed calls (Phase A); today's
  rows match a method name and the receiver as written. `control-flow-exceptions.json` has no reader until O5.
- **Bindings v2.** 109 rows: 55 v1 templates become items unchanged, 11 prose rows become structured
  (`{"field": "fd"}`, `"result"`), and 43 keep `"status": "doc"` with v1's words in `"prose"`. The porter
  translates through the forms v1 had; a field item or a `"result"` waits for B5's `calls`.
- **Checks.** `tools/port_plan.py --check --tables` validates the tables, the bindings and every plan against
  `api/compiler/schema/*.json` (a JSON Schema subset in the script, no dependency), plus rule citations, helper
  declarations and the licence sibling. `tools/porter/internal/lint_test.go` fails on a new package-level string
  table in `body`, `ir`, `jtree`, `porter` or `tables`; its allowlist names each remaining one with its reason.

## 4. Optimizer passes

Each pass lands alone, with:
- a measured gain on its gate;
- translation validation green (section 5);
- the oracle, porter, size and template gates green (ADR-037).

A pass's gain is measured by **A/B of the compiler with and without the pass** (`--disable-pass Ox`), on the same
tree, toolchain and native providers:
- size, on the LDC release and size profiles. DMD links without `--gc-sections` and adds `--export-dynamic`, so
  dead-code levers barely move it: about 2 % against 80 % (memory, *dmd-link-keeps-every-symbol*);
- templates, on DMD's `-vtemplates` count;
- allocations, with the apps' request-allocation gates on both compilers;
- time, on the bench runner with `tools/spring_binary_ab.py`, whose two variants are built from the same tree.

### 4.1 Shared analyses

| Analysis | What it computes | Inputs | Used by |
|---|---|---|---|
| A1 hierarchy and extensibility | Every class's subclasses and every method's overriders, over the corpus, the hand-written D tree (class bases from `dmd -X` over each framework package; `-X` lacks UDAs but has bases), and any class Flint AOT generates from a corpus class (to be confirmed with flint-aot). Each class is closed or open (plan v2 `extensible`). | FIR, world | O1, O2, O3, O7 |
| A2 call graph | Call edges, with devirtualized edges after O1 | FIR, A1 | A3–A5, O7 |
| A3 effects and purity | Per method: reads or writes of static state, writes through parameters, allocation, monitors, throws, I/O through bindings. Computed bottom-up over strongly connected components. | A2, binding and helper attributes | `order` (I5), O3, O5, O7 |
| A4 escape | Per allocation site: does not escape, escapes to the caller (returned), or escapes globally. Method summaries are per parameter (captured, returned, stored), as the compiler's DIP1000 `scope`/`return` model. | A2, A3 | O3, O6 |
| A5 exception flow | Per throw site, the handlers that can catch it, and whether the exception object escapes the handler (logged, stored, rethrown, its stack trace read) | A2, javac's thrown types | O5 |
| A6 identity use | Per class: `==`/`!=` on its references, `synchronized` on it, `System.identityHashCode`, use as an `IdentityHashMap`/`WeakHashMap` key or as a weak referent, `null` flows | FIR | O2, O3 |
| A7 instance accounting | Template instances each emitted form costs: a struct's `RTInfo` (+1, +2 with pointers), `_d_cast!T` for `cast(T)`, `_d_arrayappendT` per `~=` site, `new T[n]`, `core.atomic` ops (about 77 instances each) | stage O, the emitter | O4, O6, O8, O10, O11 |

### 4.2 The passes

**O1. Class hierarchy analysis: final classes and methods, devirtualized calls.**
- **Analysis:** A1, A2.
- **Transformation:**
  - a closed class with no subclass in the corpus or the hand D tree becomes `final`;
  - in a closed class, a method no subclass overrides becomes `final` (or non-virtual). A D `final` method that
    overrides nothing has no vtable slot, so an unused one drops at link (`--gc-sections`);
  - a call whose receiver's static type has exactly one implementation among closed types is devirtualized, so
    ThinLTO can inline it;
  - `instanceof`/`cast` on a final class becomes an exact `typeid` comparison. That removes a `_d_cast!T` instance
    and the shared cast thunk that pulled UUID's metadata into HexFormat (playbook S-49).
- **Legal when:**
  - the class is closed (plan v2);
  - no hand D class and no Flint AOT class derives from it;
  - for a method, nothing overrides it and the plan doesn't keep it open.

  An open public Spring or JDK class is never finalized, because applications may subclass it. Making methods
  `final` there needs the plan's explicit "upstream allows" decision (S-1).
- **Java hazards:**
  - reflection is out of scope (jdk-port.md);
  - devirtualizing changes no class-initialization trigger. The call still names the same class, and a static
    target already triggers initialization;
  - a later hand D subclass invalidates the fact. I10 and the assumption check (section 5.3) catch it.
- **Metric and gate:** binary size and templates.
  - `python3 tools/gates.py --module framework/<pkg> --definition-of-done --step link-closure`: leaf
    `incremental_linked_bytes` in O3 and Oz, and joint DMD templates (ADR-036);
  - `python3 tools/measure_builds.py --app-sizes`: LDC O3 and Oz app sizes;
  - the merge train's flint budget.
- **Size:** about 1,200 Go lines with tests. The A1 D-side scan is the risky part.

**O2. Records and identity-free value classes become structs.**
- **Analysis:** A6, A1.
- **Transformation:** a final, identity-free class becomes an R11 struct. That covers records with no interface
  (R16 already says so), `@jdk.internal.ValueBased` classes (today `NO_EFFECT`; they become an optimizer fact),
  and plan `"value": true` classes. Its nullable uses get R5's `Nullable!T`.
- **Legal when:**
  - the class is final and its fields are final;
  - `equals` and `hashCode` are value-based;
  - A6 finds no identity use anywhere in the corpus or in hand D;
  - it isn't stored as R23 `Any` in a hot path. `Any` keeps small structs inline but boxes larger ones, which would
    **add** allocations.
- **Java hazards:**
  - identity: `==`, `synchronized`, `identityHashCode`, `IdentityHashMap` and weak references;
  - `null` has no struct form;
  - aliasing of mutable referents (R24: `final` fixes the reference, not the object);
  - each new struct costs an `RTInfo!T` template, plus an `RTInfoImpl` when it holds pointers. A cap that was
    707 became 709 for one helper struct (memory, *struct-rtinfo-template-cost*).
- **Metric and gate:** allocations and RSS.
  - `flint test -C benchmarks/spring/flint/<app> --compiler ldc2` and `--compiler dmd` for gs-rest-service and
    petclinic-rest (memory, *run-app-allocation-gates*);
  - the DoD `apps` step;
  - `spring_binary_ab.py` `peak_rss_bytes`;
  - the template count must not regress past caps.
- **Size:** about 900 lines.

**O3. Escape analysis: short-lived objects become `scope` or stack values.**
- **Analysis:** A4, A3, A6.
- **Transformation:**
  - a local `new C(...)` that doesn't escape becomes `scope C c = new C(...)`, allocated on the stack. The likely
    first targets are `StringBuilder` in `toString()`, iterators in for-each loops, and temporary arrays and
    boxes;
  - parameters that don't escape get `scope`, and returned ones `return scope`. The D compiler then checks the
    claim under `-preview=dip1000` and `@safe`, so legality is checked twice.
- **Legal when:**
  - no escape through return, field, static, lambda capture, exception, or a call A4 can't summarize;
  - the object isn't a monitor (B27);
  - its size is under a threshold set from the fiber stack size, so a fiber's stack can't overflow.
- **Java hazards:**
  - Flint's monitor is a side table keyed by object identity. A stack object that is ever synchronized would leave
    an entry for a reused address, so monitors exclude the object;
  - weak references to it;
  - finalizers (`Object.finalize` is out of scope);
  - an exception carrying the object out.
- **Metric and gate:**
  - allocations per request (the apps' allocation gates, both compilers);
  - RSS and p99 with `spring_binary_ab.py` on the bench runner (`peak_rss_bytes`, `p99_ms`).

  Evidence that allocation drives the tail: at 31 allocations per request, gs-rest-service ran about 90
  stop-the-world collections a second, with 7–11 % of wall time paused and the GC at 39 % of user CPU (playbook
  intro, R-1). R-1 took /greeting from 50 to 16 GC allocations per request.
- **Size:** about 1,500 lines. A4 is half of it.

**O4. Generic types become an erased engine under a thin template façade.**
- **Analysis:** per generic type, which uses of each type variable are storage-only (stored, loaded, passed,
  compared through `equals`/`hashCode`/`compareTo`) and which are operational; plus A7.
- **Transformation:**
  - a generic class `C<T>` with no hand engine becomes a non-template `CEngine` over erased storage: `Object` for a
    reference bound, R23 `Any` when `T` may be a D value, or a descriptor (jdk-port.md rule 3);
  - a façade `C!T` of a few lines holds the casts;
  - public members of the façade become `()`-templates where that doesn't change conversions (S-156), so merely
    naming `C!T` analyses no bodies.

  It also unlocks bodies: 251 bodies refuse first on "generic type", and 10 types on "templated storage"
  (porter-p4). R27 refuses private generic fields today.
- **Legal when:** every operational use of `T` goes through its bound's methods. Java erases generics too, so for
  references the semantics are the same by construction.
- **Java hazards:**
  - D value instantiations (R15 enums, structs such as `Locale`, R5's `Nullable!long`) box into `Any` and may
    allocate;
  - a virtual call through the descriptor costs CPU against an inlined template, so time is measured too;
  - identity is kept: `Any.of` stores the class reference.
- **Metric and gate:**
  - DMD template instances (the link-closure step's joint count, and `dmd -o- -c -preview=dip1000 -vtemplates`);
  - leaf bytes;
  - compile time (the `dmd_cold_seconds` series in `tools/gates.py`).

  Evidence: importing `flint.java.lang` cost about 440 templates (jdk-port.md). One `core.atomic` op costs about
  77, and a `Striped64` over `core.atomic` took java-concurrent-sync from 449 to 747 against a 490 cap (memory,
  *core-atomic-template-cost*). S-117's executor service owns 1,321 templates.
- **Size:** about 2,500 lines. It is the largest pass, and hand engines stay where they exist.

**O5. Control-flow exceptions become results or skip backtraces.**
- **Analysis:** A5, A3, and the `control-flow-exceptions.json` table.
- **Transformation:**
  1. A listed control-flow exception that no handler reads a trace from is thrown through the no-trace path R-11
     prescribes.
  2. Where every caller of a method catches exception `E` at once and uses at most its message, a result-returning
     variant (`tryX`) is generated next to the throwing one, and those callers call it.
  3. A `throw` and `catch` in the same method become a branch.
- **Legal when:**
  - the exception object doesn't escape the handler;
  - no `finally`, monitor or `scope(exit)` between throw and catch observes the difference;
  - the throwing variant stays for every other caller.
- **Java hazards:**
  - `getStackTrace`, `printStackTrace` and logging. Spring logs stack traces on error paths, so a logged
    exception never qualifies;
  - `addSuppressed` and `initCause` state;
  - exception identity;
  - the order of `finally` blocks.
- **Metric and gate:**
  - p99 on error paths: the R-11 error-path p99 entries (for example `error-404-p99`) through
    `spring_binary_ab.py`;
  - instructions per error request under callgrind (memory, *servlet-callgrind-recipe*). A D throw costs about
    17,000 instructions of DWARF unwinding for a dozen frames, with or without a backtrace (playbook R-34).
- **Size:** about 1,200 lines.

**O6. String concatenation and boxing lowered.**
- **Analysis:** A4, A7.
- **Transformation:**
  - an n-ary `Concat` becomes one presized build through a single non-template helper per module, instead of a `~`
    chain or a `~=` per site. Each `string ~= string` site is its own `_d_arrayappendT` instance (memory,
    *jvm-format-object-no-fast-path*);
  - `StringBuilder` chains that A4 proves local become a stack buffer (with O3);
  - boxing into R23 `Any` stays inline for scalars;
  - `Integer.valueOf` on a known-small constant folds.
- **Legal when:**
  - evaluation order and `toString()` calls stay as written, with each operand converted once, left to right;
  - `==` on boxed references stays refused (Java's `Integer` cache makes `127 == 127` true and `128 == 128` false).
- **Java hazards:** the order of side effects in operands; String identity (`intern`, `==`) stays refused (B5).
- **Metric and gate:** allocations per request (the allocation gates), CPU per request (`cpu_ns_per_request` in
  `spring_binary_ab.py`), and the template count.
- **Size:** about 600 lines.

**O7. `nothrow`, `@nogc` and `pure` inferred over the whole corpus.**
- **Analysis:** A2, A3.
- **Transformation:** extends `attrs` from a per-class greatest fixpoint to whole-corpus strongly connected
  components. Members O1 made final can now be attributed (today `virtualIn` blocks every virtual member). It adds
  `scope` and `return` to parameters from A4.
- **Legal when:** the member is not overridable. An attribute on a virtual method binds every override, including
  users'.
- **Java hazards:**
  - D `pure` permits writes through parameters (weak purity), which matches Java;
  - `@nogc` excludes `throw new`, as `Attrs.orThrowing` already models.
- **Metric and gate:**
  - AGENTS.md's hot-path rule. No gate counts generated `nothrow @nogc` functions today, so the porter summary
    reports the count per package;
  - `nothrow` removes landing pads and unwind entries, measured as LDC leaf bytes in the link-closure step.
- **Size:** about 500 lines on top of `attrs`.

**O8. Intrinsic substitution.**
- **Analysis:** none beyond `calls`.
- **Transformation:** engine bindings plus these intrinsics, routed through `flint:conc`'s `ProcessWord` and
  `ProcessSlot` instead of `core.atomic`:
  - `@IntrinsicCandidate` methods to `core.bitop`/`core.math`;
  - `Unsafe` and `VarHandle` atomics, `java.util.concurrent.atomic` and `volatile` fields;
  - `System.arraycopy` to a checked slice copy.
- **Legal when:** the intrinsic's semantics are Java's, which the oracle verifies. Memory ordering may only get
  stronger, never weaker: Java `volatile` and VarHandle acquire/release map to sequentially consistent or
  stronger.
- **Java hazards:** the memory model (JLS 17.4). Today `volatile` fields come out as plain D fields (section 8).
- **Metric and gate:** templates (about 77 per `core.atomic` op avoided) and cycles per operation in the package's
  bench.
- **Size:** about 400 lines plus table rows.

**O9. Cold throws shared per module.**
- **Transformation:** every `throw new X(literal message)` in a function that A3 marks hot becomes a call to one
  `noreturn`, `pragma(inline, false)` helper per module and exception shape. R8 already says one shared cold
  null-check helper.
- **Legal when:** always. The exception and its message are identical.
- **Metric and gate:** leaf bytes. S-132's shared Stream guards cost +40/+88 B (O3/Oz) for all stages together.
- **Size:** about 300 lines.

**O10. Template-instance economy at emit.** These rules come from the memory files. A7 checks each one, and the
emitter applies it:
- no new struct for transient state in a capped package (flag words or locals);
- appends routed through one helper;
- façade members as `()`-templates (S-156);
- **no batch-scope instance that names a new type** (`cast(NewClass)`, `new NewType[n]`, `ProcessSlot!NewClass`)
  in a leaf that may sort first in its archive. LDC emits every batch template instance into the first-sorted
  object, which then drags the leaf into unrelated probes (memory, *first-object-shift-new-module*,
  *core-atomic-template-cost*);
- `pragma(inline, false)` on a wrapper that shrinks. ThinLTO otherwise inlines it into every caller, and gs-rest
  Oz grew by 904 B (memory, *weak-instance-resolution-and-lto-inlining*).

**Metric and gate:** the template count and leaf budgets, plus app Oz (`--app-sizes`). **Size:** about 800 lines.

**O11. Module-record and first-object placement.** This is a report, not a transformation, until the per-source
compile scope returns (ADR-036 consequences).
- For each new leaf, the pass predicts whether it sorts first in its archive. Such a leaf costs +16 B in every
  probe that already links the archive, and a new module +40 B (memory, *first-object-shift-new-module*).
- It names the probes that grow, so the `--pipeline` settle step asks for an `api-growth-rule` raise in its own
  commit.

**Gate:** link-closure. **Size:** about 300 lines.

**O12. Thunk outlining only when duplicated** (post-link feedback).
- **Analysis:** the LDC O3 probe's `nm -S`, for `_DThn<N>_X` thunks whose target `_DX` is also linked and larger
  than 16 B.
- **Transformation:** `pragma(inline, false)` on those interface overrides only.
- **Evidence:** on ErasedListMethods, 29 such pairs saved 5,208 B at O3. On OffloadExecutorService, where the thunk
  was the only copy, the same lever added 80 B (memory, *thunk-outline-only-when-duplicated*).
- **Gate:** link-closure. **Size:** about 400 lines plus the probe build loop. It needs a link, so it runs in
  `--pipeline` only.

**O13. Class-initialization guards.** This is new, and needed once Phase B translates static initializers.
- **The lowering:** a class with a non-constant `<clinit>` gets a lazy-initialization guard at each active use
  (JLS 12.4.1). Constant initializers are D enums or `static immutable`.
- **The transformation:** remove guards that a dominating guard already ran, and make provably order-independent,
  effect-free initializers eager.
- **Hazards:** JLS 12.4.2's initialization lock (a `ProcessWord` once-flag) and initialization cycles. Recursive
  initialization observes default values in Java and must here too.
- **Gate:** CPU per request and leaf bytes. **Size:** about 500 lines.

### 4.3 Ranking by expected payoff against the gates

| Rank | Pass | Gate it moves | Measured evidence | Expected payoff |
|---:|---|---|---|---|
| 1 | O1 CHA, final, devirtualize | size (leaf and app, LDC), templates | S-1: Jackson's Date went from +80 KB (+16 %) to +2.6 % on its probe; every app paid about 70 KB before and 9–17 KB after, once unused virtual paths stopped being reachable. S-49: the exact type check removed a cast thunk. | high, on every closed class the compiler emits. Bounded by how much of the API is open. |
| 2 | O4 erased generics | templates, size, compile time; **unlocks bodies** | 440 templates to import `flint.java.lang`; 449 → 747 templates (cap 490) from one atomic-heavy generic; 251 bodies and 10 types refused on generics in round 4 | high. It is also the largest yield lever for Phase B. |
| 3 | O3 escape → `scope` or stack | allocations, RSS, p99 | 31 allocations per request → about 90 GCs per second, 7–11 % paused, GC 39 % of user CPU; R-1 took 50 → 16 allocations per request | high on request paths, once the generated code is on them |
| 4 | O5 control-flow exceptions | p99 on error paths, CPU | about 17,000 instructions per D throw (R-34); R-11 | medium to high on error paths, none elsewhere |
| 5 | O6 concatenation and boxing | allocations, CPU, templates | one `_d_arrayappendT` instance per `~=` site; `StringBuilder` per `toString` | medium |
| 6 | O8 intrinsics | templates, CPU | about 77 templates per `core.atomic` op; `ProcessWord` brought 747 → 460 | medium. Mandatory wherever atomics appear. |
| 7 | O7 attribute inference | AGENTS.md hot-path rule, unwind bytes | — | medium for correctness, low for size |
| 8 | O9 shared cold throws | leaf bytes | S-132: +40/+88 B for all guards | low to medium, on many leaves |
| 9 | O2 value structs | allocations; **costs** templates | +1/+2 `RTInfo` templates per struct; `Any` boxing of large structs | uncertain. Measure per type. |
| 10 | O10 instance economy | templates, app Oz | +904 B gs-rest Oz from one inlined wrapper; first-object cascades | low per site, needed to stay under caps |
| 11 | O13 initialization guards | CPU, bytes | — (new code) | needed once static initializers translate |
| 12 | O12 thunks | O3 bytes | −5,208 B on one engine, +80 B misapplied | low, post-link only |
| — | O11 placement | link-closure (report) | +16 B and +40 B per shift (ADR-036) | process, not bytes |

The top five are O1, O4, O3, O5 and O6, which matches ADR-037's own table. O2 is the most likely to cost more than
it saves under the template caps.

### 4.4 O4 as built

`tools/porter/internal/ir/o4.go`; hand façades in `framework/java` and `api/compiler/facades.json`. Where this differs
from 4.2, this section is normative. Report: `coordination/notes/engine-reports/compiler-o4.md`.

**What actually made generic instances expensive.** The leaves the IR's verified bodies stopped at (B11a,
`List!(Certificate)`: CertificateFactory 117 → 354 DMD template instances) didn't pay for an engine; java.util's
storage is already erased (`ErasedList`, `ErasedArrayList`, `ErasedHashSet`; D-JDK-17's erased bases). They paid for
the **façades**: a non-template member with a body of an interface or class template is analysed with every instance,
so naming `List!X` in a signature instantiated `ArrayList!X`, `ImmutableList!X`, `EmptyList!X` and
`Collections.emptyList!X` through `List`'s static `of`, `copyOf` and descriptor hooks. Naming one façade over a fresh
class cost List 315, Map 818, Set 138, Deque 186. So O4 has two rules, F1 for every generic type and E1 by plan.

**F1, the façade rule** (every generic type, unless its plan says `"optimize": {"O4": false}`). A non-virtual member
with a body (D `static`, `final` or `private`) becomes a `()`-template, analysed only where it is called. It stays a
function when:
- it is virtual (an interface's default method is R3's `Defaults` mixin), a constructor, an override, or already a
  template;
- a parameter is variadic or a delegate, or its address is taken (a method reference): IFTI applies no literal
  narrowing (value range propagation) and no contextual lambda-return conversion, and a template's address needs its
  instance;
- another member of its overload set stays a function, so overload resolution never weighs a template against a
  function.

A parameter typed by a type variable (or an array of one) takes a literal for a scalar instance (`List!short.of(4)`),
so such a member is a template for non-scalar instances only: the printer writes both under
`static if (__traits(isScalar, E))` (fact `lazy unless scalar: E`). The hand-written façades follow the same rule by
hand; `api/compiler/facades.json` (`flint.compiler.facades/1`) lists each one's `lazy` members, the members that stay
functions with the reason, its engine and the cap on its naming cost (List 60, Set 9, Map 85, Deque 12, Iterator and the
function interfaces 1, which include a one-time 27 from a druntime import). Comparator's `nullsFirst`/`nullsLast` stay
functions for a link reason, not a D one: their `compareNulls!T` is where `Objects.isNull!T` resolves in probes that name
`Comparator`; as templates, hashmap.o's `isNull!string` pulled `flint.java.util.objects.o` into the stream probe (+24 B
O3 over a cap with no slack). A façade change is checked on link-closure as well as on templates.

**E1, the engine split** (a class whose plan says `"optimize": {"O4": true}`, or by evidence: a closed type
instantiated with two or more distinct arguments; graalvm-design.md 6.3, slice G7). The members that name none of the
type's type variables (in their signature, bounds or any body node, `this` as a member access's receiver aside) and
reference no member that stays move to `abstract class Erased<Name>`, printed right after the façade in the same
region; the façade extends it. They are compiled once for every instance. Refused, with the reason in the type's
fact O4: an interface (its members are signatures, cheap to instantiate), a superclass generic over the type's
parameters, a constructor passing arguments to its superclass (the engine would need that constructor), a
`port:hand` block or static initializer (not analysed), no member free of the type parameters. Constructors stay in
the façade; D's module-level `private` lets the façade's constructors and members reach the engine's fields.

**Instantiation sets** (`ir.InstanceSets`, `State.Instances`). The seam for the points-to analysis (G2), whose
per-type sets replace the over-approximation `CorpusInstances` uses until then: every parameterized use of the type
in the corpus, and *open* (unbounded) for a public or protected type (library mode: applications instantiate it) or
one used through a type variable or a wildcard. An open type splits only by plan; a closed one with at least two
distinct instances splits without a plan choice; a single-instance internal generic keeps F1 only. The type's fact
records the count. G7 adds the value-type hazard and A7's template-count prediction over these sets: E1 moves no
storage over a type variable yet (those fields stay in the façade). On the compiled library the choice is made: such a
field is declared at its variable's erasure, `Object_` or the bound's class (CL97, coordinator decision of round 11),
read back through a checked cast and written through CL55's conversion; an instance whose argument has no D
conversion to the erasure (a String, an array) gets those bodies' stubs.

**On the compiled library (ADR-038; `compile-library --o4 corpus|REPORT`).** `ir.ReachableInstances` is G2's
`State.Instances`: CorpusInstances' scan over the code G2's points-to analysis reaches, a method its report lists
unreachable contributing nothing (signature included); openness is unchanged, so a public or protected type stays open.
Three rules make O4 legal there:
- E1's engine takes over the façade's class base when that is the compiled root class `Object_` (a class of Object
  extends it), so the façade never extends two classes.
- F1 keeps a final instance function a function when any interface of the corpus declares its name and arity (Enum's
  `compareTo` implements `Comparable!E`; a template implements nothing).
- E1 keeps in the façade a function an interface declares (CL15a's abstract declarations included: D takes an
  interface's implementation from the declaring class only) and one calling an interface function through `this`
  (ChronoLocalDateImpl#daysUntil's `toEpochDay()`), which the engine can't see.

O4 is on by default in `tools/compile_library.py` (`--o4 corpus`; `--o4 off` compares without it), by coordinator
decision of 2026-12-04 under ADR-038 rule 7. Census v5 showed 0 surprises on DMD and LDC with O4, no verified body
lost (18 gained), and on the LDC leaf objects of 1,332 modules 55 % fewer template instances and 39 % fewer bytes.
G2's sets give a byte-identical tree today.

**Java hazards.** Generics are erased in Java, so moving T-free code changes no behaviour for any instance. Two
differences favour Java: a static field moved to the engine is one per type, as Java's (a template has one per
instance), and `X!T` now converts to `ErasedX`. A façade member made a template infers its attributes, and its mangled
name changes (no ABI: the library compiles from source).

**The plan's choice.** `select` records plan v2's `optimize.O4` on the Type as fact O4 (`on`, `off`; absent: F1 only);
O4 replaces it with its decision (`split: N members to ErasedX (...)`, `not split: ...`, `F1: N members are
()-templates`) and marks each member it changed (`engine`, `lazy`, `lazy unless scalar: E`). FIR schema unchanged:
the decisions are `facts` (minor 6); stage O admits O4's engine as `decls[1]`, without an element (I3) because it is
no Java element.

**Running it.** `O4Pass` is in `ir.Default()` (pipelines list it after `attrs`: `--passes …,attrs,O4`) and in
`porter.OptimizerPasses` (`--opt=O4`, `--opt=all`). The whole-library compile (ADR-038) runs it by listing it; the
emitter's output still has no FIR.

**Checks.**
- Golden case `cases/o4` (Box opts in and splits, Pair takes F1 only, Fixed opts out; `bodies.expected`,
  `modules.expected` printed from stage O, compiled and run with a user module on DMD and LDC by
  `TestO4PrintedGolden`); refusals and legality in `ir/o4_test.go`.
- **TV on FIR:** `tv/o4-erase` (three OpenJDK static bodies in a generic fixture type that opts in;
  `TestTVO4EngineSplitKeepsTheOracleResults`): `--opt=O4` green, 3 replays and 96 records per tree and compiler.
- **TV of the emitter's output:** `flint-porter tv --opt=O4`, and every `--emit/--pipeline … --oracle --tv`, put the
  hand façades with F1 undone (`O4OffFacades`, from facades.json's `lazy`) in the base tree and the checkout's in the
  opt tree.

## 5. Translation validation and golden data

### 5.1 The oracle against optimized and unoptimized output

`--pipeline --oracle --tv` builds **two trees** of the same batch in scratch:
- **base**, with `--opt=none`: lowering only;
- **opt**, with `--opt=all`, or with the pass list under test.

Then:
1. **Both trees replay the same goldens.** The goldens are recorded once on the pinned Temurin
   (`api/port-oracle/<upstream>-<tag>/<type>.json`, schema `flint.port-oracle/2`, keyed by `bodyDigest`). Each tree
   runs its `@("port:oracle …") unittest`s on DMD and LDC, as `Porter.runReplays` does today. That makes four
   runs. A body passes TV only if both trees pass on both compilers.
2. **D against D.** Each replay also runs in *record mode*. It prints every case's observed result or exception
   (class and message) in the canonical `body.Value` text. The base and opt records must be equal. This covers
   what Temurin can't sample or compare today: in round 4, 13 bodies had "array results", and the 36 bodies with
   "no constructor to make the receiver" can still be compared where D can build the receiver.
3. **Bisection.** On a mismatch, the pass manager rebuilds the affected package with growing prefixes of the pass
   list (`--opt=O1,…,Ok`), at most log₂(passes) rebuilds, and names the first pass that breaks the body.
4. **What the oracle cannot see** is covered elsewhere:
   - allocation, timing and concurrency by the gates in section 4;
   - cross-class initialization order, identity and stack traces by the per-pass hazard corpora (5.4);
   - the rest by the ported jtreg and Spring tests (DoD `tests` and `upstream-tests` steps), which run on the
     optimized build.

### 5.2 What a pass may not do to a golden

A pass never changes a golden. The goldens are Java's behaviour. If a pass makes a body disagree with Temurin, the
pass is wrong for that body. Its legality check must exclude the body, or the pass doesn't land.

### 5.3 Assumption check

Each optimizer fact recorded under I10 (closed class, no subclass, no escape, no identity use) is written to
`api/compiler/assumptions/<upstream>.json` when its region is committed. The structural gate then fails a hand D
change that breaks one, for example a new subclass of a class O1 finalized. The message says to re-run the
compiler, which drops the fact and regenerates the region.

### 5.4 Golden test layout

The tests are data, so the Go compiler and the later Flint compiler run the same suite and must produce the same
bytes. They live under `api/compiler/golden/`:

```
api/compiler/golden/
  cases/<case-id>/
    case.json                 flint.compiler-case/1: passes, options (strip, opt list), expected exit status
    java/*.java               original Apache-2.0 tests, or Classpath-exception OpenJDK excerpts (licence rule)
    jtree/*.jtree.json        recorded by the javac plugin and checked in, so tests need no JDK
    world.json                the rows, plans, D facts, bindings and table subset the case sees
    ir/00-load.json … ir/NN-<pass>.json      canonical FIR after each pass (1.5)
    d/<module path>.d         expected D output
    rows.json                 expected mapping rows
    summary.json              refusals, pending members, rules by body
    oracle/<type>.json        goldens, when the case replays
  passes/<pass>/<case>.in.json, <case>.out.json    per-pass unit goldens: minimal FIR in and out
  corpus/<upstream>-<tag>.digests.json             whole-corpus digests: every emitted file, every unit's FIR per pass
```

**The runner** is `flint-porter --golden api/compiler/golden [--update]`, and later `flint port golden`. Each case
runs the pipeline with `--dump-ir all` and compares bytes. `--update` rewrites the expected files for review. It is
never run by the gate.

**The rules:**
- **Every pass has at least three cases:** positive, refusal and hazard. `rules.json` names them, and a test
  checks the names resolve.
- **jtree recordings stay current.** A change to a case's Java sources without re-recording its jtree fails
  (`flint-porter --golden --check-jtree` compares `case.json`'s recorded source digest).
- **The whole corpus is checked by digest.** The full output (412 modules at round 4) is not checked in.
  `corpus/*.digests.json` is regenerated by `--pipeline` and compared by the porter gate's determinism check (a).
- **Existing data is reused.** `body/testdata/Sample.java` and its trees, and `porter/testdata`, become the first
  cases.
- **B0's location.** B0 keeps the per-pass IR goldens in `tools/porter/testdata/ir/` (1.6). The cases that add D
  output, rows and oracle goldens may move to `api/compiler/golden/` when B8 and B9 need them.

### 5.5 As built in B9 (`tools/porter/internal/porter/tv*.go`, `irsample.go`, `body/record.go`)

Where this differs from 5.1, this section is normative.

**Sampling from FIR types** (`IRBodies`, `irsample.go`). The oracle reads what it samples off a FIR declaration in
any stage:
- the element: a stage-L declaration's `element`, else spelled from its symbol (simple erased parameter names);
- the parameter and result types from their JVM signatures (`body.TypeOfSignature`): a type variable, a capture, an
  intersection, a union and the null type are a reference of unknown type;
- the receiver: a body reads its object when it holds a `This`;
- the constants: its `Lit` nodes' values, in source order, with body.Literals' neighbour rule (`IRLiterals`). They
  are javac's constants, so a concatenation of literals is one folded string.

On the round-4 goldens (`TestIRSamplingOnTheRound4Goldens`, with Phase A's jtree corpus) all 156 bodies are found
with the golden's arity, and 152 sample exactly the recorded inputs. Three sample others because javac folds
`"..." + "..."` into one string over 40 units, which the source-token rule counted as two short ones; one golden
predates the R26 rule (a null String).

**Record mode** (`body.DRecord`, `body.RecordModuleText`). A `@("port:record <element>") unittest`, written only into
a scratch tree, calls the body as its replay does, over the golden's inputs (or, without a golden, the inputs sampled
from its types), and prints `RECORD <element> <case> <observed>` through the scratch module `flint_port_record`. The
observed text is the canonical `body.Value` where D has one (Java's NaN bits included), `void`, `ref:<class>` for a
non-null object, `[...]` for an array, or `!<class>:<message>`. Each observer of a constructor body is its own
record, `<case>.<observer>`. A record writes the replay's own prologue (`recordPrologue`), which is where the
oracle's sandbox from compiler Phase A round 2 enters its private directory.

**`--tv`** (`RunTV`). A tree is the batch's module text by path, written before the checkout on the import path.
- Both trees run one runner per compiler over every module's `port:oracle` and `port:record` unittests; a runner that
  doesn't build or run falls back to one runner per module.
- A body passes when its replay passes in both trees on DMD and LDC, and its records are equal between the trees,
  case by case.
- A body that fails in the base tree is reported as such; no pass is blamed.
- Bisection probes pass-list prefixes, each built once and shared by every broken body: at most ⌈log₂ passes⌉ trees.

Trees come from two builders:
- **FIR** (`FIRTV`): the stage-L corpus printed (B8's printer) as it is, and after the optimizer passes
  (`OptimizerPasses`, stage O; none are registered until Phase C). Goldens are `flint.port-oracle/2` files keyed by
  `FIRDigest` (the oracle version and the method's canonical FIR bytes), recorded on Temurin from the FIR types.
- **The emitter's output**, which has no FIR yet, so only `--opt=none`:
  - `flint-porter tv [--opt …] [--only FILE]... [--audit-inputs]` regenerates every committed module with replays
    exactly as the porter gate does, and validates the round-4 corpus;
  - `--emit/--pipeline … --oracle --tv` validates an emit's replayed bodies after the oracle.

**Golden case** `tools/porter/testdata/ir/tv/jdk-ints/`: `fir/` (a stage-L corpus of eight OpenJDK bodies:
Integer.compare, signum and reverseBytes, Long.hashCode and signum, Math.max, Boolean.compare and
Character.isHighSurrogate, in one fixture type) and `oracle/` (their goldens, recorded on Temurin from the FIR types;
`FLINT_IR_UPDATE=1` records them again). `TestTVSeededBrokenPassIsCaughtAndBisected` runs it: green with
`--opt=none` and with meaning-preserving seeded passes; a seeded pass that turns `<` into `<=` fails two bodies'
replays and records, and bisection names it in two rebuilds.

**String constants.** B8's printer read a `Lit`'s string constant as four hex digits per unit; the loader writes
`body.Value`'s form (1.6: units in hex, joined by spaces). Both now read it through `ir.StringUnits`, and the B8
print fixtures are in the loader's form.

## 6. The Go→Flint port

### 6.1 Trigger

ADR-037 says the compiler is ported "once its pass set has been stable for a set period (about Phase C)". This
document makes that concrete. The port starts when **all** of these hold:
1. **Phase B is accepted, and the first three Phase C passes have landed** (O1, O4, O3), so the pass interfaces have
   been exercised by real optimizers.
2. **Four weeks of stability:** no new pass, no change to the `flint.fir` major version, and no table schema change.
   Bug fixes don't count.
3. **No Go rule tables.** The lint test of section 3 is green with an empty allowlist outside semantics tables.
4. **No text parsing in passes.** Tree-sitter is retired (Phase A). D facts come from structured describe output,
   not from regular expressions over D source. Today those regular expressions are `basesig.go`
   `describedSignatures`, `generics.go` `declaredArity` and `bodies.go` `valueDeclRe`.
5. **Goldens complete:** every pass has its three cases (5.4), and the corpus digests are committed.
6. **Flint is ready:**
   - `flint:serde` has a canonical JSON writer and a streaming reader fast enough for the whole-JDK FIR;
   - `flint:cli` command tables;
   - `flint:conc`'s `WorkerPool` for subprocess-bound jobs;
   - process spawning for dmd, ldc2, dfmt and java, through the CLI's existing support (`flint_tool.support.process`).

### 6.2 Module mapping

The compiler becomes the `flint port` subcommand of `apps/flint`, beside today's `port-spring`
(`flint_tool.api.portspring`, wired in `app.d` `portSpringCommand`). It reuses the CLI's API modules.

| Go | Flint | Built on |
|---|---|---|
| `main.go`, `porter/cli.go` (`Main`, `EmitMain`, flags) | `flint_tool.port.command` | `flint:cli` command tables (ADR-020) |
| `internal/py` | **dropped.** Python byte-parity ends with the Python reference (`difftest.py` compares Python with Go today). After Phase A, no output depends on Python string semantics; a golden case pins any residue. | — |
| new `internal/fir` (IR, canonical writer, verifier, pass manager) | `flint_tool.port.ir`, `.ir.json`, `.ir.verify`, `.passes` | `flint:serde` (`json_write`, `json_read`) |
| jtree loader | `flint_tool.port.load` | `flint:serde` streaming reader |
| `universe.go` (`Universe`, `Classifier`, `Pin`, `Manifest`, `Row`) | reuse `flint_tool.api.manifest`, `.coverage` (`Classifier`), `.upstreams`; tables as serde structs | `flint:serde` |
| lowering passes (from `skeleton.go`, `accessors.go`, `beans.go`, `generics.go`, `constants.go`, `access.go`, `r8null.go`, `basesig.go`, `body/*`) | `flint_tool.port.lower.<pass>`, one module per pass | — |
| optimizer passes | `flint_tool.port.opt.<pass>` | — |
| `emit.go` (`Render`, `Merged`, `RegionOf`, imports), `wrap.go` (`LayOut`), dfmt runner | `flint_tool.port.emit` | process (dfmt) |
| `porter/oracle.go`, `body/oracle.go` (`JavaDriver`, `DReplay`, goldens) | `flint_tool.port.oracle` | process (java, dmd, ldc2) |
| `pipeline.go`, `probes.go`, `newpackages.go` | `flint_tool.port.pipeline` | process (`tools/*.py` stay Python) |
| `gate*.go` (the porter gate) | `flint_tool.port.gate` | — |
| `parallel`, `Workers` | `flint.conc` `WorkerPool` | `flint:conc` |
| `crypto/sha256` | `std.digest.sha`, as `flint_tool.toolchain` already uses it (not a new algorithm; AGENTS.md) | Phobos |
| `regexp` | none in passes. The emitter's region scanning uses the token lexer `gate_splice.go` already has. | — |

The Flint code follows AGENTS.md: `@safe:`, explicit selective imports, no `std.regex`. Reflection stays inside
`flint:serde`'s approved internals.

### 6.3 Acceptance

The Flint compiler replaces the Go one when all of these are true on the same pinned inputs:
1. **The whole corpus is byte-identical.** `flint port --emit <every OpenJDK package> --strip-pending --oracle
   --output DIR` produces the same tree, summary JSON and pass log as the Go binary. `tools/porter/difftest.py`
   generalizes from "Python against Go" to `--reference go --candidate flint`. The Spring emits are compared too.
2. **Every pass is byte-identical:** `--dump-ir all` digests over the whole corpus are equal.
3. **The goldens pass:** every golden case passes on both binaries.
4. **The gates agree:** `python3 tools/gates.py --gate porter` with the Flint binary gives the same report as with
   Go, and the oracle and `--tv` runs agree.
5. **Performance:** the whole-JDK emit (excluding D compiles) takes no more than 1.5× the Go wall time on venus.
   This is a proposed bound, for the coordinator to set.

Then the Go tree is deleted in one commit, and `difftest.py` goes with it.

## 7. Phase B work breakdown

Each slice is one session's branch with Go unit tests and golden cases. B0 lands first, in about a day, because it
fixes the IR. After that, B1, B2, B8 and B9 run in parallel, then B3–B7 and B10, then B11. "Byte-identical" means
the **superset check**:
- every region the pre-IR porter emits is emitted byte for byte by the IR path;
- the IR path may add bodies, each one oracle-verified.

`--ir` selects the IR path until B11 makes it the only one.

| Slice | Inputs | Outputs | Done when |
|---|---|---|---|
| **B0 FIR core** | this doc §1; jtree schema draft from Phase A | `tools/porter/internal/fir` (nodes, canonical writer and reader, `--verify-ir` for I1–I11, pass manager with `--opt`, `--disable-pass`, `--stop-after`, `--dump-ir`); `api/compiler/schema/fir-1.json`; the golden runner (`--golden`) | round-trip goldens are byte-stable; negative tests for each invariant; the runner passes on two seed cases |
| **B1 Loader and world** | jtree recordings of the whole JDK corpus (Phase A); `universe.go` | the `load` and `world` passes; element IDs from manifests | the whole JDK corpus loads with 0 verifier errors; 100 % of manifest members match an element ID (a report lists any synthetic or private ones); world digests are stable across runs |
| **B2 Tables to data** | §3; today's Go tables | the `api/compiler/*.json` tables with schemas; loaders; `port_plan.py --check --tables`; bindings v2 with v1 rows converted; plan v2 | the pre-IR porter reads the tables, and its whole-corpus output is byte-identical to before; the lint test is green |
| **B3 Declaration passes** | B0, B1, B2 | `select`, `place`, `types`, `members`, `constants` (R1–R28 except R9's and R13's body parts), overload aliases, `HandBlock`, plan options | superset check on the whole-JDK emit and on `difftest.py`'s Spring emits (`SPRING_EMITS`), for declarations and rows; three goldens per pass |
| **B4 Expressions and conversions** | B0, B1, B3's declaration facts (or fixtures) | `convert`, `operators`, `attrs`, and the one literal printer | the 176 bodies translated in round 4 come out byte-identical, with their rule lines; boxing and unboxing translate (a new rule ID, docs entry); goldens |
| **B5 Calls, nulls and order** | B4 | `calls` (B11, B12 with bindings v2, B18, B21, B23, B24, B26, B30, R28, R7 varargs), `nulls`, `order` | byte-identical on the existing bodies; the 158 "instance call on a reference", 37 "call on super", 36 "unresolved call" and 31 "reference cast" refusals re-measured, and each body that now translates is oracle-verified |
| **B6 Statements and new forms** | B4 | `desugar`, `arrays`, `control`: for-each, labels, try-with-resources, multi-catch, string and enum switch, lambdas and method references (R9), local and anonymous classes (R13), static initializers with O13's lowering half, B27 | the 36 "synchronized" refusals and the try/switch/for-each refusals re-measured; every new form has a rule ID in api-mapping.md and goldens |
| **B7 Generic bodies** | B5, B6 | R27 bodies over type variables, member templates, raw types; `"storage": "erased"` engines declared through the plan | the 251 "generic type" refusals re-measured; type-variable bodies in erased engines' façades translate and verify |
| **B8 Emitter and batch fixpoint** | B0; `emit.go`, `pipeline.go`, `probes.go` | the FIR-L printer; `Derived` built from FIR; `settle` across the batch; D facts of generated types from the IR (no describe rounds for them) | a printer golden for every L node kind; whole-JDK emit wall time measured against `Porter.Emit`'s passes |
| **B9 Oracle and TV on FIR** | B0, B8 | sampling from FIR types; record mode; `--tv`; bisection; the fix for `buildable()` reading constructor rows (porter-p4's finding) | TV runs green on the round-4 corpus with `--opt=none` against itself; a seeded broken pass is caught and bisected |
| **B10 Missing declaration rules** | B3 | R2 UDAs, R12, R15/R16/R18/R20 enums and records, R17, R21, R22, R25 through `select` and `members` | each rule reproduces at least the hand ports it describes (gate (b) corpus reproduction), with goldens |
| **B11 Corpus run and `port:body` retirement** | B3–B10 | the whole-JDK and Spring `--pipeline --oracle`; filled `port:body` regions migrate to translated bodies or to `port:hand` members with a reason (plan v2 `overlay`) | ADR-037's Phase B acceptance: most of the ~4,700 remaining bodies translate and verify; `rules.json` shows every rule as a pass or a table; refusal counts re-measured and published; the IR path is the only path |

**Phase C** then lands O1–O13 one at a time, in the order of section 4.3. Each pass gets its own slice with its
A/B measurement, TV run and gates.

## 8. Findings in today's porter

The design fixes these, found while mapping the rules. None of them is changed here.

1. **`volatile` is ignored.** `skeleton.go` `deriveFields` has no case for it, so a Java `volatile` field becomes
   a plain D field, and translated bodies read and write it without atomics. That is a memory-model difference
   (JLS 17.4). Phase B's `members` must map it to `ProcessWord`/`ProcessSlot` storage (O8's table) or refuse it.
2. **Duplicated tables:**
   - D keywords: `accessors.go` `dKeywords` and `body/expr.go` `dKeywords`;
   - digit grouping: `beans.go` `groupDigits` and `body/literal.go` `groupDigits`;
   - primitive spellings: `accessors.go` `primitives` and `body/types.go` `PrimD`.

   Section 3 makes each one a single table.
3. **Two literal spellers.** Declarations go through `beans.go` `LiteralText`, which takes decimal literals only and
   copies string literals' escapes as written. Bodies go through `body/literal.go`, which re-spells from the value.
   FIR prints both from javac's constant values.
4. **20 of 76 binding rows carry prose arguments,** so `resolveBinding` refuses them. Bindings v2 (§3) gives them
   structure.
5. **`buildable()` reads constructor rows from the type-row map, which holds no member rows** (porter-p4, left
   alone). Outside a batch, a hand-ported class is therefore never built as an oracle sample. **Fixed in B9**: the
   constructor's row comes from its repository's mapping. No committed golden records again, because a golden is
   reused while its body digest, receiver constructor and observers match, whatever the inputs. A fresh recording
   would now add an object sample to 12 of the 149 replayed bodies (`flint-porter tv --audit-inputs`): `new
   SecureRandom()` for AlgorithmParameterGenerator, KeyGenerator and KeyPairGenerator(Spi), `new Date()` for
   Timestamp, and `new NamedParameterSpec("a")` for EdECPublicKeySpec. Recording them again is a separate round.
6. **The batch fixpoint compiles D to learn what it just generated.** `Porter.Emit` re-derives and `baseFacts`
   describes generated bases through an overlay. porter-plan M3 measured 37 minutes for a whole Spring upstream,
   "mostly the compile-check rounds that regenerate the batch", and the Go port keeps those rounds. B8 takes the
   facts from the IR.
7. **B25 lowers `instanceof` to `cast(T) x`.** Each target type is a `_d_cast!T` instance, and for a new type in a
   first-sorted leaf that is the first-object hazard. O1 and O10 replace it with an exact check on final classes.

## Coordinator decisions (2026-12-03)

1. **O1 in library mode never finalizes open public API.** A public or protected class or method that Java leaves
   non-final stays virtual, because Spring users subclass framework types (ADR-030, drop-in). O1 finalizes only:
   - what Java makes `final`;
   - private and package-private members;
   - effectively final classes (no constructor reachable outside their package).

   Closed-world finalization and devirtualization run in **app mode** at `flint build`, where Flint AOT knows every
   subclass.
2. **Flint AOT generates subclasses** (AOP proxies for `@Transactional`, `@Cacheable`, `@Async`, `@Retryable`,
   `@PreAuthorize` and `@Validated`; plan section 1). App-mode O1 counts them as part of the closed world. Library
   mode is unaffected under decision 1.
3. **The Flint port's wall-time bound is ≤ 1.0× the Go compiler's whole-JDK time.** The port is a showcase of
   Flint against Go, so it may not be slower.
4. **`volatile` is a Phase B priority.** Java `volatile` fields come out as plain D fields today (`deriveFields`,
   skeleton.go). Eight generated JDK types are affected, all publish-once or benign-race patterns:
   - the `spi` holders of KeyFactory, KeyPairGenerator, KeyGenerator and SecretKeyFactory;
   - PermissionCollection.readOnly;
   - SSLContext.defaultContext;
   - DateFormatSymbols.cachedHashCode;
   - KeyStore.

   Practical risk is low, but it doesn't match the memory model. B3 declares them on conc's
   ProcessSlot/ProcessWord, B4 lowers their reads and writes to atomic loads and stores, and the eight types
   regenerate. **Status (B11a, 1.20):** the lowering is B46; the ProcessWord fields land
   (PermissionCollection.readOnly), the ProcessSlot ones wait for a cap decision (`ir.AtomicSlots`).
