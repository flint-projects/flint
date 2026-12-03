module app;

import flint.java.text.breakiterator : BreakIterator;

@safe:

int main(string[] args)
{
    auto characters = BreakIterator.getCharacterInstance();
    characters.setText(args.length > 1 ? args[1] : "e\u0301x");
    int count;
    for (int p = characters.first(); p != BreakIterator.DONE; p = characters.next())
        ++count;
    return count & 127;
}
