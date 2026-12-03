// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors

/// The Normalizer engine's call into the pinned utf8proc (`utf8proc_map`). Applications never import ffi modules.
module flint.java.text.internal.normalization.ffi.utf8proc;

import core.stdc.stdlib : free;

@safe:

private extern (C) @system nothrow @nogc ptrdiff_t utf8proc_map(const(ubyte)* text,
        ptrdiff_t length, ubyte** destination, int options);

version (FlintNativeUtf8proc)
    private enum linked = true;
else
    private enum linked = false;

/// utf8proc's option bits (utf8proc.h).
enum int stable = 1 << 1, compat = 1 << 2, compose = 1 << 3, decompose = 1 << 4;

/// Whether this build links the pinned utf8proc.
enum bool utf8procLinked = linked;

// A negative size (invalid UTF-8, memory) or a missing library returns false.
// SAFETY: utf8proc reads the borrowed range within its length; the malloc'd output is copied, then freed on every path.
bool utf8procMap(scope const(char)[] text, int options, out string mapped) @trusted nothrow
{
    static if (linked)
    {
        if (text.length > ptrdiff_t.max)
            return false;
        ubyte* output;
        const size = utf8proc_map(cast(const(ubyte)*) text.ptr, cast(ptrdiff_t) text.length, &output, options);
        scope (exit)
            free(output);
        if (size < 0 || output is null)
            return false;
        mapped = (cast(const(char)*) output)[0 .. size].idup;
        return true;
    }
    else
        return false;
}
