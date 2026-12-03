# decl-types-hazard

types: @Nullable gives R5's Nullable!string and a value kind's Nullable!(T); a nested type may not use its outer type's parameter (R13 hoists it); ? extends B is B; a wildcard of a mapped generic type is its parameter's bound (R27).
