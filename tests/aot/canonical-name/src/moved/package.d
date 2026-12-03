/// The public module: it re-exports the moved types, so their canonical names still reach them.
module moved;

public import moved.internal.leaf : Box, DerivedService, MovedService, Payload;
