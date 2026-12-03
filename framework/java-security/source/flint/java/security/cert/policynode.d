/*
 * Copyright (c) 2000, 2013, Oracle and/or its affiliates. All rights reserved.
 * DO NOT ALTER OR REMOVE COPYRIGHT NOTICES OR THIS FILE HEADER.
 *
 * This code is free software; you can redistribute it and/or modify it
 * under the terms of the GNU General Public License version 2 only, as
 * published by the Free Software Foundation.  Oracle designates this
 * particular file as subject to the "Classpath" exception as provided
 * by Oracle in the LICENSE file that accompanied this code.
 *
 * This code is distributed in the hope that it will be useful, but WITHOUT
 * ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
 * FITNESS FOR A PARTICULAR PURPOSE.  See the GNU General Public License
 * version 2 for more details (a copy is included in the LICENSE file that
 * accompanied this code).
 *
 * You should have received a copy of the GNU General Public License version
 * 2 along with this work; if not, write to the Free Software Foundation,
 * Inc., 51 Franklin St, Fifth Floor, Boston, MA 02110-1301 USA.
 *
 * Please contact Oracle, 500 Oracle Parkway, Redwood Shores, CA 94065 USA
 * or visit www.oracle.com if you need additional information or have any
 * questions.
 */
// Ported from openjdk 21.0.13: src/java.base/share/classes/java/security/cert/
// PolicyNode.java
// Modified by the Flint authors.

/// The Java type `java.security.cert.PolicyNode`.
module flint.java.security.cert.policynode;

import flint.java.security.cert.policyqualifierinfo : PolicyQualifierInfo;
import flint.engine.aot.any : Any;
import flint.java.util.iterator : Iterator;
import flint.java.util.set : Set;

@safe:

// port:generated port-skeleton/1 openjdk@21.0.13 java.security.cert.PolicyNode sha256:377f0c106571b4b014d50678101155f72eb5419e9928a6b35d1d6166f17f1a4e
/// An immutable valid policy tree node as defined by the PKIX certification path validation algorithm. One of the
/// outputs of the PKIX certification path validation algorithm is a valid policy tree, which includes the policies that
/// were determined to be valid, how this determination was reached, and any policy qualifiers encountered. This tree is
/// of depth n, where n is the length of the certification path that has been validated. Most applications will not need
/// to examine the valid policy tree. They can achieve their policy processing goals by setting the policy-related
/// parameters in `PKIXParameters`. However, the valid policy tree is available for more sophisticated applications,
/// especially those that process policy qualifiers. `PKIXCertPathValidatorResult.getPolicyTree` returns the root node
/// of the valid policy tree. The tree can be traversed using the `getChildren` and `getParent` methods. Data about a
/// particular node can be retrieved using other methods of `PolicyNode`. Concurrent Access All `PolicyNode` objects
/// must be immutable and thread-safe. Multiple threads may concurrently invoke the methods defined in this class on a
/// single `PolicyNode` object (or more than one) with no ill effects. This stipulation applies to all public fields and
/// methods of this class and any added or overridden by subclasses.
interface PolicyNode
{
    /// Returns the parent of this node, or `null` if this is the root node.
    PolicyNode getParent();

    /// Returns an iterator over the children of this node. Any attempts to modify the children of this node through the
    /// `Iterator`'s remove method must throw an `UnsupportedOperationException`.
    Iterator!PolicyNode getChildren();

    /// Returns the depth of this node in the valid policy tree.
    int getDepth();

    /// Returns the valid policy represented by this node.
    string getValidPolicy();

    /// Returns the set of policy qualifiers associated with the valid policy represented by this node.
    Set!(PolicyQualifierInfo) getPolicyQualifiers();

    /// Returns the set of expected policies that would satisfy this node's valid policy in the next certificate to be
    /// processed.
    Set!(string) getExpectedPolicies();

    /// Returns the criticality indicator of the certificate policy extension in the most recently processed
    /// certificate.
    bool isCritical();
}
// port:end
