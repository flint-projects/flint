module rejected_execution_exception_test;

import flint.java.lang : IllegalStateException, RuntimeException, javaToString;
import flint.java.util.concurrent.rejectedexecutionexception : RejectedExecutionException;
import std.exception : assertThrown;

@safe:

private final class NamedCause : RuntimeException
{
    this()
    {
        super("named failure");
    }
}

private final class CustomRejection : RejectedExecutionException
{
    bool called;

    this(Throwable cause)
    {
        super("rejected", cause);
    }

    override RuntimeException initCause(Throwable cause)
    {
        called = true;
        return this;
    }
}

@("rejected execution is unchecked, and an empty detail is kept, as in Java")
unittest
{
    static assert(is(RejectedExecutionException : RuntimeException));
    auto empty = new RejectedExecutionException;
    assert(empty.getMessage() is null && empty.getCause() is null);
    assert(empty.toString() == "java.util.concurrent.RejectedExecutionException");
    auto cause = new NamedCause;
    assert(empty.initCause(cause) is empty && empty.getCause() is cause);
    assertThrown!IllegalStateException(empty.initCause(null));

    string detail = "full";
    auto absent = new RejectedExecutionException(cast(string) null);
    assert(absent.getMessage() is null && absent.toString() == "java.util.concurrent.RejectedExecutionException");
    // Java keeps an explicitly empty detail (compiled, ADR-038; R26 no longer turns it into none)
    foreach (message; ["", detail[0 .. 0]])
    {
        auto kept = new RejectedExecutionException(message);
        assert(kept.getMessage() !is null && kept.toString() == "java.util.concurrent.RejectedExecutionException: ");
    }
    auto full = new RejectedExecutionException(detail);
    assert(full.getMessage() == detail && full.toString() == "java.util.concurrent.RejectedExecutionException" ~ ": " ~ detail);
}

@("explicit execution rejection causes remain assigned and retain identity")
unittest
{
    auto cause = new NamedCause;
    auto explicitCause = new RejectedExecutionException("rejected", cause);
    assert(explicitCause.getMessage() == "rejected" && explicitCause.getCause() is cause);
    assertThrown!IllegalStateException(explicitCause.initCause(null));
    auto explicitNull = new RejectedExecutionException("", cast(Throwable) null);
    // Java keeps an explicitly empty detail (compiled, ADR-038)
    assert(explicitNull.getMessage() == "" && explicitNull.getMessage() !is null && explicitNull.getCause() is null);
    assertThrown!IllegalStateException(explicitNull.initCause(cause));

    auto inferred = new RejectedExecutionException(cause);
    // Java's Throwable(cause) detail is cause.toString(): the compiled runtime builds it from the cause's Java name
    // and message (an overridden toString isn't consulted; a compile-workstream item)
    assert(inferred.getMessage() == javaToString(cause) && inferred.getCause() is cause, inferred.getMessage());
    auto absent = new RejectedExecutionException(cast(Throwable) null);
    assert(absent.getMessage() is null && absent.getCause() is null);
    assertThrown!IllegalStateException(absent.initCause(cause));

    auto subclass = new CustomRejection(null);
    assert(!subclass.called && subclass.getCause() is null);
}
