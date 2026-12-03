// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
// The utf8proc work the Normalizer probe links, called directly: the probe's cap measures only Flint's part.
module normalize_control;

import core.stdc.stdlib : free;

extern (C) private ptrdiff_t utf8proc_map(const(ubyte)* text, ptrdiff_t length, ubyte** destination, int options);

int main(string[] args) @system
{
    const text = args.length > 1 ? args[1] : "é";
    ubyte* output;
    const size = utf8proc_map(cast(const(ubyte)*) text.ptr, cast(ptrdiff_t) text.length, &output, (1 << 1) | (1 << 3));
    free(output);
    return size > 0 ? 0 : 1;
}
