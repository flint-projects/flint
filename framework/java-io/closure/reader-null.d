module app;

import flint.java.io.reader : Reader;

@safe:

int main(string[] args)
{
    auto reader = Reader.nullReader();
    auto buffer = new wchar[args.length];
    return reader.read(buffer, 0, cast(int) buffer.length) + cast(int) reader.skip(3);
}
