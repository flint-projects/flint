module app;

import flint.java.util.mapentry : MapEntry;

@safe:

int main(string[] args)
{
    auto entry = new MapEntry!(string, int)("length", cast(int) args.length);
    return entry.getValue() & 127;
}
