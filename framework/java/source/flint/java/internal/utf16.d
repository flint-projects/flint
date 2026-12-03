// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
/// Java's UTF-16 view of a UTF-8 D string for porter-translated bodies (R14, rulebook B24): `String.length()`
/// counts UTF-16 code units, so a supplementary character counts two.
module flint.java.internal.utf16;

@safe:

/// `text.length()` in UTF-16 code units. A lone surrogate is U+FFFD in Flint's strings (R14) and counts one, as
/// Java's lone surrogate does.
int utf16Length(scope const(char)[] text) pure nothrow @nogc
{
    int units;
    foreach (codeUnit; text)
    {
        if ((codeUnit & 0xC0) != 0x80)
            units += codeUnit >= 0xF0 ? 2 : 1;
    }
    return units;
}

///
unittest
{
    assert(utf16Length("") == 0 && utf16Length(null) == 0);
    assert(utf16Length("abc") == 3);
    assert(utf16Length("été") == 3);
    assert(utf16Length("\U0001F600") == 2);
    assert(utf16Length("a�b") == 3);
}
