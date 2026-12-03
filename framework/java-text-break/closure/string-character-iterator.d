module app;

import flint.java.text.stringcharacteriterator : StringCharacterIterator;

@safe:

int main(string[] args)
{
    auto it = new StringCharacterIterator(args.length > 1 ? args[1] : "abc");
    int sum;
    for (wchar c = it.first(); c != StringCharacterIterator.DONE; c = it.next())
        sum += c;
    return (sum + it.getEndIndex()) & 127;
}
