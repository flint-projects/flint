/++
Canonical type names: the strings Flint AOT writes into generated tables and the runtime compares.

A type's name is `__traits(fullyQualifiedName, T)` as DMD prints it. LDC prints a template instance with its
eponymous member repeated (`app.Opt!(Owner).Opt` for DMD's `app.Opt!(Owner)`), so `typeNameOf` removes that
suffix and both compilers agree with the generator.
+/
module flint.engine.aot.name;

@safe:

/// One moved class at run time: its D name (`typeid(T).name`) and the canonical name it keeps.
struct CanonicalEntry
{
    /// `typeid(T).name`: the declaring module's fully qualified name, nesting included.
    string name;
    /// The `@CanonicalName`.
    string canonical;
}

/++
`@CanonicalName("flint.java.lang.IllegalArgumentException")`: the name `typeNameOf` and Flint AOT give a type
declared outside the module its name belongs to, such as a type moved into an internal leaf module, so that its
name, descriptors and displays do not change when it moves. It applies to a non-template class, struct or interface
that declares it directly; subclasses do not inherit it. The name must be a dotted D name that still reaches the
type, normally its public module, which re-exports it.

A template instance keeps its `__traits(fullyQualifiedName)` spelling, arguments included: `Optional!Moved` names the
moved type by its declaring module, not by its `@CanonicalName`. Generated tables spell instances the same way, so
lookups agree; only the displayed text differs.
+/
struct CanonicalName
{
    /// The fully qualified name the type keeps.
    string name;
}

/// The canonical fully qualified name of `T`, as generated tables spell it: its `@CanonicalName` when it declares
/// one, else its fully qualified name.
template typeNameOf(T)
{
    static if ((is(T == class) || is(T == struct) || is(T == interface)) && !is(T == X!Args, alias X, Args...))
    {
        static foreach (attribute; __traits(getAttributes, T))
        {
            static assert(!is(attribute == CanonicalName), "@CanonicalName on " ~ __traits(fullyQualifiedName,
                    T) ~ " needs the name: @CanonicalName(\"pkg.Type\")");
            static if (is(typeof(attribute) == CanonicalName))
            {
                // A function-local type's typeid name carries the function's mangling: no canonical name can match it.
                static assert(__traits(isModule, __traits(parent, T)) || is(__traits(parent, T)),
                        "@CanonicalName on " ~ __traits(fullyQualifiedName,
                            T) ~ ": a type declared inside a function cannot keep a canonical name");
                // A public import re-exports under the same identifier, so the name must end with it.
                static assert(simpleTypeName(attribute.name) == __traits(identifier, T),
                        "@CanonicalName(\"" ~ attribute.name ~ "\") must end with " ~ __traits(identifier, T));
                static assert(isDottedName(attribute.name),
                        "@CanonicalName(\"" ~ attribute.name ~ "\") on " ~ __traits(fullyQualifiedName,
                            T) ~ " is not a dotted D name");
                private enum string declared = attribute.name; // a second @CanonicalName fails here
            }
        }
    }
    static if (is(typeof(declared) == string))
        enum string typeNameOf = declared;
    else static if (namesInstance(__traits(fullyQualifiedName, T)))
        enum string typeNameOf = renameTemplates(canonicalTypeName(__traits(fullyQualifiedName, T)), templateRenames!T);
    else
        enum string typeNameOf = canonicalTypeName(__traits(fullyQualifiedName, T));
}

/++
The `@CanonicalName` of the template that `T` instantiates, or null (also for a `T` that is no template instance). A
template declares it like a type does (`@CanonicalName("flint.java.util.List") interface List(T)`), and every instance
then spells the template by that name: `typeNameOf!(List!Owner)` is `flint.java.util.List!(app.Owner)` wherever `List`
is declared. The arguments keep the compiler's spelling, except that templates in them are renamed the same way. Each
overload of a constrained template declares the same name. The attribute is read from the instance, which names one
declaration, not from the template, which may be an overload set.
+/
template canonicalTemplateNameOf(T)
{
    static if (is(T == X!Args, alias X, Args...) && (is(T == class) || is(T == struct) || is(T == interface)))
    {
        static foreach (attribute; __traits(getAttributes, T))
        {
            static assert(!is(attribute == CanonicalName), "@CanonicalName on " ~ __traits(fullyQualifiedName,
                    X) ~ " needs the name: @CanonicalName(\"pkg.Type\")");
            static if (is(typeof(attribute) == CanonicalName))
            {
                static assert(simpleTypeName(attribute.name) == __traits(identifier, X),
                        "@CanonicalName(\"" ~ attribute.name ~ "\") must end with " ~ __traits(identifier, X));
                static assert(isDottedName(attribute.name),
                        "@CanonicalName(\"" ~ attribute.name ~ "\") on " ~ __traits(fullyQualifiedName,
                            X) ~ " is not a dotted D name");
                private enum string declared = attribute.name; // a second @CanonicalName fails here
            }
        }
    }
    static if (is(typeof(declared) == string))
        enum string canonicalTemplateNameOf = declared;
    else
        enum string canonicalTemplateNameOf = null;
}

// The [declared, canonical] template names to rename in `T`'s spelling: its own template's and those of the templates
// in its arguments, elements and qualifiers.
private template templateRenames(T)
{
    static if (is(T == immutable U, U) || is(T == shared U, U) || is(T == const U, U) || is(T == inout U, U))
        enum string[2][] templateRenames = templateRenames!U;
    else static if (is(T == V[K], V, K))
        enum string[2][] templateRenames = templateRenames!V ~ templateRenames!K;
    else static if (is(T == E[], E) || is(T == E[n], E, size_t n) || (is(T == E*, E) && !is(T == function)))
        enum string[2][] templateRenames = templateRenames!E;
    else static if (is(T == X!Args, alias X, Args...))
    {
        static if (canonicalTemplateNameOf!T.length)
        {
            private enum declaredName = templateDeclarationName(__traits(fullyQualifiedName, X));
            enum string[2][] own = [[declaredName, canonicalTemplateNameOf!T]];
        }
        else
            enum string[2][] own = null;
        enum string[2][] templateRenames = own ~ argumentRenames!Args;
    }
    else
        enum string[2][] templateRenames = null;
}

private template argumentRenames(Args...)
{
    static if (Args.length == 0)
        enum string[2][] argumentRenames = null;
    else static if (is(Args[0]))
        enum string[2][] argumentRenames = templateRenames!(Args[0]) ~ argumentRenames!(Args[1 .. $]);
    else
        enum string[2][] argumentRenames = argumentRenames!(Args[1 .. $]);
}

// A template's qualified name without its parameter list: DMD writes `a.b.T(U, V)`.
private string templateDeclarationName(string name) pure nothrow @nogc
{
    foreach (i, c; name)
    {
        if (c == '(')
            return name[0 .. i];
    }
    return name;
}

/++
`name` with each template instance `from!` spelled `to!`, for each [from, to] pair: only where `from` starts a
qualified name (not inside a longer identifier or after another qualifier). Used at compile time by `typeNameOf`.
+/
string renameTemplates(string name, scope const string[2][] renames) pure nothrow
{
    foreach (ref rename; renames)
    {
        const from = rename[0];
        string result;
        size_t copied;
        size_t i;
        while (i + from.length < name.length)
        {
            const starts = i == 0 || !(isIdentifierChar(name[i - 1]) || name[i - 1] == '.');
            if (starts && name[i + from.length] == '!' && name[i .. i + from.length] == from)
            {
                result ~= name[copied .. i] ~ rename[1];
                i += from.length;
                copied = i;
            }
            else
                i++;
        }
        if (copied)
            name = result ~ name[copied .. $];
    }
    return name;
}

/// Whether `name` is two or more D identifiers joined by dots: what a `@CanonicalName` must be.
bool isDottedName(string name) pure nothrow @nogc
{
    size_t segments;
    size_t start;
    foreach (i; 0 .. name.length + 1)
    {
        if (i < name.length && name[i] != '.')
        {
            const c = name[i];
            const letter = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_';
            if (!letter && !(c >= '0' && c <= '9' && i > start))
                return false;
            continue;
        }
        if (i == start)
            return false;
        ++segments;
        start = i + 1;
    }
    return segments >= 2;
}

/// The fully qualified name of the module declaring `T`, at compile time.
template moduleNameOf(alias T)
{
    // A template instance's eponymous member resolves back to the instance; walk from the template instead.
    static if (is(T == X!Args, alias X, Args...))
        enum string moduleNameOf = moduleNameOf!X;
    else static if (__traits(isModule, __traits(parent, T)))
        enum string moduleNameOf = __traits(fullyQualifiedName, __traits(parent, T));
    else
        enum string moduleNameOf = moduleNameOf!(__traits(parent, T));
}

/++
Spring's `ClassUtils.getShortName`: `T`'s name without its module, with enclosing types kept (`Outer.Inner`), and
template arguments as `typeNameOf` spells them. `simpleTypeName` keeps only the last segment.
+/
template shortTypeNameOf(T)
{
    static if (is(T == X!Args, alias X, Args...) && canonicalTemplateNameOf!T.length)
    {
        // The canonical template's own identifier starts the short name: its qualifier is all that is cut.
        private enum size_t qualifier = canonicalTemplateNameOf!T.length - __traits(identifier, X).length;
        enum string shortTypeNameOf = typeNameOf!T[qualifier .. $];
    }
    else static if (typeNameOf!T != canonicalTypeName(__traits(fullyQualifiedName, T)))
        enum string shortTypeNameOf = simpleTypeName(typeNameOf!T); // a @CanonicalName: its last segment
    else
        enum string shortTypeNameOf = typeNameOf!T[moduleNameOf!T.length + 1 .. $];
}

/// Remove LDC's repeated eponymous members from template instance names, at any depth:
/// `a.B!(C).B` becomes `a.B!(C)`, `a.L!string.L` becomes `a.L!string`, and `a.M!(string, a.O!(int).O).M` becomes
/// `a.M!(string, a.O!(int))`.
string canonicalTypeName(string name) pure nothrow
{
    // Most names name no template instance: nothing to remove, and nothing to allocate.
    if (!namesInstance(name))
        return name;
    Rebuilt rebuilt;
    string[32] owners; // the identifier owning each open '!(' (empty for a plain parenthesis)
    size_t depth;
    size_t i;
    while (i < name.length)
    {
        const c = name[i];
        if (c == '(')
        {
            if (depth == owners.length)
                return canonicalTypeNameSlow(name); // nested deeper than any real type name
            owners[depth++] = i > 0 && name[i - 1] == '!' ? identifierBefore(name, i - 1) : null;
            i++;
        }
        else if (c == ')' && depth)
            i = rebuilt.skip(name, i + 1, skipRepeated(name, i + 1, owners[--depth]));
        else if (c == '!' && i + 1 < name.length && isIdentifierChar(name[i + 1]))
        {
            const owner = identifierBefore(name, i);
            size_t end = i + 1;
            while (end < name.length && isIdentifierChar(name[end]))
                end++;
            i = rebuilt.skip(name, end, skipRepeated(name, end, owner));
        }
        else
            i++;
    }
    return rebuilt.finish(name);
}

private bool namesInstance(string name) pure nothrow @nogc
{
    foreach (c; name)
        if (c == '!')
            return true;
    return false;
}

/++
A copy of a name that is made only once something is removed: `name[copied .. i]` is still owed to `result`.

The first removal keeps the text before it as a slice of `name`, not a copy. When nothing follows the last removal
(LDC's usual `a.B!int.B`, whose repeated member ends the name), `finish` returns that slice: no allocation. A later
append copies, since the slice does not end its block, so the result is always correct.
+/
private struct Rebuilt
{
    string result;
    size_t copied;
    bool changed;

    /// Keep `name[copied .. keepEnd]` and drop `name[keepEnd .. after]`; returns `after`.
    size_t skip(string name, size_t keepEnd, size_t after) pure nothrow
    {
        if (after != keepEnd)
        {
            result = changed ? result ~ name[copied .. keepEnd] : name[0 .. keepEnd];
            copied = after;
            changed = true;
        }
        return after;
    }

    string finish(string name) pure nothrow
    {
        if (!changed)
            return name;
        return copied == name.length ? result : result ~ name[copied .. $];
    }
}

/// `canonicalTypeName` for a name nested more than 32 parentheses deep (one character at a time).
private string canonicalTypeNameSlow(string name) pure nothrow
{
    string result;
    string[] templates; // the identifier owning each open '!(' (empty for a plain parenthesis)
    size_t i;
    while (i < name.length)
    {
        const c = name[i];
        if (c == '(')
        {
            templates ~= i > 0 && name[i - 1] == '!' ? identifierBefore(name, i - 1) : null;
            result ~= c;
            i++;
        }
        else if (c == ')' && templates.length)
        {
            const owner = templates[$ - 1];
            templates = templates[0 .. $ - 1];
            result ~= c;
            i = skipRepeated(name, i + 1, owner);
        }
        else if (c == '!' && i + 1 < name.length && isIdentifierChar(name[i + 1]))
        {
            const owner = identifierBefore(name, i);
            size_t end = i + 1;
            while (end < name.length && isIdentifierChar(name[end]))
                end++;
            result ~= name[i .. end];
            i = skipRepeated(name, end, owner);
        }
        else
        {
            result ~= c;
            i++;
        }
    }
    return result;
}

/// The identifier ending just before `index`.
private string identifierBefore(string name, size_t index) pure nothrow @nogc
{
    size_t start = index;
    while (start > 0 && isIdentifierChar(name[start - 1]))
        start--;
    return name[start .. index];
}

/// `position`, moved past `.owner` when the name repeats the template's own name there.
private size_t skipRepeated(string name, size_t position, string owner) pure nothrow @nogc
{
    const end = position + 1 + owner.length;
    if (owner.length && end <= name.length && name[position] == '.' && name[position + 1 .. end] == owner
            && (end == name.length || !isIdentifierChar(name[end])))
        return end;
    return position;
}

private bool isIdentifierChar(char c) pure nothrow @nogc
{
    return c == '_' || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c >= 0x80;
}

/// The last component of a qualified name, ignoring template arguments: `a.b.Owner` gives `Owner`.
string simpleTypeName(string name) pure nothrow @nogc
{
    size_t depth, start;
    foreach (i, c; name)
    {
        if (c == '(')
            depth++;
        else if (c == ')')
        {
            if (depth)
                depth--;
        }
        else if (c == '.' && depth == 0)
            start = i + 1;
        else if (c == '!' && depth == 0)
            return name[start .. i];
    }
    return name[start .. $];
}

version (unittest)
{
    // Module-level fixtures: a type declared in a unittest block would have the test function as a parent.
    private struct ShortNameOuter
    {
        static struct Inner
        {
        }
    }

    private struct ShortNameTemplate(T)
    {
    }
}

unittest
{
    assert(moduleNameOf!ShortNameOuter == "flint.engine.aot.name");
    assert(shortTypeNameOf!ShortNameOuter == "ShortNameOuter");
    // The enclosing type stays, as ClassUtils.getShortName keeps Outer.Inner; simpleTypeName drops it.
    assert(shortTypeNameOf!(ShortNameOuter.Inner) == "ShortNameOuter.Inner");
    assert(simpleTypeName(typeNameOf!(ShortNameOuter.Inner)) == "Inner");
    assert(shortTypeNameOf!(ShortNameTemplate!int) == "ShortNameTemplate!int");
}

unittest
{
    assert(canonicalTypeName("app.t.Opt!(Owner).Opt") == "app.t.Opt!(Owner)");
    assert(canonicalTypeName("app.t.Opt!(Owner)") == "app.t.Opt!(Owner)");
    assert(canonicalTypeName("app.t.Map!(string, app.t.Opt!(int).Opt).Map") == "app.t.Map!(string, app.t.Opt!(int))");
    assert(canonicalTypeName("app.t.Opt!(Owner).Optional") == "app.t.Opt!(Owner).Optional");
    assert(canonicalTypeName("flint.java.util.List!string.List") == "flint.java.util.List!string");
    assert(canonicalTypeName("flint.java.util.List!string") == "flint.java.util.List!string");
    assert(canonicalTypeName("a.Map!(string, a.List!int.List).Map") == "a.Map!(string, a.List!int)");
    assert(canonicalTypeName("app.t.Opt!(Owner).Inner") == "app.t.Opt!(Owner).Inner");
    assert(canonicalTypeName("int") == "int" && canonicalTypeName("app.Owner[]") == "app.Owner[]");
    // Nothing to remove: the same slice back, with no allocation (by-type bean lookups ask for every bean).
    const plain = "app.petclinic.model.Owner";
    assert(canonicalTypeName(plain) is plain);
    const instance = "flint.java.util.List!(app.Owner)";
    assert(canonicalTypeName(instance) is instance);
    // Deeper than the fixed owner stack: the one-character-at-a-time path, with the same result.
    string deep = "x";
    foreach (_; 0 .. 40)
        deep = "a.L!(" ~ deep ~ ").L";
    string expected = "x";
    foreach (_; 0 .. 40)
        expected = "a.L!(" ~ expected ~ ")";
    assert(canonicalTypeName(deep) == expected);
    // A removal that ends the name returns a prefix of the same memory: no allocation (sol-template's runtime
    // dispatch normalizes typeid names on every boxed value).
    const trailing = "app.Inventor!int.Inventor";
    assert(canonicalTypeName(trailing) == "app.Inventor!int" && canonicalTypeName(trailing).ptr is trailing.ptr);
    const nested = "app.Inventor!(app.Place).Inventor";
    assert(canonicalTypeName(nested) == "app.Inventor!(app.Place)" && canonicalTypeName(nested).ptr is nested.ptr);
    // A removal before the end still copies, and appending to a prefix never writes into the original.
    const middle = "a.Map!(string, a.List!int.List).Map";
    assert(canonicalTypeName(middle) == "a.Map!(string, a.List!int)" && canonicalTypeName(middle).ptr !is middle.ptr);
    const kept = "app.Opt!(Owner).Opt.inner";
    assert(canonicalTypeName(kept) == "app.Opt!(Owner).inner" && kept == "app.Opt!(Owner).Opt.inner");
    assert(simpleTypeName("app.t.Owner") == "Owner" && simpleTypeName("app.t.Opt!(a.B)") == "Opt");
    assert(typeNameOf!int == "int" && typeNameOf!string == "string");
}

version (unittest)
{
    // A type as it would be after moving out of `flint.java.lang` into an internal leaf.
    @CanonicalName("flint.java.lang.MovedSample")
    private class MovedSample
    {
    }

    private class MovedSampleChild : MovedSample
    {
    }

    @CanonicalName("flint.java.lang.MovedRecord")
    private struct MovedRecord
    {
    }

    private struct CanonicalBox(T)
    {
    }

    // A template as it would be after moving out of `flint.java.util` into its own leaf.
    @CanonicalName("flint.java.util.MovedList")
    private class MovedList(T)
    {
    }

    @CanonicalName("flint.java.util.MovedOptional")
    private struct MovedOptional(T)
    {
    }
}

@("@CanonicalName on a template: every instance spells the template by its canonical name, at any depth")
unittest
{
    static assert(typeNameOf!(MovedList!int) == "flint.java.util.MovedList!int");
    static assert(shortTypeNameOf!(MovedList!int) == "MovedList!int");
    // The compiler spells a nested instance unqualified, so there is nothing to rename inside it.
    static assert(typeNameOf!(MovedList!(MovedOptional!string)) == "flint.java.util.MovedList!(MovedOptional!string)");
    // Arguments keep the compiler's spelling, not their own @CanonicalName.
    static assert(typeNameOf!(MovedOptional!MovedRecord) == "flint.java.util.MovedOptional!(MovedRecord)");
    static assert(typeNameOf!(CanonicalBox!(MovedList!int)) == "flint.engine.aot.name.CanonicalBox!(MovedList!int)");
    static assert(typeNameOf!(const(MovedList!int)[]) == "const(flint.java.util.MovedList!int)[]");
    static assert(typeNameOf!(MovedList!int[string]) == "flint.java.util.MovedList!int[string]");
    static assert(canonicalTemplateNameOf!(MovedList!int) == "flint.java.util.MovedList");
    static assert(canonicalTemplateNameOf!(CanonicalBox!int) is null);
    static assert(canonicalTemplateNameOf!(int) is null);
    // Only a whole qualified name is renamed.
    static immutable string[2][] renames = [["a.b.List", "x.List"]];
    assert(renameTemplates("a.b.List!int", renames) == "x.List!int");
    assert(renameTemplates("m.Map!(a.b.List!int, a.b.List!(c.D))", renames) == "m.Map!(x.List!int, x.List!(c.D))");
    assert(renameTemplates("aa.b.List!int", renames) == "aa.b.List!int");
    assert(renameTemplates("c.a.b.List!int", renames) == "c.a.b.List!int");
    assert(renameTemplates("a.b.Lists!int", renames) == "a.b.Lists!int");
    assert(renameTemplates("a.b.List", renames) == "a.b.List");
}

@("@CanonicalName: a moved type keeps its name; subclasses and template instances keep their own")
unittest
{
    static assert(typeNameOf!MovedSample == "flint.java.lang.MovedSample");
    static assert(shortTypeNameOf!MovedSample == "MovedSample");
    static assert(typeNameOf!MovedRecord == "flint.java.lang.MovedRecord");
    static assert(typeNameOf!MovedSampleChild == "flint.engine.aot.name.MovedSampleChild");
    static assert(typeNameOf!(CanonicalBox!int) == "flint.engine.aot.name.CanonicalBox!int");
    static assert(typeNameOf!int == "int");
    // A re-export (here an alias, as a public import gives) names the same type.
    alias Reexported = MovedSample;
    static assert(typeNameOf!Reexported == "flint.java.lang.MovedSample");
}

@("@CanonicalName must be a dotted D name")
unittest
{
    static assert(isDottedName("flint.java.lang.IllegalArgumentException") && isDottedName("a.b"));
    static assert(!isDottedName("Plain") && !isDottedName("a..b") && !isDottedName(".a.b")
            && !isDottedName("a.b.") && !isDottedName("a.1b") && !isDottedName("a.b-c") && !isDottedName(""));
    static assert(!__traits(compiles, typeNameOf!BadCanonical));
    static assert(!__traits(compiles, typeNameOf!RenamedCanonical));
    static assert(!__traits(compiles, typeNameOf!BareCanonical));
    @CanonicalName("flint.java.lang.LocalCanonical")
    static class LocalCanonical
    {
    }

    static assert(!__traits(compiles, typeNameOf!LocalCanonical));
}

version (unittest)
{
    @CanonicalName("BadCanonical")  // ends with its identifier, but is one segment
    private class BadCanonical
    {
    }

    // A public import cannot rename: the canonical module could not reach it.
    @CanonicalName("flint.java.lang.OtherName")
    private class RenamedCanonical
    {
    }

    // The type, not an instance: no name given.
    @CanonicalName
    private class BareCanonical
    {
    }
}
