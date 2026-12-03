module app;

import flint.java.time.clock : Clock;

@safe:

int main(string[] args)
{
    auto clock = Clock.systemUTC();
    return cast(int)(clock.millis() ^ args.length) & 127;
}
