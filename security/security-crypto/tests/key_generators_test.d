// Ported from spring-security 7.2.0: crypto/src/test/java/org/springframework/security/crypto/keygen/KeyGeneratorsTests.java
/*
 * Copyright 2004-present the original author or authors.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *      https://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */
// Modified by the Flint authors.

module key_generators_test;

import flint.security.crypto.keygen : KeyGenerators;

@safe:

@("KeyGeneratorsTests.secureRandom")
unittest
{
    auto generator = KeyGenerators.secureRandom();
    assert(generator.getKeyLength() == 8);
    const first = generator.generateKey();
    assert(first.length == 8);
    assert(generator.generateKey() != first);
}

@("KeyGeneratorsTests.string")
unittest
{
    auto generator = KeyGenerators.string();
    const first = generator.generateKey();
    assert(first.length == 16);
    foreach (digit; first)
        assert((digit >= '0' && digit <= '9') || (digit >= 'a' && digit <= 'f'));
    assert(generator.generateKey() != first);
}
