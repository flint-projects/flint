module app;

import flint.java.util.sequencedmap : SequencedMap;

@safe:

int main(string[] args)
{
    auto map = cast(SequencedMap!(string, int)) SequencedMap!(string, int).of("length", cast(int) args.length);
    return map.size() & 127;
}
