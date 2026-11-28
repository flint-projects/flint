module app;

import flint.java.util.objects : Objects;

@safe:

int main(string[] args)
{
    const value = cast(int) (args.length % 7);
    const hashed = Objects.hash(value, 1);
    return (Objects.equals(value, hashed) ? 1 : 0) & 127;
}
