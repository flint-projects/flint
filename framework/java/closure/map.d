module app;

import flint.java.util.map : Map;

@safe:

int main(string[] args)
{
    auto map = Map!(string, int).of("length", cast(int) args.length);
    return map.get("length") & 127;
}
