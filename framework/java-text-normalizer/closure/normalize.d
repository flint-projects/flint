// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
// Links what normalizing a run-time text costs.
module normalize_probe;

import flint.java.text.normalizer : Normalizer;

@safe:

int main(string[] args)
{
    const text = args.length > 1 ? args[1] : "é";
    return Normalizer.normalize(text, Normalizer.Form.NFC).length > 0 ? 0 : 1;
}
