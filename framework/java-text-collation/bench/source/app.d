// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import core.stdc.stdio : printf;
import flint.java.text.collator : Collator;
import flint.java.util.locale : Locale;

@safe:

// The package's size probe: the root collator of a locale chosen at run time, comparing two run-time strings.
int main(string[] args) @system
{
    auto collator = Collator.getInstance(Locale.of(args.length > 1 ? args[1] : "en"));
    const result = collator.compare(args.length > 2 ? args[2] : "abc", args.length > 3 ? args[3] : "ABC");
    printf("%d\n", result);
    return 0;
}
