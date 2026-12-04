# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 The Flint authors
"""tools/compile_library.py: the build cache's key reads everything a module's check reads."""
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))

import compile_library  # noqa: E402

NPE = '''module flint.jdk.java.lang.nullpointerexception;

class NullPointerException : Exception
{
    this() %s
    {
        // port:translated java.lang.NullPointerException#<init>()
        super(null);
    }
}
'''
NULLCHECK = '''module flint.jdk.internal.nullcheck;

import flint.jdk.java.lang.nullpointerexception : NullPointerException;

noreturn throwNullPointerException() pure
{
    throw new NullPointerException();
}
'''
USER = '''module flint.jdk.java.lang.user;

class User
{
    void f()
    {
        // port:translated java.lang.User#f()
        import flint.jdk.java.lang.nullpointerexception : NullPointerException;
        throw new NullPointerException();
    }
}
'''


def tree(root, npe_attrs):
    """A built tree: the census lists NullPointerException and User (User imports it inside a body only); the
    runtime's nullcheck module isn't in the census, as compile-library's runtime modules aren't."""
    out = Path(root) / 'tree'
    src = out / 'packages' / 'core' / 'source' / 'flint' / 'jdk'
    for rel, text in {'java/lang/nullpointerexception.d': NPE % npe_attrs, 'internal/nullcheck.d': NULLCHECK,
                      'java/lang/user.d': USER}.items():
        (src / rel).parent.mkdir(parents=True, exist_ok=True)
        (src / rel).write_text(text)
    modules = [{'module': 'flint.jdk.java.lang.nullpointerexception',
                'path': 'packages/core/source/flint/jdk/java/lang/nullpointerexception.d', 'imports': []},
               {'module': 'flint.jdk.java.lang.user', 'path': 'packages/core/source/flint/jdk/java/lang/user.d',
                'imports': []}]
    (out / 'census.json').write_text(json.dumps({'modules': {'list': modules}}))
    (out / 'probes.json').write_text('[]')
    return compile_library.Tree(str(out))


def keys(t):
    return {m: compile_library.cache_key(t, t.comp_of[m], b'head') for m in t.modules}


class CacheKeyTest(unittest.TestCase):
    def test_a_dependency_constructor_attributes_change_the_key(self):
        with tempfile.TemporaryDirectory() as a, tempfile.TemporaryDirectory() as b:
            pure, impure = keys(tree(a, 'pure nothrow @nogc')), keys(tree(b, ''))
        # the runtime module the census doesn't list, and the module importing it inside a body, rebuild
        self.assertNotEqual(pure['flint.jdk.internal.nullcheck'], impure['flint.jdk.internal.nullcheck'])
        self.assertNotEqual(pure['flint.jdk.java.lang.user'], impure['flint.jdk.java.lang.user'])

    def test_closure_follows_lazily_importing_templates(self):
        # C13b: AssertionError(float), an ordinary constructor, instantiated the runtime's lazily importing
        # javaFloatingString in java-throwables' own module; as a ()-template it leaves serde to its callers
        import tempfile
        with tempfile.TemporaryDirectory() as out:
            src = os.path.join(out, 'packages', 'core', 'source', 't')
            os.makedirs(src)
            files = {
                'strings.d': 'module t.strings;\n\nstring javaString(int value) pure nothrow\n{\n    return null;\n}\n\n'
                             'string javaFloatingString(F)(F value) pure nothrow\n        if (is(F == float))\n{\n'
                             '    return imported!"flint.serde.java_number".javaFloatString(value);\n}\n',
                'eager.d': 'module t.eager;\n\nclass A\n{\n    this(float m)\n    {\n'
                           '        import t.strings : javaFloatingString;\n        auto s = javaFloatingString(m);\n    }\n}\n',
                'lazy_.d': 'module t.lazy_;\n\nclass B\n{\n    this()(float m)\n    {\n'
                           '        import t.strings : javaFloatingString;\n        auto s = javaFloatingString(m);\n    }\n\n'
                           '    this(int m)\n    {\n        import t.strings : javaString;\n        auto s = javaString(m);\n    }\n}\n',
            }
            for name, text in files.items():
                with open(os.path.join(src, name), 'w', encoding='utf-8') as f:
                    f.write(text)
            _, outside = compile_library.closure(out, ['t.eager'])
            self.assertEqual(outside, ['flint.serde.java_number'])
            _, outside = compile_library.closure(out, ['t.lazy_'])
            self.assertEqual(outside, [])
            _, outside = compile_library.closure(out, ['t.strings'])
            self.assertEqual(outside, [])

    def test_text_imports(self):
        text = ('module a;\nimport b.c : D;\nstatic import e.f;\nvoid g()\n{\n    import h.i : J, K;\n'
                '    import x = y.z;\n}\nimport p, q.r;\n// the importance of imports\n'
                'static void s()(imported!"l.m".N n) {}\n')
        self.assertEqual(compile_library.text_imports(text), {'b.c', 'e.f', 'h.i', 'y.z', 'p', 'q.r', 'l.m'})

    def test_interface_keeps_the_bodies_d_infers_attributes_from(self):
        text = ('class A\n{\n    int f()\n    {\n        // port:translated a.A#f()\n        return 1;\n    }\n\n'
                '    int g()()\n    {\n        // port:translated a.A#g()\n        return 2;\n    }\n}\n')
        iface = compile_library.interface_text(text)
        self.assertNotIn('return 1;', iface)
        self.assertIn('return 2;', iface)


if __name__ == '__main__':
    unittest.main()
