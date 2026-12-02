#!/usr/bin/env python3
# SPDX-License-Identifier: Apache-2.0
# Copyright 2026 The Flint authors
"""Differential test: the Go porter (tools/porter, .flint/bin/flint-porter) against the Python reference
(tools/port-spring/skeletons.py). Both must produce byte-identical output:

  1. `--yield --predict --json` over every upstream and with `--project openjdk`: stdout and the JSON file;
  2. `--render TYPE` for every deferred type of the chosen upstreams: stdout, stderr and exit status. Python renders
     in one process (skeletons.main per type over one loaded Universe); Go uses its `--render-each FILE`;
  3. `--emit ... --strip-pending --output DIR` for every OpenJDK package at once and for the named Spring packages:
     the output trees (`diff -r`), the summary JSON and the pass log.

It prints a wall-time table and exits 1 on any difference. Builds and porter runs compile D code: on venus run it
under the measurement hold.

    python3 tools/measure_queue.py hold -- python3 tools/porter/difftest.py \\
        --helper .../flint-port-spring --cache ~/.flint/cache/api --work /tmp/porter-difftest
"""
import argparse
import contextlib
import io
import json
from pathlib import Path
import shutil
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
SKELETONS = ROOT / 'tools' / 'port-spring' / 'skeletons.py'
RENDER_UPSTREAMS = ('spring-framework', 'openjdk', 'spring-boot')
SPRING_EMITS = ('org.springframework.jdbc.support.incrementer', 'org.springframework.http.client',
                'org.springframework.core.io.buffer')


def run(command, stdout_path, stderr_path):
    """(exit status, seconds) of a command with its output in files."""
    start = time.monotonic()
    with open(stdout_path, 'wb') as out, open(stderr_path, 'wb') as err:
        status = subprocess.run(command, cwd=ROOT, stdout=out, stderr=err, check=False).returncode
    return status, time.monotonic() - start


def same_files(a, b):
    return Path(a).read_bytes() == Path(b).read_bytes()


def jdk_packages():
    manifest = json.loads((ROOT / 'api' / 'upstream' / 'openjdk-21.0.13.json').read_text(encoding='utf-8'))
    return sorted({t['package'] for t in manifest['types'] if t.get('visibility') == 'public'})


def render_python(helper, cache, types, out_path):
    """Every type rendered by skeletons.main in this process, over one Universe, framed as Go's --render-each."""
    sys.path.insert(0, str(ROOT / 'tools'))
    sys.path.insert(0, str(ROOT / 'tools' / 'port-spring'))
    import accessors  # noqa: E402
    import skeletons  # noqa: E402
    loaded = accessors.Universe(Path(cache).resolve())
    original = accessors.Universe
    accessors.Universe = lambda cache: loaded
    start = time.monotonic()
    try:
        with open(out_path, 'w', encoding='utf-8') as frame:
            for type_id in types:
                out, err = io.StringIO(), io.StringIO()
                with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
                    try:
                        status = skeletons.main(['--helper', str(helper), '--cache', str(cache), '--render', type_id])
                    except Exception as problem:  # noqa: BLE001  a traceback: compared by status only
                        status = 1
                        err.write(f'Traceback (most recent call last):\n{type(problem).__name__}: {problem}\n')
                frame.write(f'=== {type_id} rc={status}\n{out.getvalue()}--- stderr\n{err.getvalue()}')
    finally:
        accessors.Universe = original
    return time.monotonic() - start


def deferred(cache, project):
    sys.path.insert(0, str(ROOT / 'tools'))
    sys.path.insert(0, str(ROOT / 'tools' / 'port-spring'))
    import accessors  # noqa: E402
    import skeletons  # noqa: E402
    universe = accessors.Universe(Path(cache).resolve())
    universe.project = project
    return [j['type'] for j in skeletons.deferred_types(universe)]


def compare_frames(left, right):
    """Differences between two framed render outputs; a Python traceback matches any Go panic."""
    def frames(path):
        out, current = {}, None
        for line in Path(path).read_text(encoding='utf-8').split('\n'):
            if line.startswith('=== '):
                current = line
                out[current] = []
            elif current is not None:
                out[current].append(line)
        return out
    a, b = frames(left), frames(right)
    problems = []
    for key in sorted(set(a) | set(b)):
        if a.get(key) != b.get(key):
            if key.endswith(' rc=1') and key in a and key in b:
                continue  # both raised: the trace text differs by language
            problems.append(key)
    return problems


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('--helper', required=True, type=Path)
    parser.add_argument('--cache', required=True, type=Path)
    parser.add_argument('--go', type=Path, default=ROOT / '.flint' / 'bin' / 'flint-porter')
    parser.add_argument('--work', required=True, type=Path, help='a directory for both outputs (emptied first)')
    parser.add_argument('--only', action='append', choices=('yield', 'render', 'emit'),
                        help='run only these checks; repeatable')
    parser.add_argument('--reference', type=Path, help='reuse the Python outputs of an earlier run in this directory')
    args = parser.parse_args(argv)
    checks = args.only or ['yield', 'render', 'emit']
    if args.work.exists():
        shutil.rmtree(args.work)
    py_dir, go_dir = args.work / 'python', args.work / 'go'
    py_dir.mkdir(parents=True)
    go_dir.mkdir(parents=True)
    ref = args.reference
    python = [sys.executable, str(SKELETONS), '--helper', str(args.helper), '--cache', str(args.cache)]
    go = [str(args.go), '--helper', str(args.helper), '--cache', str(args.cache)]
    timings, failures = [], []

    def both(name, extra, outputs=()):
        """Run one command line on both; compare stdout, stderr, status and the named output paths."""
        statuses = {}
        seconds = {}
        for label, command, directory in (('python', python, py_dir), ('go', go, go_dir)):
            if label == 'python' and ref is not None:
                for item in (f'{name}.out', f'{name}.err', f'{name}.status', f'{name}.seconds', *outputs):
                    source = ref / 'python' / item.format(dir=name)
                    target = directory / item.format(dir=name)
                    if source.is_dir():
                        shutil.copytree(source, target)
                    elif source.exists():
                        shutil.copy(source, target)
                statuses[label] = int((directory / f'{name}.status').read_text())
                seconds[label] = float((directory / f'{name}.seconds').read_text())
                continue
            filled = [a.format(dir=directory / name) for a in extra]
            statuses[label], seconds[label] = run(command + filled, directory / f'{name}.out', directory / f'{name}.err')
            (directory / f'{name}.status').write_text(str(statuses[label]))
            (directory / f'{name}.seconds').write_text(f'{seconds[label]:.2f}')
        timings.append((name, seconds['python'], seconds['go']))
        problems = []
        if statuses['python'] != statuses['go']:
            problems.append(f'exit status {statuses["python"]} / {statuses["go"]}')
        for stream in ('out', 'err'):
            if not same_files(py_dir / f'{name}.{stream}', go_dir / f'{name}.{stream}'):
                problems.append(f'std{stream} differs')
        for item in outputs:
            left, right = py_dir / item.format(dir=name), go_dir / item.format(dir=name)
            if left.is_dir() or right.is_dir():
                diff = subprocess.run(['diff', '-r', str(left), str(right)], capture_output=True, text=True)
                if diff.returncode:
                    problems.append(f'{item}: trees differ:\n' + diff.stdout[-3000:])
            elif left.exists() != right.exists() or (left.exists() and not same_files(left, right)):
                problems.append(f'{item} differs')
        print(f'{name}: ' + ('identical' if not problems else 'DIFFERENT: ' + '; '.join(problems)), flush=True)
        failures.extend(f'{name}: {p}' for p in problems)

    if 'yield' in checks:
        both('yield-all', ['--yield', '--predict', '--json', '{dir}.json'], ['{dir}.json'])
        both('yield-openjdk', ['--yield', '--predict', '--project', 'openjdk', '--json', '{dir}.json'], ['{dir}.json'])
    if 'render' in checks:
        for project in RENDER_UPSTREAMS:
            name = f'render-{project}'
            types = deferred(args.cache, project)
            listing = args.work / f'{name}.types'
            listing.write_text(''.join(t + '\n' for t in types), encoding='utf-8')
            if ref is not None:
                shutil.copy(ref / 'python' / f'{name}.frames', py_dir / f'{name}.frames')
                py_seconds = float((ref / 'python' / f'{name}.seconds').read_text())
            else:
                py_seconds = render_python(args.helper, args.cache, types, py_dir / f'{name}.frames')
                (py_dir / f'{name}.seconds').write_text(f'{py_seconds:.2f}')
            status, go_seconds = run(go + ['--render-each', str(listing)], go_dir / f'{name}.frames',
                                     go_dir / f'{name}.err')
            timings.append((f'{name} ({len(types)} types)', py_seconds, go_seconds))
            problems = compare_frames(py_dir / f'{name}.frames', go_dir / f'{name}.frames')
            if status:
                problems.append(f'go exit status {status}')
            print(f'{name}: {len(types)} types, ' + ('identical' if not problems else
                  f'{len(problems)} DIFFERENT, first: ' + ', '.join(problems[:5])), flush=True)
            failures.extend(f'{name}: {p}' for p in problems)
    if 'emit' in checks:
        emits = [('emit-openjdk', [a for p in jdk_packages() for a in ('--emit', p)])]
        emits += [(f'emit-{p.rsplit(".", 1)[1]}', ['--emit', p]) for p in SPRING_EMITS]
        for name, selectors in emits:
            both(name, selectors + ['--strip-pending', '--output', '{dir}'], ['{dir}'])
    print('\n| run | Python s | Go s | speed-up |\n| --- | ---: | ---: | ---: |')
    for name, p, g in timings:
        print(f'| {name} | {p:.1f} | {g:.1f} | {p / g:.1f}x |' if g else f'| {name} | {p:.1f} | {g:.1f} | |')
    if failures:
        print(f'\n{len(failures)} difference(s)', file=sys.stderr)
        return 1
    print('\nall identical')
    return 0


if __name__ == '__main__':
    sys.exit(main())
