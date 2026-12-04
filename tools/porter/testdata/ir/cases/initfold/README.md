# initfold

CL32 (the whole-library compile's instance initializers, `ir.FoldInstanceInitializers`): Positive: a field
initializer that isn't a literal (`-1`, `Double.POSITIVE_INFINITY`, `new int[2]`) and an instance initializer block
with a local of its own run in both constructors that call super (implicitly or explicitly), after the super call,
with the block's local renumbered past the constructor's parameters; javac's default constructor of `Plain` receives
`limit = 10` and becomes an ordinary constructor. Hazard: the constructor that delegates to `this(...)` gets nothing
(Java runs the initializers once, in the delegated one), and `on = false`, the zero default, is dropped.
