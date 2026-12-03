module app;

import flint.java.locale.all : registerAllLocales;

@safe:

int main(string[] args)
{
    if (args.length > 1)
        registerAllLocales();
    return cast(int) args.length & 127;
}
