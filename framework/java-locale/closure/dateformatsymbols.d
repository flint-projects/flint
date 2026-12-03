module app;

import flint.java.text.dateformatsymbols : DateFormatSymbols;

@safe:

int main(string[] args)
{
    auto symbols = DateFormatSymbols.getInstance();
    const month = symbols.getMonths()[args.length % 12];
    return cast(int)(month.length + symbols.getAmPmStrings()[0].length) & 127;
}
