module app;

import flint.java.util.localedisplay : getAvailableLocales, getDisplayName;

@safe:

int main(string[] args)
{
    const locales = getAvailableLocales();
    const locale = locales[args.length % locales.length];
    const name = locale.getDisplayName(locales[(args.length + 1) % locales.length]);
    return cast(int)(name.length + args.length) & 127;
}
