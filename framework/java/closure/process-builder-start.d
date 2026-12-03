module app;

import flint.java.lang.processbuilder : ProcessBuilder;

@safe:

int main(string[] args)
{
    auto process = new ProcessBuilder("true").redirectErrorStream(args.length > 1).start();
    return process.waitFor();
}
