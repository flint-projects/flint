module app;

import flint.java.util.collections : Collections;

@safe:

int main(string[] args)
{
    auto list = Collections.singletonList(cast(int) args.length);
    return list.size() & 127;
}
