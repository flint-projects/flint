module app;

import flint.java.util.linkedhashmap : LinkedHashMap;

@safe:

int main(string[] args)
{
    auto map = new LinkedHashMap!(string, int)();
    map.put("length", cast(int) args.length);
    return map.get("length") & 127;
}
