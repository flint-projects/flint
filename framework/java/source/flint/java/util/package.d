/++
`java.util` as Spring's APIs expose it (rulebook R5, R10, R11).

$(UL
    $(LI `Optional!T` is a struct with Java's methods (R5).)
    $(LI `Collection!T`, `List!T`, `Set!T` and `Map!(K, V)` are interfaces with Java's methods, implemented by
        `ArrayList`, `HashSet`, `LinkedHashSet`, `HashMap` and `LinkedHashMap` (R10). Every collection also
        implements the erased, non-template `RawCollection` or `RawMap`, so descriptor-driven engines (message
        conversion, validation, binding) walk them without a template instance per element type
        (ADR-030 section 5).)
    $(LI Element equality is D's `==`, which `mixin JavaObject` maps to `equals` (R11); hashing is `toHash`.)
)

Deviations, listed in the rulebook: `HashMap` and `HashSet` iterate in insertion order (Java leaves the order
unspecified), `keySet`, `values` and `entrySet` return snapshots rather than live views, and `Map.get` of a missing
key returns `V.init` (null for references and strings). `List!int` names its index removal `removeAt`, because
`remove(int)` would collide with `remove(T)`.
+/
module flint.java.util;

@safe:

public import flint.java.util.calendar : Calendar, GregorianCalendar;
public import flint.java.util.date : Date;
public import flint.java.util.timezone : SimpleTimeZone, TimeZone;

public import flint.java.util.nosuchelementexception;
public import flint.java.util.concurrentmodificationexception;
public import flint.java.util.objects;
public import flint.java.util.optional;
public import flint.java.util.rawcollection;
public import flint.java.util.rawmap;
public import flint.java.util.iterator;
public import flint.java.util.comparator;
public import flint.java.util.collection;
public import flint.java.util.sequencedcollection;
public import flint.java.util.list;
public import flint.java.util.set;
public import flint.java.util.sequencedset;
public import flint.java.util.abstractcollection;
public import flint.java.util.abstractset;
public import flint.java.util.abstractlist;
public import flint.java.util.arraylist;
public import flint.java.util.hashset;
public import flint.java.util.linkedhashset;
public import flint.java.util.mapentry;
public import flint.java.util.map;
public import flint.java.util.sequencedmap;
public import flint.java.util.hashmap;
public import flint.java.util.linkedhashmap;
public import flint.java.util.collections;
public import flint.java.util.arrays;
public import flint.java.util.properties;
public import flint.java.util.locale;
