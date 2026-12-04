// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
module flint.java.net.httpretryexception_test;

import flint.java.io : IOException;
import flint.java.net.httpretryexception : HttpRetryException;

@safe:

@("HttpRetryException is a checked IOException carrying a response code, reason and location")
unittest
{
    static assert(is(HttpRetryException : IOException));

    // Java's (String, int) constructor has no caller position; the compiled one records none of the caller's
    auto absentLocation = new HttpRetryException("server busy", 503);
    assert(absentLocation.responseCode() == 503);
    assert(absentLocation.getReason() == "server busy");
    assert(absentLocation.getMessage() == "server busy");
    assert(absentLocation.getLocation() is null);
    assert(absentLocation.getCause() is null);

    auto located = new HttpRetryException("redirect", 307, "http://example.test/next");
    assert(located.responseCode() == 307);
    assert(located.getReason() == "redirect");
    assert(located.getLocation() == "http://example.test/next");

    auto absentDetail = new HttpRetryException(cast(string) null, 500, null);
    assert(absentDetail.getReason() is null);
    assert(absentDetail.getMessage() is null);
    assert(absentDetail.getLocation() is null);

    auto emptyDetail = new HttpRetryException("", 500);
    // Java keeps an explicitly empty detail (compiled, ADR-038; R26 no longer turns it into none)
    assert(emptyDetail.getReason() !is null && emptyDetail.getReason().length == 0);
    assert(emptyDetail.getMessage() !is null && emptyDetail.getMessage().length == 0);

    bool caughtAsIo;
    try
        throw located;
    catch (IOException caught)
    {
        caughtAsIo = caught is located;
        assert(caught.getMessage() == "redirect");
    }
    assert(caughtAsIo);
}
