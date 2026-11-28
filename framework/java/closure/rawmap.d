module app;

import flint.java.util.rawmap : RawMap;
import flint.engine.aot.any : Any;

@safe:

private final class ProbeRawMap : RawMap
{
    override int size()
    {
        return 0;
    }

    override Any[] keysAsAny()
    {
        return null;
    }

    override int forEachAny(scope int delegate(ref Any key, ref Any value) @safe visit)
    {
        return 0;
    }

    override Any getAny(Any key)
    {
        return Any.init;
    }

    override void putAny(Any key, Any value)
    {
    }

    override string keyTypeName()
    {
        return "string";
    }

    override string valueTypeName()
    {
        return "int";
    }
}

int main(string[] args)
{
    RawMap map = new ProbeRawMap;
    return (map.size() + cast(int) map.keyTypeName().length) & 127;
}
