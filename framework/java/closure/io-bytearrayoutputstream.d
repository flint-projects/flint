module app;

import flint.java.io.bytearrayoutputstream : ByteArrayOutputStream;

@safe:

int main(string[] args)
{
    auto output = new ByteArrayOutputStream;
    output.write(cast(int) args.length);
    return output.size() & 127;
}
