module app;

import flint.java.lang.process : Process;

@safe:

// A Process that has exited with the code given; its stream types come from Process's own signatures.
private final class Exited : Process
{
    private int code;

    this(int code)
    {
        this.code = code;
    }

    override typeof(Process.init.getOutputStream()) getOutputStream()
    {
        return null;
    }

    override typeof(Process.init.getInputStream()) getInputStream()
    {
        return null;
    }

    override typeof(Process.init.getErrorStream()) getErrorStream()
    {
        return null;
    }

    override int waitFor()
    {
        return code;
    }

    override int exitValue()
    {
        return code;
    }

    override void destroy()
    {
    }
}

int main(string[] args)
{
    Process process = new Exited(cast(int) args.length - 1);
    return process.isAlive() ? 2 : process.exitValue();
}
