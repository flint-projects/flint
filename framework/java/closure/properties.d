module app;

import flint.java.util.properties : Properties;

@safe:

int main(string[] args)
{
    auto properties = new Properties();
    properties.setProperty("length", args.length > 1 ? args[1] : "someValue");
    return cast(int) properties.getProperty("length").length & 127;
}
