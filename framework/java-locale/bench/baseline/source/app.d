// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module app;

import core.stdc.stdio : printf;

@safe:

int main(string[] args) @system
{
    const language = args.length > 1 ? args[1] : "en";
    printf("%.*s %.*s\n", cast(int) language.length, language.ptr, 9, "#,##0.###".ptr);
    return 0;
}
