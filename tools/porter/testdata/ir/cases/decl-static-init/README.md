# decl-static-init

B45 (static initializers, transitive emission): Positive: a public and a private static final of the class itself, each `new` of a constructor beside it with constant arguments, read by a body (a ProcessSlot published once by a getter, the value computed in a nested pure nothrow function). Pending (one each): an initializer that is a call, a primitive with a non-constant initializer, a class with a static initializer block, and a type whose DUB package lacks flint:conc (noSlot).
