module app;

import flint.java.text.collator : Collator;

@safe:

int main(string[] args)
{
    auto collator = Collator.getInstance();
    return collator.compare(args.length > 1 ? args[1] : "abc", args.length > 2 ? args[2] : "ABC") & 127;
}
