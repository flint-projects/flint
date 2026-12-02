module app;

import flint.java.lang.autocloseable : AutoCloseable;

@safe:

private final class Resource : AutoCloseable
{
    bool open = true;

    override void close()
    {
        open = false;
    }
}

int main(string[] args)
{
    auto resource = new Resource;
    AutoCloseable handle = resource;
    if (args.length > 1)
        handle.close();
    return resource.open ? 1 : 0;
}
