module app;

import flint.java.util.currency : Currency;

@safe:

int main(string[] args)
{
    const currency = Currency.getInstance(args.length > 1 ? args[1] : "USD");
    return (currency.getDefaultFractionDigits() + currency.getNumericCode() + cast(int) args.length) & 127;
}
