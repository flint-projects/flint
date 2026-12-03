// SPDX-License-Identifier: GPL-2.0-only WITH Classpath-exception-2.0
// Copyright 2026 The Flint authors
/// The Java package `java.lang.ref` (R19: `ref_`): references over the `gc.weak` engine.
module flint.java.lang.ref_;

public import flint.java.lang.ref_.cleaner : Cleaner;
public import flint.java.lang.ref_.phantomreference : PhantomReference;
public import flint.java.lang.ref_.reference : Reference;
public import flint.java.lang.ref_.referencequeue : ReferenceQueue;
public import flint.java.lang.ref_.softreference : SoftReference;
public import flint.java.lang.ref_.weakreference : WeakReference;

@safe:
