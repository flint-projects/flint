// Ported from spring-framework v7.1.0: spring-tx/src/main/java/org/springframework/dao/*.java
// Copyright 2002-present the original author or authors.
// Licensed under the Apache License, Version 2.0.
// Modified by the Flint authors.

/++
`org.springframework.dao`: Spring's technology-agnostic data access exception hierarchy. `JdbcTemplate`, the SQL
exception translators and every data access technology throw these, so callers catch one hierarchy whatever the
database (ADR-030, rule R8).

Each exception's cause is Java's (`getCause`). Where Java offers both a message-only and a message-and-cause
constructor, D has one constructor with an optional cause.
+/
module flint.dao;

import flint.core : NestedRuntimeException;

@safe:

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.dao.DataAccessException sha256:11e03094724b7ccfb0cf211e2753981870d53d7f48d54e227019fd1a579d5638
/// Root of the hierarchy of data access exceptions discussed in <a
/// href="https://www.amazon.com/exec/obidos/tg/detail/-/0764543857/">Expert One-On-One J2EE Design and Development</a>.
/// Please see Chapter 9 of this book for detailed discussion of the motivation for this package. This exception
/// hierarchy aims to let user code find and handle the kind of error encountered without knowing the details of the
/// particular data access API in use (for example, JDBC). Thus, it is possible to react to an optimistic locking
/// failure without knowing that JDBC is being used. As this class is a runtime exception, there is no need for user
/// code to catch it or subclasses if any error is to be considered fatal (the usual case).
abstract class DataAccessException : NestedRuntimeException
{
    /// Constructor for DataAccessException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for DataAccessException.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string msg, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(msg, cast(Throwable) null, file, line);
    }
}
// port:end

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.dao.NonTransientDataAccessException sha256:154a1e9bffae6eb980a7a514319dcb29708c7308b08c6280acaa69e605a27159
/// Root of the hierarchy of data access exceptions that are considered non-transient - where a retry of the same
/// operation would fail unless the cause of the Exception is corrected.
abstract class NonTransientDataAccessException : DataAccessException
{
    /// Constructor for NonTransientDataAccessException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for NonTransientDataAccessException.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string msg, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(msg, cast(Throwable) null, file, line);
    }
}
// port:end

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.dao.TransientDataAccessException sha256:1dfae2b6b2a803e771874936ba77c710230bc0e29aacc932f690780da2f27bce
/// Root of the hierarchy of data access exceptions that are considered transient - where a previously failed operation
/// might be able to succeed when the operation is retried without any intervention by application-level functionality.
abstract class TransientDataAccessException : DataAccessException
{
    /// Constructor for TransientDataAccessException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for TransientDataAccessException.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string msg, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(msg, cast(Throwable) null, file, line);
    }
}
// port:end

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.dao.RecoverableDataAccessException sha256:7894df1202c895012a5efc1e18a6550f88fe45d3d3f79dc7161f90d970537e36
/// Data access exception thrown when a previously failed operation might be able to succeed if the application performs
/// some recovery steps and retries the entire transaction or in the case of a distributed transaction, the transaction
/// branch. At a minimum, the recovery operation must include closing the current connection and getting a new
/// connection.
class RecoverableDataAccessException : DataAccessException
{
    /// Constructor for RecoverableDataAccessException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for RecoverableDataAccessException.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string msg, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(msg, cast(Throwable) null, file, line);
    }
}
// port:end

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.dao.NonTransientDataAccessResourceException sha256:52a74d0b5b08e0bae3c67514fd2aec23499b2392b24ef79a6ffe1998bd3b888b
/// Data access exception thrown when a resource fails completely and the failure is permanent.
class NonTransientDataAccessResourceException : NonTransientDataAccessException
{
    /// Constructor for NonTransientDataAccessResourceException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for NonTransientDataAccessResourceException.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string msg, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(msg, cast(Throwable) null, file, line);
    }
}
// port:end

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.dao.DataAccessResourceFailureException sha256:abfbca4d730c7447fc0f03d40d7fce11da46ecc0eb1913ecccfe858d1281ba3b
/// Data access exception thrown when a resource fails completely: for example, if we can't connect to a database using
/// JDBC.
class DataAccessResourceFailureException : NonTransientDataAccessResourceException
{
    /// Constructor for DataAccessResourceFailureException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for DataAccessResourceFailureException.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string msg, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(msg, cast(Throwable) null, file, line);
    }
}
// port:end

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.dao.DataIntegrityViolationException sha256:42d93b4f55b00838cf4e8c536ede81a189cb65ebf2ca4273436383c6da825119
/// Exception thrown when an attempt to execute an SQL statement fails to map the given data, typically but no limited
/// to an insert or update data results in violation of an integrity constraint. Note that this is not purely a
/// relational concept; integrity constraints such as unique primary keys are required by most database types. Serves as
/// a superclass for more specific exceptions, for example, `DuplicateKeyException`. However, it is generally
/// recommended to handle `DataIntegrityViolationException` itself instead of relying on specific exception subclasses.
class DataIntegrityViolationException : NonTransientDataAccessException
{
    /// Constructor for DataIntegrityViolationException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for DataIntegrityViolationException.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string msg, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(msg, cast(Throwable) null, file, line);
    }
}
// port:end

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.dao.DuplicateKeyException sha256:5dabc98876d5c669a32783beafe779e3feab9121a13251ec0de5892ccab5fd1d
/// Exception thrown when an attempt to insert or update data results in violation of a primary key or unique
/// constraint. Note that this is not necessarily a purely relational concept; unique primary keys are required by most
/// database types. Consider handling the general `DataIntegrityViolationException` instead, semantically including a
/// wider range of constraint violations.
class DuplicateKeyException : DataIntegrityViolationException
{
    /// Constructor for DuplicateKeyException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for DuplicateKeyException.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string msg, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(msg, cast(Throwable) null, file, line);
    }
}
// port:end

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.dao.DataRetrievalFailureException sha256:ea64046f4853042292b9c3b762881e92dccf2da3e44d066abf71faa70bc73dde
/// Exception thrown if certain expected data could not be retrieved, for example, when looking up specific data via a
/// known identifier. This exception will be thrown either by O/R mapping tools or by DAO implementations.
class DataRetrievalFailureException : NonTransientDataAccessException
{
    /// Constructor for DataRetrievalFailureException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for DataRetrievalFailureException.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string msg, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(msg, cast(Throwable) null, file, line);
    }
}
// port:end

/++
Data access exception thrown when a result was not of the expected size, for example when expecting a single row but
getting 0 or more than 1 rows.
+/
class IncorrectResultSizeDataAccessException : DataRetrievalFailureException
{
    private int expectedSize;
    private int actualSize;

    /// Construct with the expected result size; the actual size is unknown (-1).
    this(int expectedSize, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this("Incorrect result size: expected " ~ decimal(expectedSize), expectedSize, -1, null, file, line);
    }

    /// Construct with the expected and the actual result size.
    this(int expectedSize, int actualSize, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this("Incorrect result size: expected " ~ decimal(expectedSize) ~ ", actual " ~ decimal(actualSize),
                expectedSize, actualSize, null, file, line);
    }

    /// Construct with a message, the expected result size and, optionally, the root cause; the actual size is -1.
    this(string msg, int expectedSize, Throwable ex = null, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(msg, expectedSize, -1, ex, file, line);
    }

    /// Construct with a message, the expected and actual result size and, optionally, the root cause.
    this(string msg, int expectedSize, int actualSize, Throwable ex = null, string file = __FILE__,
            size_t line = __LINE__) pure nothrow
    {
        super(msg, ex, file, line);
        this.expectedSize = expectedSize;
        this.actualSize = actualSize;
    }

    /// The expected result size.
    int getExpectedSize() const pure nothrow @nogc
    {
        return expectedSize;
    }

    /// The actual result size, or -1 if unknown.
    int getActualSize() const pure nothrow @nogc
    {
        return actualSize;
    }
}

/++
Data access exception thrown when a result was expected to have at least one row (or element) but zero rows (or
elements) were actually returned.
+/
class EmptyResultDataAccessException : IncorrectResultSizeDataAccessException
{
    /// Construct with the expected result size; the actual size is 0.
    this(int expectedSize, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(expectedSize, 0, file, line);
    }

    /// Construct with a message, the expected result size and, optionally, the root cause.
    this(string msg, int expectedSize, Throwable ex = null, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, expectedSize, 0, ex, file, line);
    }
}

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.dao.InvalidDataAccessApiUsageException sha256:0b1ec29d055edd314f19e809c95499bae3451e8b52dc1ef24c89e77e55bd9357
/// Exception thrown on incorrect usage of the API, such as failing to "compile" a query object that needed compilation
/// before execution. This represents a problem in our Java data access framework, not the underlying data access
/// infrastructure.
class InvalidDataAccessApiUsageException : NonTransientDataAccessException
{
    /// Constructor for InvalidDataAccessApiUsageException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for InvalidDataAccessApiUsageException.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string msg, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(msg, cast(Throwable) null, file, line);
    }
}
// port:end

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.dao.InvalidDataAccessResourceUsageException sha256:482c82a7d27faacadba8545293062ac9f5055df4a62a0c2de0139e07e1159ed9
/// Root for exceptions thrown when we use a data access resource incorrectly. Thrown for example on specifying bad SQL
/// when using a RDBMS. Resource-specific subclasses are supplied by concrete data access packages.
class InvalidDataAccessResourceUsageException : NonTransientDataAccessException
{
    /// Constructor for InvalidDataAccessResourceUsageException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for InvalidDataAccessResourceUsageException.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string msg, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(msg, cast(Throwable) null, file, line);
    }
}
// port:end

/++
Data access exception thrown when something unintended appears to have happened with an update, but the transaction
hasn't already been rolled back. Thrown, for example, when we wanted to update 1 row in an RDBMS but actually
updated 3.
+/
class IncorrectUpdateSemanticsDataAccessException : InvalidDataAccessResourceUsageException
{
    /// Construct with the specified detail message and, optionally, the root cause.
    this(string msg, Throwable cause = null, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Return whether data was updated. If this method returns false, there is nothing to roll back. The default
    /// implementation always returns true; subclasses override it.
    bool wasDataUpdated() const pure nothrow @nogc
    {
        return true;
    }
}

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.dao.TypeMismatchDataAccessException sha256:d771fe4cb8d8fef076f16e45ca4da00928cb71d7518223cd2a66fff19ae0a6e9
/// Exception thrown on mismatch between Java type and database type: for example on an attempt to set an object of the
/// wrong type in an RDBMS column.
class TypeMismatchDataAccessException : InvalidDataAccessResourceUsageException
{
    /// Constructor for TypeMismatchDataAccessException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for TypeMismatchDataAccessException.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string msg, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(msg, cast(Throwable) null, file, line);
    }
}
// port:end

/++
Exception thrown when the underlying resource denied a permission to access a specific element, such as a specific
database table.
+/
class PermissionDeniedDataAccessException : NonTransientDataAccessException
{
    /// Construct a `PermissionDeniedDataAccessException` with the specified detail message and the root cause.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }
}

/++
Normal superclass when we can't distinguish anything more specific than "something went wrong with the underlying
resource": for example, an SQLException from JDBC we can't pinpoint more precisely.
+/
abstract class UncategorizedDataAccessException : NonTransientDataAccessException
{
    /// Construct a `UncategorizedDataAccessException` with the specified detail message and the root cause.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }
}

/++
Exception thrown when we couldn't clean up after a data access operation, but the actual operation went OK. For
example, this exception or a subclass might be thrown if a JDBC Connection couldn't be closed after it had been used
successfully. Note that data access code might perform resources cleanup in a `finally` block and therefore log
cleanup failure rather than rethrow it, to keep the original data access exception, if any.

Deprecated since Spring 6.0.3: in favor of custom exception handling or a NonTransientDataAccessException.
+/
deprecated("since Spring 6.0.3") class CleanupFailureDataAccessException : NonTransientDataAccessException
{
    /// Construct a `CleanupFailureDataAccessException` with the specified detail message and the root cause.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }
}

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.dao.ConcurrencyFailureException sha256:197da2cad4caabaf6c78cbb2d54da4c93c26352b8736470fb8cc42942a66d5c4
/// Exception thrown on various data access concurrency failures. This exception provides subclasses for specific types
/// of failure, in particular optimistic locking versus pessimistic locking.
class ConcurrencyFailureException : TransientDataAccessException
{
    /// Constructor for ConcurrencyFailureException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for ConcurrencyFailureException.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string msg, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(msg, cast(Throwable) null, file, line);
    }
}
// port:end

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.dao.OptimisticLockingFailureException sha256:7de3afa9734871ed5ba87daaa99e0199f1e2e8a73cf2a37081f0d536599c764a
/// Exception thrown on an optimistic locking violation. This exception will be thrown either by O/R mapping tools or by
/// custom DAO implementations. Optimistic locking failure is typically not detected by the database itself.
class OptimisticLockingFailureException : ConcurrencyFailureException
{
    /// Constructor for OptimisticLockingFailureException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for OptimisticLockingFailureException.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string msg, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(msg, cast(Throwable) null, file, line);
    }
}
// port:end

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.dao.PessimisticLockingFailureException sha256:8b2b9d8a0450fa783a563198e4deba4953029776ddcf0b2245308b23f531d84d
/// Exception thrown on a pessimistic locking violation. Thrown by Spring's SQLException translation mechanism if a
/// corresponding database error is encountered. Serves as a superclass for more specific exceptions, for example,
/// `CannotAcquireLockException`. However, it is generally recommended to handle `PessimisticLockingFailureException`
/// itself instead of relying on specific exception subclasses.
class PessimisticLockingFailureException : ConcurrencyFailureException
{
    /// Constructor for PessimisticLockingFailureException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for PessimisticLockingFailureException.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string msg, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(msg, cast(Throwable) null, file, line);
    }
}
// port:end

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.dao.CannotAcquireLockException sha256:17294d55c19f4b9f70748207978d70d67a913ba41264ed8e1adb0891f0639b27
/// Exception thrown on failure to acquire a lock during an update, for example during a "select for update" statement.
/// Consider handling the general `PessimisticLockingFailureException` instead, semantically including a wider range of
/// locking-related failures.
class CannotAcquireLockException : PessimisticLockingFailureException
{
    /// Constructor for CannotAcquireLockException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for CannotAcquireLockException.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string msg, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(msg, cast(Throwable) null, file, line);
    }
}
// port:end

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.dao.CannotSerializeTransactionException sha256:4e1ab3af736b78c7905536491041cad027349504d136f896a7f64d34db0e60e4
/// Exception thrown on failure to complete a transaction in serialized mode due to update conflicts. Consider handling
/// the general `PessimisticLockingFailureException` instead, semantically including a wider range of locking-related
/// failures.
deprecated("since 6.0.3") class CannotSerializeTransactionException : PessimisticLockingFailureException
{
    /// Constructor for CannotSerializeTransactionException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for CannotSerializeTransactionException.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string msg, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(msg, cast(Throwable) null, file, line);
    }
}
// port:end

/++
Generic exception thrown when the current process was a deadlock loser, and its transaction rolled back. Consider
handling the general `PessimisticLockingFailureException` instead, semantically including a wider range of locking-
related failures.

Deprecated since Spring 6.0.3: in favor of PessimisticLockingFailureException/CannotAcquireLockException.
+/
deprecated("since Spring 6.0.3") class DeadlockLoserDataAccessException : PessimisticLockingFailureException
{
    /// Construct a `DeadlockLoserDataAccessException` with the specified detail message and the root cause.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }
}

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.dao.QueryTimeoutException sha256:6f9692d718ebe286f711fe6b52f9d37bdf351344a26169b512365c0ec757a0f0
/// Exception to be thrown on a query timeout. This could have different causes depending on the database API in use but
/// most likely thrown after the database interrupts or stops the processing of a query before it has completed. This
/// exception can be thrown by user code trapping the native database exception or by exception translation.
class QueryTimeoutException : TransientDataAccessException
{
    /// Constructor for QueryTimeoutException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for QueryTimeoutException.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string msg, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(msg, cast(Throwable) null, file, line);
    }
}
// port:end

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.dao.TransientDataAccessResourceException sha256:71497a47edb97bd21abf29e99dc3736dafe7ccad2e47585a4b5bbcddb1754b2d
/// Data access exception thrown when a resource fails temporarily and the operation can be retried.
class TransientDataAccessResourceException : TransientDataAccessException
{
    /// Constructor for TransientDataAccessResourceException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for TransientDataAccessResourceException.
    this(string msg, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Selects the cause overload for a `null` literal, as Java's overload resolution does.
    this(string msg, typeof(null), string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        this(msg, cast(Throwable) null, file, line);
    }
}
// port:end

/// Decimal text of `value`, for exception messages built in `pure nothrow` constructors.
private string decimal(long value) pure nothrow
{
    if (value == 0)
        return "0";
    char[20] digits;
    size_t start = digits.length;
    const negative = value < 0;
    ulong magnitude = negative ? -(cast(ulong) value) : cast(ulong) value;
    while (magnitude != 0)
    {
        digits[--start] = cast(char)('0' + magnitude % 10);
        magnitude /= 10;
    }
    return (negative ? "-" : "") ~ digits[start .. $].idup;
}
