// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
/// UnresolvedPermission and LDAPCertStoreParameters bodies the porter's oracle cannot replay (certificate arrays,
/// object results); the expected values were recorded on Temurin 21.0.13.
module unresolved_permission_and_ldap_parameters_test;

import flint.java.lang.nullpointerexception : NullPointerException;
import flint.java.security.cert.ldapcertstoreparameters : LDAPCertStoreParameters;
import flint.java.security.unresolvedpermission : UnresolvedPermission;
import std.exception : collectException;

@safe:

@("UnresolvedPermission hashes and compares its type, name and actions")
unittest
{
    auto permission = new UnresolvedPermission("t", "n", "a", null);
    assert(permission.hashCode() == 123);
    assert(new UnresolvedPermission("type", null, null, null).hashCode() == 3_575_610);
    assert(permission.equals(new UnresolvedPermission("t", "n", "a", null)));
    assert(!permission.equals(new UnresolvedPermission("t", "n", "b", null)));
    assert(permission.getUnresolvedCerts() is null);
    const thrown = collectException(new UnresolvedPermission(null, "n", "a", null));
    assert(thrown !is null && typeid(thrown) is typeid(NullPointerException) && thrown.msg == "type can't be null");
}

@("LDAPCertStoreParameters prints and clones its server name and port")
unittest
{
    assert(new LDAPCertStoreParameters("ldap.example", 636)
            .toString() == "LDAPCertStoreParameters: [\n  serverName: ldap.example\n  port: 636\n]");
    auto copy = new LDAPCertStoreParameters("h", 1).clone().get!LDAPCertStoreParameters();
    assert(copy.getServerName() == "h" && copy.getPort() == 1);
}
