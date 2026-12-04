# volatile

B46 (decision 4): Positive: a volatile reference field written in the constructor and by a setter (its accesses wait while ir.AtomicSlots is off: the B4 refusal), a volatile boolean written true and read (ProcessWord set, get() != 0), a volatile int read (cast(int) get()), a volatile long read and written; none of them pure. Refusals (one pending member each): ++ and += on a volatile int (read-modify-write), an assignment of a volatile used as a value.
