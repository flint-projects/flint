// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module ziperror_test;

import flint.java.lang.virtualmachineerror : VirtualMachineError;
import flint.java.lang.internalerror : InternalError;
import flint.java.util.zip.ziperror : ZipError;

@safe:

@("ZipError is a catchable InternalError with Java's detail")
unittest
{
    static assert(is(ZipError : InternalError));
    static assert(is(ZipError : VirtualMachineError));

    auto nullMessage = new ZipError(null);
    assert(nullMessage.getMessage() is null);

    auto invalid = new ZipError("invalid zip");
    assert(invalid.getMessage() == "invalid zip");

    bool caught;
    try
        throw invalid;
    catch (VirtualMachineError failure)
        caught = cast(ZipError) failure is invalid && failure.getMessage() == "invalid zip";
    assert(caught);
}

@("ZipError keeps an explicitly empty detail, as Java does")
unittest
{
    string detail = "invalid zip";
    auto empty = detail[0 .. 0];
    assert(empty !is null);
    // Java keeps an explicitly empty detail (compiled, ADR-038; R26 no longer turns it into none)
    assert((new ZipError(empty)).getMessage() !is null && (new ZipError(empty)).getMessage().length == 0);
}
