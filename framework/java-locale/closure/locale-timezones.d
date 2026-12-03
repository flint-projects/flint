module app;

import flint.java.locale.timezones : registerTimeZoneNames;

@safe:

int main(string[] args)
{
    if (args.length > 1)
        registerTimeZoneNames();
    return cast(int) args.length & 127;
}
