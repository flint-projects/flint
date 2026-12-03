// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import flint.java.nio.file.standardopenoption : StandardOpenOption;

@safe:

int main(string[] args)
{
    const option = args.length > 1 ? StandardOpenOption.DSYNC : StandardOpenOption.READ;
    return cast(int) option;
}
