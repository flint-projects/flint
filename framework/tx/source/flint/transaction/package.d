// Ported from spring-framework v7.1.0: spring-tx/src/main/java/org/springframework/transaction/*.java
// Copyright 2002-present the original author or authors.
// Licensed under the Apache License, Version 2.0.
// Modified by the Flint authors.

/++
`org.springframework.transaction`: the transaction manager SPI (`PlatformTransactionManager`), the definition of a
transaction (`TransactionDefinition`), its status (`TransactionStatus`), execution listeners, and the
`TransactionException` hierarchy (ADR-030).

Interfaces whose methods have Java default bodies keep their D interface, so that interfaces such as
`TransactionAttribute` can still extend them; the default bodies are in each interface's `mixin template Defaults`
(rule R3). `TransactionExecutionListener` is implemented selectively, so it is an abstract class (deviation D-3).
`TransactionStatus` drops Java's `Flushable` supertype, which `flint.java.io` does not declare, and keeps `flush`.
The reactive transaction types arrive with Phase 2.
+/
module flint.transaction;

import flint.core : NestedRuntimeException;
import flint.java.lang.throwable : javaToString;
import flint.java.lang.illegalargumentexception : IllegalArgumentException;
import flint.java.lang.illegalstateexception : IllegalStateException;
import flint.java.lang.unsupportedoperationexception : UnsupportedOperationException;
import flint.java.util.collection : Collection;

@safe:

// ---------------------------------------------------------------------------------------------------------------
// Definitions and status

/++
Interface that defines Spring-compliant transaction properties, based on the propagation behavior definitions
analogous to EJB CMT attributes. Every method has a default, so an implementation mixes in `Defaults` and overrides
what it changes.
+/
interface TransactionDefinition
{
    /// Support a current transaction; create a new one if none exists. The default setting.
    enum int PROPAGATION_REQUIRED = 0;
    /// Support a current transaction; execute non-transactionally if none exists.
    enum int PROPAGATION_SUPPORTS = 1;
    /// Support a current transaction; throw an exception if no current transaction exists.
    enum int PROPAGATION_MANDATORY = 2;
    /// Create a new transaction, suspending the current transaction if one exists.
    enum int PROPAGATION_REQUIRES_NEW = 3;
    /// Do not support a current transaction; rather always execute non-transactionally.
    enum int PROPAGATION_NOT_SUPPORTED = 4;
    /// Do not support a current transaction; throw an exception if a current transaction exists.
    enum int PROPAGATION_NEVER = 5;
    /// Execute within a nested transaction (a savepoint) if a current transaction exists, else behave like
    /// `PROPAGATION_REQUIRED`.
    enum int PROPAGATION_NESTED = 6;

    /// Use the default isolation level of the underlying datastore.
    enum int ISOLATION_DEFAULT = -1;
    /// Dirty reads, non-repeatable reads and phantom reads can occur. Same as `Connection.TRANSACTION_READ_UNCOMMITTED`.
    enum int ISOLATION_READ_UNCOMMITTED = 1;
    /// Dirty reads are prevented. Same as `Connection.TRANSACTION_READ_COMMITTED`.
    enum int ISOLATION_READ_COMMITTED = 2;
    /// Dirty reads and non-repeatable reads are prevented. Same as `Connection.TRANSACTION_REPEATABLE_READ`.
    enum int ISOLATION_REPEATABLE_READ = 4;
    /// Dirty reads, non-repeatable reads and phantom reads are prevented. Same as
    /// `Connection.TRANSACTION_SERIALIZABLE`.
    enum int ISOLATION_SERIALIZABLE = 8;

    /// Use the default timeout of the underlying transaction system, or none if timeouts are not supported.
    enum int TIMEOUT_DEFAULT = -1;

    /// The propagation behavior, one of the `PROPAGATION_` constants. Default: `PROPAGATION_REQUIRED`.
    int getPropagationBehavior();

    /// The isolation level, one of the `ISOLATION_` constants. Default: `ISOLATION_DEFAULT`.
    int getIsolationLevel();

    /// The transaction timeout in seconds. Default: `TIMEOUT_DEFAULT`.
    int getTimeout();

    /// Whether to optimize as a read-only transaction. Default: false.
    bool isReadOnly();

    /// The name of this transaction, or null. Default: null.
    string getName();

    /// A `TransactionDefinition` with defaults: `PROPAGATION_REQUIRED`, `ISOLATION_DEFAULT`, `TIMEOUT_DEFAULT`,
    /// not read-only, unnamed. Use it for customization purposes rather than a modifiable definition.
    static TransactionDefinition withDefaults() pure nothrow
    {
        return new StaticTransactionDefinition;
    }

    /// The Java default bodies.
    mixin template Defaults()
    {
        /// Default: `PROPAGATION_REQUIRED`.
        int getPropagationBehavior()
        {
            return TransactionDefinition.PROPAGATION_REQUIRED;
        }

        /// Default: `ISOLATION_DEFAULT`.
        int getIsolationLevel()
        {
            return TransactionDefinition.ISOLATION_DEFAULT;
        }

        /// Default: `TIMEOUT_DEFAULT`.
        int getTimeout()
        {
            return TransactionDefinition.TIMEOUT_DEFAULT;
        }

        /// Default: false.
        bool isReadOnly()
        {
            return false;
        }

        /// Default: null.
        string getName()
        {
            return null;
        }
    }
}

/// The `TransactionDefinition` of all defaults that `withDefaults` returns.
private final class StaticTransactionDefinition : TransactionDefinition
{
    mixin TransactionDefinition.Defaults;
}

/// Common representation of the current state of a transaction. Every method has a default (`Defaults`).
interface TransactionExecution
{
    /// The defined name of this transaction, possibly empty. Default: an empty string.
    string getTransactionName();

    /// Whether this transaction manages an actual transaction resource. Default: true.
    bool hasTransaction();

    /// Whether the transaction is new rather than participating in an existing one. Default: true.
    bool isNewTransaction();

    /// Whether the transaction is nested within another, as with a savepoint. Default: false.
    bool isNested();

    /// Whether the transaction is declared read-only. Default: false.
    bool isReadOnly();

    /// Mark the transaction rollback-only. Default: throws `UnsupportedOperationException`.
    void setRollbackOnly();

    /// Whether the transaction has been marked rollback-only. Default: false.
    bool isRollbackOnly();

    /// Whether the transaction has completed, by commit or rollback. Default: false.
    bool isCompleted();

    /// The Java default bodies.
    mixin template Defaults()
    {
        /// Default: an empty string.
        string getTransactionName()
        {
            return "";
        }

        /// Default: true.
        bool hasTransaction()
        {
            return true;
        }

        /// Default: true.
        bool isNewTransaction()
        {
            return true;
        }

        /// Default: false.
        bool isNested()
        {
            return false;
        }

        /// Default: false.
        bool isReadOnly()
        {
            return false;
        }

        /// Default: throws `UnsupportedOperationException`.
        void setRollbackOnly()
        {
            throw new UnsupportedOperationException("setRollbackOnly not supported");
        }

        /// Default: false.
        bool isRollbackOnly()
        {
            return false;
        }

        /// Default: false.
        bool isCompleted()
        {
            return false;
        }
    }
}

/// Interface that specifies an API to programmatically manage transaction savepoints in a generic fashion.
interface SavepointManager
{
    /// Create a new savepoint and return a handle to it. Throws `NestedTransactionNotSupportedException` if the
    /// underlying transaction does not support savepoints.
    Object createSavepoint();

    /// Roll back to the given savepoint. The savepoint is not released automatically.
    void rollbackToSavepoint(Object savepoint);

    /// Explicitly release the given savepoint.
    void releaseSavepoint(Object savepoint);
}

/// Representation of an ongoing transaction: status and savepoint management for transactional code.
interface TransactionStatus : TransactionExecution, SavepointManager
{
    /// Whether this transaction internally carries a savepoint. Default: false.
    bool hasSavepoint();

    /// Flush the underlying session to the datastore, if applicable. Default: nothing.
    void flush();

    /// The Java default bodies of `TransactionStatus` and `TransactionExecution`.
    mixin template Defaults()
    {
        mixin TransactionExecution.Defaults;

        /// Default: false.
        bool hasSavepoint()
        {
            return false;
        }

        /// Default: nothing.
        void flush()
        {
        }
    }
}

// ---------------------------------------------------------------------------------------------------------------
// Transaction managers

/// Marker interface for Spring transaction manager implementations, traditional or reactive.
interface TransactionManager
{
}

/// The central interface in Spring's imperative transaction infrastructure.
interface PlatformTransactionManager : TransactionManager
{
    /// Return a currently active transaction or create a new one, according to the specified propagation
    /// behavior; a null `definition` means the defaults.
    TransactionStatus getTransaction(TransactionDefinition definition);

    /// Commit the given transaction, with regard to its status: roll back instead if it was marked
    /// rollback-only.
    void commit(TransactionStatus status);

    /// Perform a rollback of the given transaction.
    void rollback(TransactionStatus status);
}

/// Callback interface for stateless listening to transaction creation and completion steps in a transaction
/// manager. Every method does nothing by default (deviation D-3: an abstract class).
abstract class TransactionExecutionListener
{
    /// Callback before the transaction begins.
    void beforeBegin(TransactionExecution)
    {
    }

    /// Callback after the transaction began, or failed to; `beginFailure` is the failure, or null.
    void afterBegin(TransactionExecution, Throwable)
    {
    }

    /// Callback before the transaction commits.
    void beforeCommit(TransactionExecution)
    {
    }

    /// Callback after the transaction committed, or failed to; `commitFailure` is the failure, or null.
    void afterCommit(TransactionExecution, Throwable)
    {
    }

    /// Callback before the transaction rolls back.
    void beforeRollback(TransactionExecution)
    {
    }

    /// Callback after the transaction rolled back, or failed to; `rollbackFailure` is the failure, or null.
    void afterRollback(TransactionExecution, Throwable)
    {
    }
}

/// Common configuration interface for transaction manager implementations with options for execution listeners.
interface ConfigurableTransactionManager : TransactionManager
{
    /// Specify the execution listeners for transactions of this manager.
    void setTransactionExecutionListeners(Collection!TransactionExecutionListener listeners);

    /// Return the registered execution listeners, as a mutable collection.
    Collection!TransactionExecutionListener getTransactionExecutionListeners();

    /// Conveniently register the given listener. Default: adds it to `getTransactionExecutionListeners()`.
    void addListener(TransactionExecutionListener listener);

    /// The Java default body.
    mixin template Defaults()
    {
        /// Default: adds `listener` to `getTransactionExecutionListeners()`.
        void addListener(TransactionExecutionListener listener)
        {
            getTransactionExecutionListeners().add(listener);
        }
    }
}

// ---------------------------------------------------------------------------------------------------------------
// Exceptions (R8)

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.transaction.TransactionException sha256:7d83fc1417076ba6d3ef5879401558de1b74d844e48c4d8df23e9147f1ed925b
/// Superclass for all transaction exceptions.
abstract class TransactionException : NestedRuntimeException
{
    /// Constructor for TransactionException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for TransactionException.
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

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.transaction.CannotCreateTransactionException sha256:3611d287f7687e5680ffa75a07d1d238df512a6d70c1573e08e714e5b60c49f6
/// Exception thrown when a transaction can't be created using an underlying transaction API such as JTA.
class CannotCreateTransactionException : TransactionException
{
    /// Constructor for CannotCreateTransactionException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for CannotCreateTransactionException.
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

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.transaction.TransactionUsageException sha256:344cbcacab7687befe36f4693eb6fc2c0c98df21f1e105473ae08f15567029d7
/// Superclass for exceptions caused by inappropriate usage of a Spring transaction API.
class TransactionUsageException : TransactionException
{
    /// Constructor for TransactionUsageException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for TransactionUsageException.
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

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.transaction.IllegalTransactionStateException sha256:eefb9e88b8dc0317f7bc55d6e563fcb483a7c24ec03581dfebf402a75d3466cd
/// Exception thrown when the existence or non-existence of a transaction amounts to an illegal state according to the
/// transaction propagation behavior that applies.
class IllegalTransactionStateException : TransactionUsageException
{
    /// Constructor for IllegalTransactionStateException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for IllegalTransactionStateException.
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

/// Exception that gets thrown when an invalid isolation level is specified, for example an unknown isolation
/// level.
class InvalidIsolationLevelException : TransactionUsageException
{
    /// Construct with the specified message.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line); // Java: super(msg), the cause left open (R8)
    }
}

/// Exception that gets thrown when an invalid timeout is specified, that is, the specified timeout valid is out
/// of range or the transaction manager implementation doesn't support timeouts.
class InvalidTimeoutException : TransactionUsageException
{
    private int timeout;

    /// Construct with the specified message and the invalid timeout value.
    this(string msg, int timeout, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line); // Java: super(msg), the cause left open (R8)
        this.timeout = timeout;
    }

    /// Return the invalid timeout value.
    int getTimeout() const pure nothrow @nogc
    {
        return timeout;
    }
}

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.transaction.NestedTransactionNotSupportedException sha256:0b1bf4f20a006a9585fece75bae57921b21244420df00884e16e7dd5b0c788dd
/// Exception thrown when attempting to work with a nested transaction but nested transactions are not supported by the
/// underlying backend.
class NestedTransactionNotSupportedException : CannotCreateTransactionException
{
    /// Constructor for NestedTransactionNotSupportedException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for NestedTransactionNotSupportedException.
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

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.transaction.NoTransactionException sha256:079ae33ce7a812427793bd8646a07bcbfcb11dde2d9f9ae61915cb04958e1df6
/// Exception thrown when an operation is attempted that relies on an existing transaction (such as setting rollback
/// status) and there is no existing transaction. This represents an illegal usage of the transaction API.
class NoTransactionException : TransactionUsageException
{
    /// Constructor for NoTransactionException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for NoTransactionException.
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

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.transaction.TransactionSuspensionNotSupportedException sha256:113ddba1176c97c2c3d8a5293e4061b74b352f00ced78f3d4c8811ef28e71a86
/// Exception thrown when attempting to suspend an existing transaction but transaction suspension is not supported by
/// the underlying backend.
class TransactionSuspensionNotSupportedException : CannotCreateTransactionException
{
    /// Constructor for TransactionSuspensionNotSupportedException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for TransactionSuspensionNotSupportedException.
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

/// Exception thrown when a general transaction system error is encountered, like on commit or rollback.
class TransactionSystemException : TransactionException
{
    private Throwable applicationException;

    /// Construct with the specified message and, optionally, the root cause.
    this(string msg, Throwable cause = null, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, cause, file, line);
    }

    /// Set an application exception that was thrown before this transaction exception, preserving the original
    /// exception despite the overriding `TransactionSystemException`.
    void initApplicationException(Throwable ex)
    {
        if (ex is null)
            throw new IllegalArgumentException("Application exception must not be null");
        if (applicationException !is null)
            throw new IllegalStateException(
                    "Already holding an application exception: " ~ javaToString(applicationException));
        applicationException = ex;
    }

    /// Return the application exception that was thrown before this transaction exception, if any.
    final Throwable getApplicationException() pure nothrow @nogc
    {
        return applicationException;
    }

    /// Return the exception that was the first to be thrown within the failed transaction: the application
    /// exception, if any, or the `TransactionSystemException`'s own cause.
    Throwable getOriginalException()
    {
        return applicationException !is null ? applicationException : getCause();
    }

    /// `contains` with a type parameter (R4), declared again because the override below hides the inherited one.
    bool contains(T : Throwable)()
    {
        return contains(typeid(T));
    }

    /// Also matches the application exception.
    override bool contains(const TypeInfo_Class exType)
    {
        if (super.contains(exType))
            return true;
        return exType !is null && applicationException !is null
            && (typeid(applicationException) is exType || exType.isBaseOf(typeid(applicationException)));
    }
}

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.transaction.TransactionTimedOutException sha256:5e31eaece0694157d276cbe7c21af60833e2aeb1946aa717dcf6b3a6526c6e81
/// Exception to be thrown when a transaction has timed out. Thrown by Spring's local transaction strategies if the
/// deadline for a transaction has been reached when an operation is attempted, according to the timeout specified for
/// the given transaction. Beyond such checks before each transactional operation, Spring's local transaction strategies
/// will also pass appropriate timeout values to resource operations (for example to JDBC Statements, letting the JDBC
/// driver respect the timeout). Such operations will usually throw native resource exceptions (for example, JDBC
/// SQLExceptions) if their operation timeout has been exceeded, to be converted to Spring's DataAccessException in the
/// respective DAO (which might use Spring's JdbcTemplate, for example). In a JTA environment, it is up to the JTA
/// transaction coordinator to apply transaction timeouts. Usually, the corresponding JTA-aware connection pool will
/// perform timeout checks and throw corresponding native resource exceptions (for example, JDBC SQLExceptions).
class TransactionTimedOutException : TransactionException
{
    /// Constructor for TransactionTimedOutException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for TransactionTimedOutException.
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

// port:generated port-skeleton/1 spring-framework@v7.1.0 org.springframework.transaction.UnexpectedRollbackException sha256:82b5349edb8209885998e226a8dbd1cc0f25a460b0fa7d1fe4e801695e5625a7
/// Thrown when an attempt to commit a transaction resulted in an unexpected rollback.
class UnexpectedRollbackException : TransactionException
{
    /// Constructor for UnexpectedRollbackException.
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super(msg, file, line);
    }

    /// Constructor for UnexpectedRollbackException.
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

/// Exception that represents a transaction failure caused by a heuristic decision on the side of the transaction
/// coordinator.
class HeuristicCompletionException : TransactionException
{
    /// Unknown outcome state.
    enum int STATE_UNKNOWN = 0;
    /// Committed outcome state.
    enum int STATE_COMMITTED = 1;
    /// Rolled back outcome state.
    enum int STATE_ROLLED_BACK = 2;
    /// Mixed outcome state.
    enum int STATE_MIXED = 3;

    private int outcomeState;

    /// The text for an outcome state.
    static string getStateString(int state) pure nothrow @nogc
    {
        switch (state)
        {
        case STATE_COMMITTED:
            return "committed";
        case STATE_ROLLED_BACK:
            return "rolled back";
        case STATE_MIXED:
            return "mixed";
        default:
            return "unknown";
        }
    }

    /// Constructor for `HeuristicCompletionException`.
    this(int outcomeState, Throwable cause, string file = __FILE__, size_t line = __LINE__) pure nothrow
    {
        super("Heuristic completion: outcome state is " ~ getStateString(outcomeState), cause, file, line);
        this.outcomeState = outcomeState;
    }

    /// Return the outcome state of the transaction state, as one of the constants in this class.
    int getOutcomeState() const pure nothrow @nogc
    {
        return outcomeState;
    }
}
