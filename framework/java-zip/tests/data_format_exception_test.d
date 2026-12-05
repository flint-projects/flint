// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module data_format_exception_test;

import flint.java.util.zip.dataformatexception : DataFormatException;

@safe:

@("data format exceptions keep an explicitly empty detail, as Java does")
unittest
{
    string detail = "invalid compressed data";
    auto empty = detail[0 .. 0];
    assert(empty !is null);
    // compiled (ADR-038): R26 no longer turns an explicitly empty detail into none
    assert((new DataFormatException(empty)).msg !is null && (new DataFormatException(empty)).msg.length == 0);
    assert((new DataFormatException(null)).msg is null);
    assert((new DataFormatException()).msg is null);
    assert((new DataFormatException(detail)).msg == detail);
}
