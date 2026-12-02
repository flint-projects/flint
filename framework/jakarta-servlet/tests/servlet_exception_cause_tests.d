/++
Flint tests for `ServletException`'s cause lifecycle: Jakarta's `ServletException()` and `(String)` leave the cause
open for one `initCause`, and `(String, Throwable)` and `(Throwable)` set it, even to `null`.
+/
module flint.jakarta.servlet.servlet_exception_cause_tests;

import flint.jakarta.servlet : ServletException;
import flint.java.lang : IllegalArgumentException, IllegalStateException, javaToString;

@safe:

private bool rejectsCause(ServletException failure)
{
    try
        failure.initCause(new Exception("other"));
    catch (IllegalStateException)
        return true;
    return false;
}

@("ServletException() and ServletException(String) leave the cause open for one initCause")
unittest
{
    auto cause = new Exception("root");
    foreach (failure; [new ServletException, new ServletException("open")])
    {
        assert(failure.getCause() is null && failure.getRootCause() is null);
        assert(failure.initCause(cause) is failure);
        assert(failure.getCause() is cause && failure.getRootCause() is cause);
        assert(rejectsCause(failure));
    }
    auto closedByNull = new ServletException("open");
    assert(closedByNull.initCause(null) is closedByNull && closedByNull.getCause() is null);
    assert(rejectsCause(closedByNull));
}

@("ServletException(String, Throwable) and ServletException(Throwable) set the cause, even to null")
unittest
{
    auto cause = new Exception("root");
    auto withCause = new ServletException("outer", cause);
    assert(withCause.getMessage() == "outer" && withCause.getRootCause() is cause);
    assert(rejectsCause(withCause));
    // A null literal selects the (String, Throwable) constructor, as in Java.
    auto explicitNull = new ServletException("outer", null);
    assert(explicitNull.getMessage() == "outer" && explicitNull.getCause() is null);
    assert(rejectsCause(explicitNull));

    auto wrapped = new ServletException(cast(Throwable) cause);
    assert(wrapped.getMessage() == javaToString(cause) && wrapped.getRootCause() is cause);
    assert(rejectsCause(wrapped));
    auto nullCause = new ServletException(cast(Throwable) null);
    assert(nullCause.getMessage() is null && nullCause.getCause() is null);
    assert(rejectsCause(nullCause));
}

@("ServletException.initCause rejects self-causation and names the rejected cause")
unittest
{
    auto failure = new ServletException("open");
    bool selfRejected;
    try
        failure.initCause(failure);
    catch (IllegalArgumentException e)
        selfRejected = e.getMessage() == "Self-causation not permitted";
    assert(selfRejected && failure.getCause() is null);

    auto closed = new ServletException("closed", null);
    string message;
    try
        closed.initCause(null);
    catch (IllegalStateException e)
        message = e.getMessage();
    assert(message == "Can't overwrite cause with a null", message);
}
