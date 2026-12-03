module app;

import flint.java.io.filedescriptor : FileDescriptor;

@safe:

int main(string[] args)
{
    auto fd = args.length > 1 ? FileDescriptor.in_ : new FileDescriptor;
    return fd.valid ? 1 : 0;
}
