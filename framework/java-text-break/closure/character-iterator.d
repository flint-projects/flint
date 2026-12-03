module app;

import flint.java.text.characteriterator : CharacterIterator;

@safe:

// A one-character iterator implementing the interface.
private final class Single : CharacterIterator
{
    private wchar unit;
    private int index;

    this(wchar unit) pure nothrow @nogc
    {
        this.unit = unit;
    }

    wchar first() => setIndex(0);
    wchar last() => setIndex(0);
    wchar current() => index == 0 ? unit : DONE;
    wchar next() => setIndex(1);
    wchar previous() => index == 1 ? setIndex(0) : DONE;
    wchar setIndex(int position)
    {
        index = position;
        return current();
    }

    int getBeginIndex() => 0;
    int getEndIndex() => 1;
    int getIndex() => index;
    CharacterIterator clone() => new Single(unit);
}

int main(string[] args)
{
    CharacterIterator it = new Single(args.length > 1 ? cast(wchar) args[1][0] : 'a');
    return (it.first() + it.next() + it.clone().getEndIndex()) & 127;
}
