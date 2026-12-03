// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import core.stdc.stdio : printf;
import flint.java.text.breakiterator : BreakIterator;
import flint.java.util.locale : Locale;

@safe:

// The package's size probe: the word boundaries of a run-time text.
int main(string[] args) @system
{
    auto words = BreakIterator.getWordInstance(Locale.of(args.length > 2 ? args[2] : "en"));
    words.setText(args.length > 1 ? args[1] : "Hello, world.");
    int count;
    for (int p = words.first(); p != BreakIterator.DONE; p = words.next())
        ++count;
    printf("%d\n", count);
    return 0;
}
