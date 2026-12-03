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

public import flint.java.util.nosuchelementexception : NoSuchElementException;
public import flint.java.util.concurrentmodificationexception : ConcurrentModificationException;
public import flint.java.util.objects : Objects;
public import flint.java.util.optional : Optional;
public import flint.java.util.rawcollection : RawCollection;
public import flint.java.util.rawmap : RawMap;
public import flint.java.util.iterator : Iterator;
public import flint.java.util.comparator : Comparator, compareNatural, stableSort;
public import flint.java.util.collection : Collection;
public import flint.java.util.list : List;
public import flint.java.util.set : Set;
public import flint.java.util.abstractcollection : AbstractCollection;
public import flint.java.util.abstractlist : AbstractList;
public import flint.java.util.arraylist : ArrayList, isErasedElement, ErasedList, ErasedArrayList;
public import flint.java.util.hashset : HashSet, ErasedHashSet;
public import flint.java.util.linkedhashset : LinkedHashSet;
public import flint.java.util.mapentry : MapEntry;
public import flint.java.util.map : Map;
public import flint.java.util.hashmap : HashMap;
public import flint.java.util.linkedhashmap : LinkedHashMap;
public import flint.java.util.collections : Collections;
public import flint.java.util.arrays : Arrays;
public import flint.java.util.properties : Properties;
public import flint.java.util.locale : Locale;
