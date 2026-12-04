/// Java's `getClass().getName()` for the contexts Spring fills with it (Q14): a compiled throwable's binary name, a
/// hand class's name derived from its D name by R1, and D's roots as Java's.
module flint.java.java_class_names_test;

import flint.java.lang : IllegalStateException, RuntimeException, javaClassNameFor, javaClassNameOf,
    javaThrowableLine;
import flint.java.lang.error : Error_;
import flint.java.util : NoSuchElementException;

@safe:

private class HandFailure : RuntimeException
{
    this(string message)
    {
        super(message);
    }
}

@("a compiled throwable answers its binary name, from the object and from its class")
unittest
{
    assert(javaClassNameOf(new IllegalStateException("x")) == "java.lang.IllegalStateException");
    assert(javaClassNameOf(typeid(IllegalStateException)) == "java.lang.IllegalStateException");
    assert(javaClassNameOf(new Error_("x")) == "java.lang.Error");
    assert(javaClassNameOf(typeid(Error_)) == "java.lang.Error");
}

@("D's roots are Java's Throwable, Exception, Error and Object")
unittest
{
    assert(javaClassNameOf(new Exception("x")) == "java.lang.Exception");
    assert(javaClassNameOf(typeid(Throwable)) == "java.lang.Throwable");
    assert(javaClassNameOf(typeid(Error)) == "java.lang.Error");
    assert(javaClassNameOf(new Object) == "java.lang.Object");
    assert(javaClassNameFor("object.Exception") == "java.lang.Exception");
}

@("a hand subclass of a compiled class has its own derived name, not its base's (C14)")
unittest
{
    assert(javaClassNameOf(new NoSuchElementException("x")) == "java.util.NoSuchElementException");
    assert(javaClassNameOf(new HandFailure("x")) == "java.java_class_names_test.HandFailure");
    assert(javaClassNameOf(cast(Object) null) is null);
}

@("D names map back to the upstream's package by R1")
unittest
{
    assert(javaClassNameFor("flint.web.servlet.resource.NoResourceFoundException")
            == "org.springframework.web.servlet.resource.NoResourceFoundException");
    assert(javaClassNameFor("flint.dao.DataAccessException") == "org.springframework.dao.DataAccessException");
    assert(javaClassNameFor("flint.jackson.databind.exc.InvalidFormatException")
            == "com.fasterxml.jackson.databind.exc.InvalidFormatException");
    assert(javaClassNameFor("flint.jakarta.servlet.ServletException") == "jakarta.servlet.ServletException");
    assert(javaClassNameFor("flint.slf4j.helpers.Reporter") == "org.slf4j.helpers.Reporter");
    // the module that holds one type is dropped, a keyword's `_` too
    assert(javaClassNameFor("flint.java.lang.illegalstateexception.IllegalStateException")
            == "java.lang.IllegalStateException");
    assert(javaClassNameFor("flint.java.lang.error.Error_") == "java.lang.Error");
    // a nested class follows its outer class after `$`
    assert(javaClassNameFor("flint.transaction.interceptor.Outer.NestedException")
            == "org.springframework.transaction.interceptor.Outer$NestedException");
}

@("Flint's own runtime and an application's classes keep their D names")
unittest
{
    assert(javaClassNameFor("flint.engine.servlet.ServletEngineException")
            == "flint.engine.servlet.ServletEngineException");
    assert(javaClassNameFor("flint.os.Failure") == "flint.os.Failure");
    assert(javaClassNameFor("com.example.restservice.GreetingController")
            == "com.example.restservice.GreetingController");
    assert(javaClassNameFor("core.exception.AssertError") == "core.exception.AssertError");
}

@("a logged throwable's first line is Logback's: the Java name, then the message when there is one")
unittest
{
    assert(javaThrowableLine(new IllegalStateException("boom")) == "java.lang.IllegalStateException: boom");
    assert(javaThrowableLine(new IllegalStateException()) == "java.lang.IllegalStateException");
    assert(javaThrowableLine(new HandFailure("bad")) == "java.java_class_names_test.HandFailure: bad");
    assert(javaThrowableLine(null) is null);
}
