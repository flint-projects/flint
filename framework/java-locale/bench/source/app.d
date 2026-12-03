// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import core.stdc.stdio : printf;
import flint.java.util.internal.locale.provider : LocaleId, decimalFormatSymbolsData, numberPatterns;

@safe:

// The package's size probe: the number data of a locale chosen at run time.
int main(string[] args) @system
{
    const id = LocaleId(args.length > 1 ? args[1] : "en", null, args.length > 2 ? args[2] : "US");
    const symbols = decimalFormatSymbolsData(id, null);
    const patterns = numberPatterns(id, null);
    printf("%.*s %.*s\n", cast(int) symbols[0].length, symbols[0].ptr, cast(int) patterns[0].length, patterns[0].ptr);
    return 0;
}
