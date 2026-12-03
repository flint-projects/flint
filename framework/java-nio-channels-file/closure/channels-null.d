module app;

import flint.java.nio.channels.channels : Channels;

@safe:

int main(string[] args)
{
    try
        return Channels.newInputStream(null) is null ? 2 : 0;
    catch (Exception)
        return cast(int) args.length;
}
