// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
//
// Prints the pinned utf8proc's Unicode version, then every code point it assigns (general category other than Cn),
// one hexadecimal number a line: the input of GenNormalizerData.java.
//
//   cc -I<install>/include utf8proc_assigned.c <install>/lib/libutf8proc.a -o utf8proc_assigned
#include <stdio.h>
#include <utf8proc.h>

int main(void) {
    printf("%s\n", utf8proc_unicode_version());
    for (utf8proc_int32_t c = 0; c <= 0x10FFFF; c++) {
        if (utf8proc_get_property(c)->category != UTF8PROC_CATEGORY_CN) {
            printf("%X\n", (unsigned) c);
        }
    }
    return 0;
}
