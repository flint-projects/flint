#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 The Flint authors
"""Compiled JDK packages in the tree (ADR-038 rule 6; compiler-ir.md 1.22): write and check the compiler's output that
replaced a hand package.

    python3 tools/jdk_cutover.py write [--tree DIR]           # copy the listed types' modules from a compiled tree
    python3 tools/jdk_cutover.py check [--tree DIR] [--jtree DIR]

policy/compiled-packages.json (flint.compiled-packages/1) lists, per framework package that cut over, the Java
top-level types whose compiled modules it holds; the one package marked `"runtime": true` also holds every module of
the compiler's generated runtime that a listed type reaches (the runtime has no Java type). Those files are
`flint-porter compile-library` output, byte for byte: one module per type, at the tree's own path under the package's
`source/` directory. The compiler's prefix map (C7, driven by this policy) gives a listed type's module the hand
module's name (`flint.java.<...>`), so users change no imports; the rest of the tree keeps the parallel prefix
`flint.jdk`. Nothing else lives under the package's `source/`, and the files are never edited by hand: a change comes
from the compiler, its tables or the pinned upstream, and `write` copies it in. Their regions carry the
compile-library tag (C6), which the porter gate leaves to this check.

`check` is the regeneration gate. Without --tree it emits the whole library into a scratch tree
(`tools/compile_library.py emit`, the census's own options: O4 on, build-time initialization on) from the jtree
corpus, then compares every listed module with the committed file. It fails on:
- a listed type the compiler doesn't emit;
- a committed file that differs from the compiler's, is missing, or isn't listed (a stale or hand-written module);
- a compiled import that leaves the package for a module no other compiled package holds, or for one whose package
  isn't a declared dependency (policy/framework.json): a cut-over package's closure is compiled code only;
- a type listed by two packages.
Missing inputs (flint-porter, the jtree corpus, the compiled tree's census) are errors, never passes: exit 2, as
the merge train reads "could not run"; failures exit 1. Run it under tools/measure_queue.py hold on venus: the emit
takes about 40 s and 2 GB.
"""
import argparse
import filecmp
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCHEMA = 'flint.compiled-packages/1'
DEFAULT_JTREE = os.path.join(ROOT, '.flint', 'compile-lib', 'jtree-full')
IMPORT = re.compile(r'^\s*(?:public\s+|static\s+)*import\s+([\w.]+)', re.M)


class MissingInput(Exception):
    """An input the check needs is absent: exit 2, never a pass."""


def load_policy():
    path = os.path.join(ROOT, 'policy', 'compiled-packages.json')
    data = json.load(open(path, encoding='utf-8'))
    if data.get('schema') != SCHEMA:
        raise SystemExit('%s: schema is not %s' % (path, SCHEMA))
    return data


def load_tree(tree):
    path = os.path.join(tree, 'census.json')
    if not os.path.isfile(path):
        raise MissingInput('%s is missing; emit the tree first (tools/compile_library.py emit)' % path)
    census = json.load(open(path, encoding='utf-8'))
    modules = {}
    for m in census['modules']['list']:
        modules[m['java']] = m
    return census, modules


MODULE = re.compile(r'^module\s+([\w.]+);', re.M)


def tree_modules(tree):
    """{module: tree file} for every D file under the tree's packages, the runtime the census doesn't list included."""
    out = {}
    for dirpath, _dirs, files in sorted(os.walk(os.path.join(tree, 'packages'))):
        for f in sorted(files):
            if f.endswith('.d'):
                path = os.path.join(dirpath, f)
                with open(path, encoding='utf-8') as handle:
                    m = MODULE.search(handle.read(8192))
                if m:
                    out[m.group(1)] = path
    return out


def runtime_closure(starts, runtime):
    """The generated runtime modules (no census type) the given tree files reach, through runtime modules only."""
    seen, todo = set(), list(starts)
    while todo:
        with open(todo.pop(), encoding='utf-8') as f:
            text = f.read()
        for imported in IMPORT.findall(text):
            if imported in runtime and imported not in seen:
                seen.add(imported)
                todo.append(runtime[imported])
    return seen


def selection(policy, census, modules, tree):
    """{package: {module: (tree file, path under source/)}} and the problems found selecting it."""
    problems, chosen, owner = [], {}, {}
    # every module the tree declares: the Java types' (census) and the generated runtime's
    files = tree_modules(tree)
    typed = {m['module'] for m in modules.values()}
    compiled = typed | set(files)
    runtime = {m: p for m, p in files.items() if m not in typed}
    for package, entry in sorted(policy['packages'].items()):
        chosen[package] = {}
        for java in entry['types']:
            m = modules.get(java)
            if m is None:
                problems.append('%s: %s is not emitted by the compiler (%s)' % (
                    package, java, census['types'].get('refusedTypes', {}).get(java, 'not in the corpus')))
                continue
            if m['module'] in owner:
                problems.append('%s: %s is already held by %s' % (package, java, owner[m['module']]))
                continue
            owner[m['module']] = package
            rel = m['path'].split('/source/', 1)[1]
            chosen[package][m['module']] = (os.path.join(tree, m['path']), rel)
    # the package that holds the runtime ("runtime": true) holds every runtime module a listed type reaches
    holders = sorted(p for p, e in policy['packages'].items() if e.get('runtime'))
    if len(holders) > 1:
        problems.append('only one package holds the generated runtime: %s' % ', '.join(holders))
    if holders:
        starts = [path for mods in chosen.values() for path, _rel in mods.values()]
        for module in sorted(runtime_closure(starts, runtime)):
            path = runtime[module]
            owner[module] = holders[0]
            chosen[holders[0]][module] = (path, os.path.relpath(path, tree).split('/source/', 1)[1])
    framework = json.load(open(os.path.join(ROOT, 'policy', 'framework.json'), encoding='utf-8'))['modules']
    for package, mods in chosen.items():
        deps = set(framework.get(package, {}).get('dependencies', []))
        if package not in framework:
            problems.append('%s: not a policy/framework.json module' % package)
        for module, (path, _rel) in sorted(mods.items()):
            text = open(path, encoding='utf-8').read()
            for imported in sorted(set(IMPORT.findall(text))):
                # every compiled module, under the parallel prefix or a hand name from C7's prefix map
                if imported not in compiled or imported in mods:
                    continue
                held = owner.get(imported)
                if held is None:
                    problems.append('%s: %s imports %s, which no compiled package holds' % (package, module, imported))
                elif held not in deps:
                    problems.append('%s: %s imports %s from %s, not a declared dependency' % (
                        package, module, imported, held))
    return chosen, problems


def committed(package):
    base = os.path.join(ROOT, 'framework', package, 'source')
    out = {}
    for dirpath, _dirs, files in os.walk(base):
        for f in files:
            p = os.path.join(dirpath, f)
            out[os.path.relpath(p, base)] = p
    return out


def emit(jtree, out):
    # The train's worktree links the shared corpus (~/.flint/cache/compile-lib/jtree-full); flint-porter walks its
    # --jtree with Go's WalkDir, which does not descend into a symlinked root and found "no .jtree.json files"
    # (train 2026-12-04 19:53Z). Hand it the resolved directory.
    jtree = os.path.realpath(jtree)
    if not os.path.isdir(jtree):
        raise MissingInput('the jtree corpus %s is missing (tools/porter/jtree_corpus.py writes it)' % jtree)
    porter = os.path.join(ROOT, '.flint', 'bin', 'flint-porter')
    if not os.path.isfile(porter):
        raise MissingInput('%s is missing; build it from tools/porter' % porter)
    proc = subprocess.run([sys.executable, os.path.join(ROOT, 'tools', 'compile_library.py'), 'emit', '--out', out,
                           '--jtree', jtree], capture_output=True, text=True)
    if proc.returncode != 0:
        sys.stderr.write(proc.stderr[-4000:])
        raise SystemExit('jdk_cutover: the emit failed (exit %d)' % proc.returncode)


def write(args):
    policy = load_policy()
    census, modules = load_tree(args.tree)
    chosen, problems = selection(policy, census, modules, args.tree)
    if problems:
        print('\n'.join(problems), file=sys.stderr)
        return 1
    for package, mods in chosen.items():
        want = {rel: path for path, rel in mods.values()}
        for rel, path in committed(package).items():
            if rel not in want:
                os.remove(path)
        base = os.path.join(ROOT, 'framework', package, 'source')
        for rel, path in sorted(want.items()):
            dest = os.path.join(base, rel)
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            shutil.copyfile(path, dest)
        for dirpath, dirs, files in os.walk(base, topdown=False):
            if not dirs and not files and dirpath != base:
                os.rmdir(dirpath)
        print('%s: %d compiled modules' % (package, len(want)))
    return 0


def compare(policy, tree):
    census, modules = load_tree(tree)
    chosen, problems = selection(policy, census, modules, tree)
    for package, mods in chosen.items():
        want = {rel: path for path, rel in mods.values()}
        have = committed(package)
        for rel in sorted(set(want) | set(have)):
            if rel not in have:
                problems.append('%s: source/%s is missing; run tools/jdk_cutover.py write' % (package, rel))
            elif rel not in want:
                problems.append('%s: source/%s is not compiler output for a listed type' % (package, rel))
            elif not filecmp.cmp(want[rel], have[rel], shallow=False):
                problems.append('%s: source/%s differs from the compiler\'s output' % (package, rel))
    return chosen, problems


def check(args):
    policy = load_policy()
    if args.tree:
        chosen, problems = compare(policy, args.tree)
    else:
        if not os.path.isdir(args.jtree):
            raise MissingInput('the jtree corpus %s is missing (tools/porter/jtree_corpus.py writes it)' % args.jtree)
        os.makedirs(os.path.join(ROOT, '.flint'), exist_ok=True)
        scratch = tempfile.mkdtemp(prefix='jdk-cutover-', dir=os.path.join(ROOT, '.flint'))
        try:
            emit(args.jtree, os.path.join(scratch, 'tree'))
            chosen, problems = compare(policy, os.path.join(scratch, 'tree'))
        finally:
            shutil.rmtree(scratch, ignore_errors=True)
    report = {'packages': {p: sorted(m) for p, m in chosen.items()}, 'failures': problems}
    print(json.dumps(report, indent=1))
    return 1 if problems else 0


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('command', choices=['write', 'check'])
    ap.add_argument('--tree', help='an emitted compile-library tree (write: required; check: skips the emit)')
    ap.add_argument('--jtree', default=DEFAULT_JTREE)
    args = ap.parse_args(argv)
    try:
        if args.command == 'write':
            if not args.tree:
                ap.error('write needs --tree')
            return write(args)
        return check(args)
    except MissingInput as missing:
        print('jdk_cutover: %s' % missing, file=sys.stderr)
        return 2


if __name__ == '__main__':
    sys.exit(main())
