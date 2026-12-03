# flint.jtree/1: typed Java trees from the pinned javac

[ADR-037](../../adr/ADR-037-java-to-d-compiler.md) makes the porter a compiler whose front end is the pinned Temurin
21.0.13 `javac`. A javac plugin writes one deterministic JSON file per compilation unit after attribution and flow
analysis. The Go porter reads these files (`tools/porter/internal/jtree`) beside the tree-sitter trees.

## Producing the files

- **Plugin:** `tools/porter/javac-plugin/` (Java, public `com.sun.source` API only). Build it with the pinned javac:
  `tools/porter/javac-plugin/build.sh` writes `.flint/jtree-plugin/jtree.jar` (no Maven or Gradle).
- **As a plugin:** `javac -cp jtree.jar -Xplugin:"FlintJtree out=DIR root=DIR" -Xjcov ...`. `-Xjcov` keeps end
  positions. Diagnostics aren't visible to a plugin, so `errors` stays 0 in this mode.
- **Through the driver** (the corpus uses this): `java -cp jtree.jar flint.jtree.Main --out DIR --root DIR JOBS`.
  - It runs javac through its API, with end positions, and stops after flow analysis (`-XDshould-stop.*=FLOW`).
    Attribution therefore continues past errors, and no class files are written.
  - It records each unit's error diagnostics.
- **The corpus:** `python3 tools/porter/jtree_corpus.py --out .flint/jtree [--project P]` compiles the sources that
  `flint-porter --list-sources` reports.
  - **OpenJDK:** one package per javac task, as part of its module (`--patch-module`). The package's files are
    hard-linked into a directory that holds nothing else, so every other symbol comes from the pinned JDK image.
  - **Other upstreams:** one task per project, with every cached upstream's `src/main/java` on the source path.
- **Location:** a unit's file is `OUT/<source path relative to the API cache>.jtree.json`.
- **Determinism:** the same source and JDK always give the same bytes. Objects keep a fixed key order, members keep
  source order, and the file is ASCII (`\u` escapes).
- **Golden test:** `tools/porter/javac-plugin/testdata/golden/sample/` holds `Sample.java` and its golden output.
  Go's `TestPluginReproducesGolden` reruns the plugin when it is built and requires the same bytes.

## Conventions

- **Types** are written in Java source notation with fully qualified names: `java.util.List<java.lang.String>`,
  `int[]`, `? extends T`, `A&B` (intersection), `A|B` (union).
  - Member types of a parameterized type: `java.util.Map<K,V>.Entry<K,V>`.
  - A canonical name doesn't say where the package ends, so the unit's `binaries` maps every member type it names
    to its binary name (below).
  - Local and anonymous classes use their binary name: `sample.Sample$1`.
  - Type variables use their simple name.
  - A captured wildcard is `capture`, `capture extends B` or `capture super B`. Its own recursive bound is cut at
    the second occurrence. javac's own `toString` numbers captures by hash code, which isn't deterministic.
  - Type annotations are dropped. `<error>` marks an erroneous type.
- **Erased types** (`params` of a method reference) are the erasure in the same notation. A type variable erases to
  its first bound.
- **Positions:** `p` is `[start, end]` in UTF-16 code units from the start of the file, as javac counts them. It is
  -1 where javac has none.
  - `line` is the 1-based line of a declaration's start: its first modifier or annotation. That is the line the C
    helper's `--describe` and `--bodies` key declarations by.
  - `n` is the offset of a node's **name token**: the method name of a call, the simple class name of `new`, the
    member name of a select, the identifier itself, and `this`/`super` for `this(...)`/`super(...)`. The Go porter
    matches tree-sitter nodes to jtree nodes through this offset.
- **`implicit: true`** marks a node javac made up, which has no end position: an implicit `super()`, a default
  constructor, enum members.
- **Constants** (`const`) are always strings. The file is ASCII, so a Java string's UTF-16 units are `\u` escapes,
  and a lone surrogate is a lone `\ud800`-style escape. Go's JSON decoder would replace it with U+FFFD, so the Go
  reader decodes `const` itself (`jtree.Str`, `UTF16`).
  - Integral and floating values use Java's `toString`.
  - A `char` is its UTF-16 code as a decimal number. A `boolean` is `true` or `false`. A `String` is the string.
  - Only compile-time constant expressions (JLS 15.29) of primitive or String type carry one. Fields take theirs
    from javac. Expressions are folded with Java's own arithmetic.

## Unit

| Key | Value |
|---|---|
| `schema` | `"flint.jtree/1"` |
| `source` | source path relative to the cache (or the driver's `--root`) |
| `module`, `package` | the unit's module (`""` when unnamed) and package |
| `endPositions` | whether javac kept end positions (always true through the driver) |
| `incomplete` | javac stopped before analyzing every top-level class |
| `errors`, `diagnostics` | javac's errors against this unit: `line`, `col`, `code`, `message` |
| `errorTypes` | erroneous types met while writing the trees |
| `binaries` | canonical name → binary name (`java.util.Map.Entry` → `java/util/Map$Entry`) of every member type the unit names, corpus or not, where the two differ; sorted |
| `types` | the top-level type declarations |

A unit is **clean** when `errors` and `errorTypes` are 0 and it is complete. The porter cross-checks clean units only.

## Declarations

- **Type** (`k`: `class`, `interface`, `enum`, `record`, `annotation_type`):
  - `name` (canonical), `binary` (`java/util/Map$Entry`), `nesting` (`top_level`, `member`, `local`, `anonymous`);
  - `line`, `p`, `flags` (modifiers in `javax.lang.model.element.Modifier` order);
  - `typeParams` (`name`, `bounds`), `super`, `interfaces`;
  - `members` in source order;
  - local and anonymous classes add `captures` and `capturesThis` (below).
- **`method` / `ctor`:**
  - `name` (`<init>` for constructors), `line`, `p`, `implicit`, `origin`, `flags`, `default`, `varargs`;
  - `origin` is `mandated` (or `synthetic`) when javax.lang.model's `Elements.getOrigin` says the member isn't
    explicit: a default constructor, a record's canonical constructor;
  - `desc` is the JVM descriptor of the declaration's erasure. It never has synthetic outer-instance parameters;
  - `sig` is the generic signature: `<T extends java.lang.Comparable<? super T>>(T[])void`;
  - `typeParams`, `params` (`var` nodes), `ret`, `throws`, `defaultValue` (annotation elements);
  - `body`, a `block`.
- **Members javac declares with no tree in the class body** follow the source's members, in javac's order: an
  enum's `values()` and `valueOf(String)` (JLS 8.9.3), and a record's accessors, `equals`, `hashCode` and
  `toString` (JLS 8.10.3). Each is a `method` with `implicit`, `origin: "mandated"`, the class's `line`, no `p` and
  no body; its `params` are `var` nodes with `implicit`, `name`, `flags` and `t`.
- **`field` / `enum_constant`:** `name`, `line`, `p`, `flags`, `t`, `desc` (the JVM descriptor of the field's
  erasure), `const`, and `init`, the initializer expression.
- **`initializer`:** `static`, `line`, `p`, `body`.

## Statements

| `k` | Keys |
|---|---|
| `block` | `stmts` |
| `local` | `name`, `t`, `flags`, `inferredType` (`var`), `init` |
| `expr` | `x` |
| `if` | `c`, `then`, `else` |
| `while`, `do` | `c`, `body` |
| `for` | `inits`, `c`, `update` (`expr` statements), `body` |
| `foreach` | `var`, `x`, `over` (`array` or `iterable`), `conv` (array element to variable), `body` |
| `labeled` | `label`, `body` |
| `switch` | `x` (the selector, with `conv` when it unboxes), `cases` |
| `case` | `labels` (expressions, patterns, `default`), `guard`, `arrow`, `body` (arrow form) or `stmts` |
| `sync` | `lock`, `body` |
| `try` | `resources` (`local` or expressions), `body`, `catches` (`catch`: `param`, `body`), `finally` |
| `return`, `throw`, `yield` | `x` |
| `break`, `continue` | `label` |
| `assert` | `c`, `detail` |
| `local_class` | `decl`, a type declaration |
| `empty` | (none) |

## Expressions

Every expression has `t`, its static type after attribution. It may have `conv`, the conversions its context applies
to it, and `const`.

**Conversions** (`conv`), in order:
- `unbox:<prim>`, `box:<Boxed>`;
- `widen:<prim>` and `narrow:<prim>` for primitives;
- `string`, string conversion in concatenation.

The contexts:
- assignment and initializers convert to the variable's type;
- invocation converts to the parameter type after inference. Varargs elements convert to the component type;
- return converts to the method's or lambda's result. `yield` and arrow-case bodies convert to the switch's type;
- conditions unbox to `boolean`;
- array indexes and dimensions promote to `int`;
- binary and unary numeric promotion apply;
- the branches of `?:` convert to the conditional's type;
- a compound assignment converts its right operand to the operation type. Its own `conv` gives the variable's
  unboxing or widening into `opType` and the implicit cast back.

| `k` | Keys |
|---|---|
| `literal` | `lit`: `int`, `long`, `float`, `double`, `boolean`, `char`, `string`, `null` |
| `ident` | `name`, `n`, `sym`, `via` (fields: `static`, `this`, `outer:<class>`) |
| `select` | `x` (qualifier), `name`, `n`, `sym` |
| `this`, `super` | (only `t`) |
| `parens` | `x` |
| `call` | below |
| `new` | below |
| `new_array` | `dims`, `elems` |
| `lambda` | `fn`, `params`, `bodyKind` (`expression`/`statement`), `body`, `captures`, `capturesThis` |
| `mref` | `name`, `fn`, `kind`, `target`, `recv` (bound and super) or `qualifier` (the type), `typeArgs` |
| `assign` | `lhs`, `rhs` |
| `compound` | `op`, `opClass`, `opType` (`java.lang.String` for a String `+=`), `lhs`, `rhs`, `conv` |
| `binary` | `op`, `opClass` (`numeric`, `boolean`, `shift`, `string`, `reference`), `opType` (`java.lang.String` for concatenation, `java.lang.Object` for reference `==`/`!=`: javac's operator compares two Objects), `l`, `r` |
| `unary` | `op` (`-`, `+`, `~`, `!`, `++`, `--`, `post++`, `post--`), `x` |
| `cond` | `c`, `a`, `b` |
| `instanceof` | `x`, `type` or `pattern` (`binding` with `var`, `record_pattern` with `type` and `nested`) |
| `cast` | `type`, `cast`, `x` |
| `index` | `a`, `i` |
| `switch_expr` | `x`, `cases` |
| `type` | a type in expression position (`int[]` of `int[].class`) |
| `error` | an erroneous tree |

**`cast`** is one of:
- `identity`, `widen` or `narrow` (primitives);
- `box` or `unbox`;
- `upcast` (always succeeds);
- `unchecked` (succeeds by erasure);
- `downcast` (checked at run time).

**`sym`** is the symbol a name resolves to:
- `kind`: `field`, `enum_constant`, `local_variable`, `parameter`, `exception_parameter`, `resource_variable`,
  `binding_variable`, `class`, `interface`, `enum`, `record`, `package`, `method`, and others;
- fields: `owner` (the **declaring** class, so an inherited field names its superclass), `name`, `t`, `desc` (the
  JVM descriptor of the field's erasure: a field typed by a bounded type variable erases to the bound), `static`,
  `final`;
- locals: `name`, `t`, and `decl`, the declaration's start offset;
- methods: `ref`.

**`call`:**
- `name`, `n`;
- `recv`, the qualifier, when written;
- `via` for an unqualified call: `static`, `this` or `outer:<class>`;
- `ctorCall` (`this` or `super`) for an explicit constructor invocation;
- `callee`, the chosen method:
  - `owner` (the declaring type), `name`, `desc`;
  - `params` (erased);
  - `static`, `varargs` (declared), `interface`;
- `dispatch`:
  - `static`;
  - `virtual`;
  - `interface`;
  - `super` (`super.m()`, `I.super.m()`);
  - `special` (private methods, constructors, `this(...)`, `super(...)`);
- `varargs`: this call passes its trailing arguments as the array's elements;
- `itype`, the instantiated method type after inference: `(java.lang.String)java.util.List<java.lang.String>`;
- `typeArgs`, the explicit type arguments;
- `inferred`, the method's own type variables solved from `itype` (or the explicit arguments);
- `args`.

**`new`:**
- `n`, `class` (the instantiated type; for an anonymous class, its direct supertype), `outer` (`outer.new C()`);
- `callee` (for an anonymous class, the supertype's constructor its constructor forwards to), `dispatch`
  (`special`), `varargs`;
- `args`;
- `body`, an anonymous class's declaration.

**`fn`** (lambda and method reference targets):
- `iface`, the functional interface type;
- `method`, its single abstract method (a `callee` record);
- `mtype`, that method's type as a member of `iface`, when javac can give it for a wildcard-free target.

**`mref` `kind`:** `static`, `bound` (`expr::m`), `unbound` (`Type::m`), `super`, `ctor` or `array_ctor`. `target` is
the referenced method or constructor.

**Captures:** `captures` lists the enclosing locals and parameters a lambda, local class or anonymous class reads,
each with `name`, `t` and `decl`. `capturesThis` says whether it uses the enclosing instance: `this`, `super`, or an
unqualified instance member.

## Reading it in Go

`tools/porter/internal/jtree`:
- `Read` and `Parse` check the schema. `Unit.MemberIn(line, name)` finds a member as the helper keys it.
- `Lex` and `Align` give each tree-sitter identifier leaf its token offset: the k-th leaf spelled S takes the k-th
  token spelled S. A spelling whose counts differ is never guessed.
- `NewIndex` maps name offsets to nodes.
- `Erasure` erases a schema type.

With `flint-porter --jtree DIR [--jtree-report FILE]`, the body translator's type decisions are cross-checked
against the typed tree. The checked decisions are:
- each chosen overload;
- each name read as a local or a field;
- each typed name, field access, call and object creation.

The output stays byte-identical, and the report (`flint.jtree-check/1`) lists every disagreement by category.
