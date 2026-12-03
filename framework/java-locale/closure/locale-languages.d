module app;

import flint.java.locale.languages : registerFrenchLocales;

@safe:

int main(string[] args)
{
    if (args.length > 1)
        registerFrenchLocales();
    return cast(int) args.length & 127;
}
