module timeout_probe;

import flint.jdk.java.util.concurrent.timeoutexception : TimeoutException;

@safe:

int main(string[] args)
{
    try
        throw new TimeoutException(args.length > 1 ? args[1] : null);
    catch (TimeoutException failure)
        return cast(int) failure.msg.length & 127;
}
