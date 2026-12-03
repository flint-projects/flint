# generics

B7 (R27 bodies): Positive: a type variable's local (B43), an array of it, a member template's own parameter, a mapped generic type's local as its template instance, an own call with a type-variable argument. Refusals (one pending member each): an instanceof of a parameterized type, an unchecked cast to a type variable, a raw generic parameter (a declaration refusal), a type variable stored into Java's Object[] (R23 Any[]), explicit type arguments.
