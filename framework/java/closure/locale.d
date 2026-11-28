module app;

import flint.java.util.locale : Locale;

@safe:

int main(string[] args)
{
    auto locale = Locale.forLanguageTag(args.length > 1 ? args[1] : "en-US");
    return cast(int) locale.toString().length & 127;
}
