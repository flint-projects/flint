// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import core.stdc.stdio : printf;
import flint.java.text.normalizer : Normalizer;

@safe:

// The package's size probe: the NFC form of a run-time text.
int main(string[] args) @system
{
    const text = args.length > 1 ? args[1] : "é";
    printf("%d\n", cast(int) Normalizer.normalize(text, Normalizer.Form.NFC).length);
    return 0;
}
