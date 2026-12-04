#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 The Flint authors
"""Rewrite selective imports of cut-over Java types to each type's own module (ADR-038 cutover; Q10 of
coordination notes/engine-reports/cutover-2.md).

    python3 tools/rewrite_imports.py --tree DIR --package java-throwables [--write]
    python3 tools/rewrite_imports.py --tree DIR --types java.lang.IllegalArgumentException,... [--write]

A hand module sometimes declares several Java types (flint.java.lang.runtimeexception holds RuntimeException,
IllegalArgumentException and IllegalStateException). The compiler emits one module per type, and C7 names it
`flint.<java package>.<leaf>` (the tree's prefix replaced by `flint`), so an import of such a type from the hand
aggregate no longer resolves once the type cuts over. For every listed type whose hand module (its
api/framework/mapping.json row) differs from its own compiled module, every `import <hand module> : ..., Name, ...;`
in the repository's D sources loses `Name`, and `import <own module> : Name;` follows it with the same indentation
and qualifiers (`public`, `static`); a renamed import keeps its alias. An import left with no names is replaced. The
other spellings of the hand path move too: `imported!"<hand module>".Name` and a fully qualified
`<hand module>.Name`.
Lines are wrapped at 120 columns with a four-space continuation, as dfmt writes them. A whole-module import of a hand
aggregate gains a selective import of each listed type the file names.

Package re-exports (`public import flint.java.lang.runtimeexception : IllegalArgumentException` in
flint/java/lang/package.d) are rewritten the same way, so imports through the package stay as they are. Sources of
compiled packages (policy/compiled-packages.json), build output and test data are never touched. The rewrite is
deterministic and idempotent: a second run changes nothing. Without --write it reports what it would change and
exits 0; --check exits 1 when anything would change.
"""
import argparse
import collections
import json
import os
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TREES = ('framework', 'boot', 'packages', 'security', 'apps', 'benchmarks', 'examples', 'starters', 'ai', 'tests')
SKIP_DIRS = {'.flint', '.git', '.tools', '.dub', 'build', 'artifacts', 'testdata', 'node_modules'}
WIDTH = 120
STATEMENT = re.compile(r'^(?P<indent>[ \t]*)(?P<quals>(?:(?:public|static|private|package)\s+)*)import\s+'
                       r'(?P<module>[\w.]+)\s*(?P<colon>:\s*(?P<names>[^;]*))?;[ \t]*$', re.M)
IDENT = re.compile(r'[A-Za-z_]\w*')


def load_json(path):
    with open(path, encoding='utf-8') as f:
        return json.load(f)


def own_modules(tree, types):
    """{java type: (own module, D name)} from the compiled tree's layout; problems for types it can't place."""
    census = load_json(os.path.join(tree, 'census.json'))
    prefix = census['prefix'] + '.'
    by_java = {m['java']: m for m in census['modules']['list']}
    out, problems = {}, []
    for java in types:
        m = by_java.get(java)
        if m is None:
            problems.append('%s: the compiled tree has no module for it' % java)
            continue
        module = m['module']
        if module.startswith(prefix):
            module = 'flint.' + module[len(prefix):]
        with open(os.path.join(tree, m['path']), encoding='utf-8') as f:
            text = f.read()
        d = re.search(r'^(?:(?:abstract|final)\s+)*(?:class|interface|struct|enum)\s+(\w+)', text, re.M)
        out[java] = (module, d.group(1) if d else java.rsplit('.', 1)[1])
    return out, problems


def moves(root, tree, types):
    """{hand module: {D name: own module}} for the listed types whose hand module differs from their own."""
    mapping = load_json(os.path.join(root, 'api', 'framework', 'mapping.json'))['elements']
    own, problems = own_modules(tree, types)
    table = collections.defaultdict(dict)
    for java in sorted(own):
        module, dname = own[java]
        row = mapping.get(java) or {}
        d = row.get('d')
        if not d or '.' not in d:
            continue  # no hand symbol: nothing imports it by a hand path
        hand_module, hand_name = d.rsplit('.', 1)
        if hand_name != dname:
            problems.append('%s: the hand D name %s differs from the compiled %s; rename by hand' % (
                java, hand_name, dname))
            continue
        if hand_module != module:
            table[hand_module][hand_name] = module
    return table, problems


def sources(root, compiled_dirs):
    for top in TREES:
        base = os.path.join(root, top)
        for dirpath, dirs, files in os.walk(base):
            dirs[:] = sorted(d for d in dirs if d not in SKIP_DIRS and not d.startswith('.'))
            rel_dir = os.path.relpath(dirpath, root).replace(os.sep, '/') + '/'
            if any(rel_dir.startswith(c) for c in compiled_dirs):
                continue
            for f in sorted(files):
                if f.endswith('.d'):
                    yield os.path.join(dirpath, f)


def compiled_dirs(root):
    path = os.path.join(root, 'policy', 'compiled-packages.json')
    if not os.path.isfile(path):
        return []
    framework = load_json(os.path.join(root, 'policy', 'framework.json'))['modules']
    return sorted((framework.get(p, {}).get('directory') or 'framework/' + p).rstrip('/') + '/source/'
                  for p in load_json(path)['packages'])


def statement(indent, quals, module, names):
    """One import, wrapped at WIDTH with a four-space continuation."""
    head = '%s%simport %s : ' % (indent, quals, module)
    lines, line = [], head
    for i, name in enumerate(names):
        piece = name + (',' if i < len(names) - 1 else ';')
        candidate = line + ('' if line in (head, indent + '    ') else ' ') + piece
        if len(candidate) > WIDTH and line not in (head, indent + '    '):
            lines.append(line)
            line = indent + '    ' + piece
        else:
            line = candidate
    lines.append(line)
    return '\n'.join(lines)


def split_names(text):
    names = []
    for part in text.split(','):
        part = ' '.join(re.sub(r'//[^\n]*', '', part).split())
        if part:
            names.append(part)
    return names


def rewrite(text, table):
    """(new text, [(hand module, name, own module)]) for one file."""
    changes = []
    tokens = None

    def replace(m):
        nonlocal tokens
        module = m.group('module')
        if module not in table:
            return m.group(0)
        indent, quals = m.group('indent'), ' '.join(m.group('quals').split())
        quals = quals + ' ' if quals else ''
        targets = table[module]
        if m.group('colon') is None:
            # a whole-module import: add the listed types this file names
            if tokens is None:
                tokens = set(IDENT.findall(re.sub(r'//[^\n]*', '', text)))
            # a type already imported from its own module (a previous run) is not added again
            added = [n for n in sorted(targets) if n in tokens and not re.search(
                r'import\s+%s\s*:[^;]*\b%s\b' % (re.escape(targets[n]), re.escape(n)), text)]
            if not added:
                return m.group(0)
            changes.extend((module, n, targets[n]) for n in added)
            return '\n'.join([m.group(0)] + [statement(indent, quals, targets[n], [n]) for n in added])
        keep, moved = [], []
        for name in split_names(m.group('names')):
            real = name.split('=')[-1].strip()
            (moved if real in targets else keep).append(name)
        if not moved:
            return m.group(0)
        out = [statement(indent, quals, module, keep)] if keep else []
        for name in moved:
            target = targets[name.split('=')[-1].strip()]
            changes.append((module, name, target))
            out.append(statement(indent, quals, target, [name]))
        return '\n'.join(out)

    text = STATEMENT.sub(replace, text)

    # the other spellings of a hand path: `imported!"module".Name` and a fully qualified `module.Name`
    def lazy(m):
        target = table.get(m.group('module'), {}).get(m.group('name'))
        if target is None:
            return m.group(0)
        changes.append((m.group('module'), m.group('name'), target))
        return m.group(0).replace(m.group('module'), target, 1)

    text = LAZY.sub(lazy, text)
    return QUALIFIED.sub(lazy, text), changes


LAZY = re.compile(r'imported!"(?P<module>[\w.]+)"\s*\.\s*(?P<name>\w+)')
QUALIFIED = re.compile(r'(?<![\w."])(?P<module>flint(?:\.\w+)+)\.(?P<name>[A-Z]\w*)\b')


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('--tree', required=True, help='an emitted compile-library tree (its census and modules)')
    ap.add_argument('--root', default=ROOT)
    group = ap.add_mutually_exclusive_group(required=True)
    group.add_argument('--package', help='the types policy/compiled-packages.json lists for this package')
    group.add_argument('--types', help='comma-separated Java types')
    group.add_argument('--types-file', help='a file with one Java type per line')
    ap.add_argument('--write', action='store_true', help='rewrite the files (default: report only)')
    ap.add_argument('--check', action='store_true', help='exit 1 when any file would change')
    ap.add_argument('--json', help='write the report here')
    args = ap.parse_args(argv)
    root = os.path.abspath(args.root)
    if args.package:
        types = load_json(os.path.join(root, 'policy', 'compiled-packages.json'))['packages'][args.package]['types']
    elif args.types:
        types = [t.strip() for t in args.types.split(',') if t.strip()]
    else:
        types = [line.strip() for line in open(args.types_file, encoding='utf-8') if line.strip()]
    table, problems = moves(root, args.tree, types)
    files = collections.Counter()
    per_name = collections.Counter()
    changed = []
    for path in sources(root, compiled_dirs(root)):
        with open(path, encoding='utf-8') as f:
            text = f.read()
        new, changes = rewrite(text, table)
        if not changes:
            continue
        rel = os.path.relpath(path, root)
        changed.append(rel)
        files[rel] = len(changes)
        for module, name, target in changes:
            per_name['%s : %s -> %s' % (module, name.split('=')[-1].strip(), target)] += 1
        if args.write:
            with open(path, 'w', encoding='utf-8') as f:
                f.write(new)
    report = {'types': len(types), 'moves': {m: dict(sorted(t.items())) for m, t in sorted(table.items())},
              'files': len(changed), 'imports': sum(files.values()), 'byName': dict(sorted(per_name.items())),
              'changed': changed, 'problems': problems, 'written': args.write}
    if args.json:
        with open(args.json, 'w', encoding='utf-8') as f:
            json.dump(report, f, indent=1)
            f.write('\n')
    print(json.dumps({k: v for k, v in report.items() if k != 'changed'}, indent=1))
    if problems:
        return 1
    return 1 if args.check and changed else 0


if __name__ == '__main__':
    sys.exit(main())
