// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
module messagedigest_probe;

import core.stdc.stdio : fwrite, stdout;
import flint.java.security.messagedigest : MessageDigest;

int main(string[] arguments)
{
    const input = arguments.length > 1 ? arguments[1] : "abc";
    const output = MessageDigest.getInstance("MD5").digest(cast(const(byte)[]) input);
    return fwrite(output.ptr, 1, output.length, stdout) == output.length ? 0 : 1;
}
