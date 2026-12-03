module app;

import flint.java.text.breakiterator : BreakIterator;

@safe:

int main(string[] args)
{
    auto words = BreakIterator.getWordInstance();
    words.setText(args.length > 1 ? args[1] : "Hello, world.");
    int count;
    for (int p = words.first(); p != BreakIterator.DONE; p = words.next())
        ++count;
    return count & 127;
}
