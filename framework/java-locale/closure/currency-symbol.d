module app;

import flint.java.util.currency : Currency;

@safe:

int main(string[] args)
{
    const symbol = Currency.getInstance(args.length > 1 ? args[1] : "EUR").getSymbol();
    return cast(int)(symbol.length + args.length) & 127;
}
