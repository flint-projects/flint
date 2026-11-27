// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module messagedigest_control;

import core.stdc.stdio : fwrite, stdout;

pragma(mangle, "EVP_Q_digest") extern (C) private int digestOnce(void* context, const(char)* name,
        const(char)* properties, const(void)* input, size_t length, ubyte* output, size_t* outputLength);

int main(string[] arguments)
{
    const input = arguments.length > 1 ? arguments[1] : "abc";
    ubyte[16] output;
    size_t length;
    if (digestOnce(null, "MD5", null, input.ptr, input.length, output.ptr, &length) != 1 || length != output.length)
        return 1;
    return fwrite(output.ptr, 1, length, stdout) == length ? 0 : 1;
}
