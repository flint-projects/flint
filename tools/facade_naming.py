#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 The Flint authors
"""What naming each hand-written generic façade costs a module (O4, docs/spring/phase2/compiler-ir.md 4.4).

For every row of api/compiler/facades.json, compiles a module that names `d!(Fresh, ...)` in one signature and one
that doesn't (`dmd -o- -c -preview=dip1000 -vtemplates`, flint:java's import closure), and prints the difference in
DMD template instances. --check fails a façade above its `naming` cap.
"""
import argparse
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / 'tools'))
from workspace import dependencies, package_repos  # noqa: E402


def import_flags(package='java'):
    owners, edges = package_repos(ROOT), dependencies(ROOT)
    seen, todo = set(), [package]
    while todo:
        name = todo.pop()
        if name not in seen and name in owners:
            seen.add(name)
            todo.extend(edges.get(name, []))
    return ['-I' + str(ROOT / owners[n][1] / 'source') for n in sorted(seen)]


def instances(text, flags, scratch):
    probe = scratch / 'probe.d'
    probe.write_text(text)
    r = subprocess.run(['dmd', '-preview=dip1000', '-vtemplates', '-c', '-o-', *flags, str(probe)],
                       capture_output=True, text=True, cwd=ROOT)
    if r.returncode:
        raise SystemExit('facade_naming: the probe does not compile:\n' + (r.stdout + r.stderr)[-2000:])
    return sum(int(n) for n in re.findall(r'vtemplate:\s+(\d+)\s+\(\d+\s+distinct\)', r.stdout + r.stderr))


def measure():
    table = json.loads((ROOT / 'api/compiler/facades.json').read_text(encoding='utf-8'))
    flags = import_flags()
    out = {}
    with tempfile.TemporaryDirectory(prefix='flint-facade-naming-') as d:
        scratch = Path(d)
        for f in table['facades']:
            head = f'module probe;\nimport {f["module"]} : {f["d"]};\n@safe:\nfinal class O4Fresh {{}}\n'
            spelled = f['d'] + '!(' + ', '.join(['O4Fresh'] * f['arity']) + ')'
            out[f['java']] = (instances(head + f'void o4Names({spelled} value) {{}}\n', flags, scratch)
                              - instances(head, flags, scratch), f['naming'])
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('--check', action='store_true', help='fail a façade above its naming cap')
    args = ap.parse_args()
    failures = []
    for java, (cost, cap) in measure().items():
        print(f'{java:40} {cost:5} (cap {cap})')
        if cost > cap:
            failures.append(f'{java}: naming it costs {cost} DMD template instances, cap {cap}')
    for f in failures:
        print('FAIL ' + f, file=sys.stderr)
    return 1 if args.check and failures else 0


if __name__ == '__main__':
    sys.exit(main())
