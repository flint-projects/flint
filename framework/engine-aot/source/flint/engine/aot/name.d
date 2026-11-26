/++
Canonical type names: the strings Flint AOT writes into generated tables and the runtime compares.

A type's name is `__traits(fullyQualifiedName, T)` as DMD prints it. LDC prints a template instance with its
eponymous member repeated (`app.Opt!(Owner).Opt` for DMD's `app.Opt!(Owner)`), so `typeNameOf` removes that
suffix and both compilers agree with the generator.
+/
module flint.engine.aot.name;

@safe:

/// The canonical fully qualified name of `T`, as generated tables spell it.
template typeNameOf(T)
{
    enum string typeNameOf = canonicalTypeName(__traits(fullyQualifiedName, T));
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
