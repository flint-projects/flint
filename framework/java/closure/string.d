module app;

import flint.java.lang.string : valueOf;

@safe:

int main(string[] args)
{
    return cast(int)(valueOf(cast(long) args.length).length + valueOf(args.length > 1).length) & 127;
}
