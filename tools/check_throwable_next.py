#!/usr/bin/env python3
"""The Throwable.next gate (FLINT-E0538): `python3 tools/check_throwable_next.py [--json] [--compiler DMD]`.

D-JDK-2 (coordinator, 2026-11-27 19:22Z): a throwable's Java suppressed list rides on D's `next` chain as a hidden
holder linked directly after it. Framework code that walks `next` as a cause or collateral chain must step over that
holder with `flint.java.lang.collateralNext(t)`; reading `Throwable.next` directly would hand the holder to it.

The check is typed, like the class-monitor gate (FLINT-E0536), whose compile helpers it reuses: a private copy of the
compiler's `object.d` marks the `Throwable.next` getter `deprecated` with this code, every framework module that can
read it is type-checked (`-o-`) against that copy, and each tagged deprecation in a framework source is a finding. The
setter stays allowed, and `framework/java/source/flint/java/lang/throwable.d`, which implements the holder and
`collateralNext`, is exempt. So are the compiled packages (policy/compiled-packages.json, ADR-038): the compiler's
throwables keep the cause and the suppressed list in fields of their own and read `next` only to move a cause D's
constructor left there, which is regenerated, never written by hand. Ordinary builds never see the copy.

A justified read suppresses its finding with a reason, on the finding's line or the line above:

    auto raw = e.next; // flint: allow-throwable-next (inspects druntime's chain itself)

A suppression without a reason, or one that matches no finding, fails the gate.
"""
import argparse
import json
import re
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

import check_class_monitor as monitor
from check_exchange_retention import _blank

ROOT = Path(__file__).resolve().parent.parent
CODE = 'FLINT-E0538'
SOURCE_ROOTS = ('framework', 'boot', 'security', 'starters')
EXEMPT = ('framework/java/source/flint/java/lang/throwable.d',)


def compiled_sources(root):
    """The source directories of the compiled packages (policy/compiled-packages.json): compiler output."""
    path = root / 'policy' / 'compiled-packages.json'
    if not path.is_file():
        return []
    framework = json.loads((root / 'policy' / 'framework.json').read_text(encoding='utf-8'))['modules']
    return [(root / (framework.get(name, {}).get('directory') or 'framework/' + name) / 'source').resolve()
            for name in json.loads(path.read_text(encoding='utf-8'))['packages']]
FIX = 'walk the chain with flint.java.lang.collateralNext(t), which steps over the suppressed-list holder (D-JDK-2)'
GETTER = re.compile(r'^(\s*)(@property inout\(Throwable\) next\(\) @trusted inout return scope pure nothrow @nogc)$',
                    re.M)
TAG = CODE + ': read the collateral chain with flint.java.lang.collateralNext'
SUPPRESSION = re.compile(r'//\s*flint:\s*allow-throwable-next\b(.*)$')
REASON = re.compile(r'^\s*\(\s*([^()\s][^()]*?)\s*\)')
READS = re.compile(r'\.\s*next\b(?!\s*\()')
THROWABLE = re.compile(r'\b(?:Throwable|Exception|Error|catch)\b')


def write_shadow(druntime, directory):
    """The private object.d whose Throwable.next getter is deprecated with this gate's code."""
    text = (druntime / 'object.d').read_text(encoding='utf-8')
    if len(GETTER.findall(text)) != 1:
        raise monitor.GateError(f"{druntime}: druntime's Throwable.next getter changed; review "
                                'tools/check_throwable_next.py before trusting the gate again')
    directory.mkdir(parents=True)
    (directory / 'object.d').write_text(GETTER.sub(lambda m: f'{m[1]}deprecated("{TAG}") {m[2]}', text),
                                        encoding='utf-8')


def library_source(root, path):
    """Whether `path` is a package's library source: tests, closure probes, fixtures and benchmarks may read D's
    chain on purpose, to check it."""
    parts = path.resolve().relative_to(root.resolve()).parts
    return 'source' in parts and not {'tests', 'closure', 'fixtures', 'bench'} & set(parts)


def workspace_imports(root):
    """The class-monitor gate's workspace imports, plus the security packages' `source` directories."""
    found = monitor.workspace_imports(root)
    security = root / 'security'
    if security.is_dir():
        found += [manifest.parent / 'source' for manifest in sorted(security.rglob('dub.sdl'))
                  if (manifest.parent / 'source').is_dir()
                  and not any(part.startswith('.') for part in manifest.relative_to(security).parts)]
    return found


def candidates(root, files):
    """{path: blanked text} of the library modules that read a `.next` near a throwable."""
    exempt = {(root / path).resolve() for path in EXEMPT}
    compiled = compiled_sources(root)
    chosen = {}
    for path in files:
        if path.resolve() in exempt or not library_source(root, path):
            continue
        if any(directory in path.resolve().parents for directory in compiled):
            continue
        text = path.read_text(encoding='utf-8', errors='replace')
        if not READS.search(text) or not THROWABLE.search(text):
            continue
        blanked = _blank(text)
        if READS.search(blanked) and THROWABLE.search(blanked):
            chosen[path] = blanked
    return chosen


def suppressions(path, text):
    """{finding line: (comment line, reason)} and problems for malformed suppressions in `path`."""
    allowed, problems = {}, []
    for number, line in enumerate(text.splitlines(), 1):
        match = SUPPRESSION.search(line)
        if not match:
            continue
        reason = REASON.match(match.group(1))
        if reason is None:
            problems.append((path, number, 'a Throwable.next suppression needs a reason in parentheses'))
            continue
        before = line[:match.start()].strip()
        allowed[number if before else number + 1] = (number, reason.group(1))
    return allowed, problems


class Result(monitor.Result):
    def lines(self):
        return [f'{f}:{n}: {CODE}: {message}; {fix}' for f, n, message, fix in self.findings + self.errors]

    def summary(self):
        return (f'Throwable.next gate ({CODE}): {self.modules} module(s) type-checked in {self.compiles} compile(s) '
                f'with {self.compiler or "no compiler"}; {len(self.suppressed)} suppression(s) honoured')

    def as_json(self):
        document = super().as_json()
        document['code'] = CODE
        return document


def check(root=ROOT, tops=SOURCE_ROOTS, compiler=None, jobs=4):
    result = Result()
    files = [path for top in tops if (root / top).is_dir() for path in monitor.d_sources(root, (top,))]
    chosen = candidates(root, dict.fromkeys(files))
    result.modules = len(chosen)
    if not chosen:
        return result
    allowed = {}
    for path in chosen:
        allowed[path.resolve()], problems = suppressions(path, path.read_text(encoding='utf-8', errors='replace'))
        result.errors.extend((monitor._relative(p, root), n, message, 'give the suppression a reason')
                             for p, n, message in problems)
    dc = monitor.compiler_path(compiler)
    result.compiler = str(dc)
    druntime, phobos, ldc = monitor.standard_imports(dc)
    groups = {}
    for path in chosen:
        groups.setdefault(monitor._project_of(path.resolve(), root.resolve()), []).append(path.resolve())
    shared_imports = workspace_imports(root)
    with tempfile.TemporaryDirectory(prefix='flint-throwable-next-') as temporary:
        shadow = Path(temporary) / 'import'
        write_shadow(druntime, shadow)
        config = monitor.write_config(Path(temporary), ldc)
        standard = [shadow, druntime] + ([phobos] if phobos else [])
        commands = []
        for project, sources in sorted(groups.items()):
            imports, strings, version_sets = monitor.project_settings(project)
            for versions in version_sets:
                command = [str(dc), '-conf=' + str(config), '-o-', '-unittest', '-debug', '-preview=dip1000',
                           '-verrors=0']
                command += ['-I' + str(p) for p in standard + imports + shared_imports]
                command += ['-J' + str(p) for p in strings] + ['-version=' + v for v in versions]
                commands.append((project, versions, command + [str(s) for s in sorted(sources)]))
        with ThreadPoolExecutor(max_workers=max(1, jobs)) as pool:
            outcomes = list(pool.map(lambda item: monitor._compile(item[2]), commands))
    result.compiles = len(commands)
    sources = {path.resolve() for path in files}
    exempt = {(root / path).resolve() for path in EXEMPT}
    raw = set()
    for (project, versions, _), (status, output) in zip(commands, outcomes):
        errors = []
        for line in output.splitlines():
            match = monitor.DIAGNOSTIC.match(line)
            if not match:
                continue
            location = (Path(match.group(1)).resolve(), int(match.group(2)))
            if match.group(3) == 'Deprecation' and CODE in match.group(4):
                if location[0] in sources and location[0] not in exempt:
                    raw.add(location)
            elif match.group(3) == 'Error':
                errors.append(f'{monitor._relative(location[0], root)}:{location[1]}: {match.group(4)}')
        if errors or status != 0:
            detail = '; '.join(errors[:3]) or output.strip()[-600:]
            where = monitor._relative(project, root) + (f' (versions {", ".join(versions)})' if versions else '')
            result.errors.append((where, 0, 'the Throwable.next gate could not type-check this project, so it cannot '
                                  f'prove its next reads: {detail}', 'fix the compile error'))
    used = set()
    for path, line in sorted(raw):
        entry = allowed.get(path, {}).get(line)
        if entry is not None:
            used.add((path, entry[0]))
            result.suppressed.append((monitor._relative(path, root), entry[0], entry[1]))
        else:
            result.findings.append((monitor._relative(path, root), line, 'reads Throwable.next directly', FIX))
    for path, entries in allowed.items():
        for number, _reason in entries.values():
            if (path, number) not in used:
                result.errors.append((monitor._relative(path, root), number,
                                      'a Throwable.next suppression matches no finding',
                                      'remove the stale `// flint: allow-throwable-next` comment'))
    result.findings.sort()
    result.errors.sort()
    result.suppressed.sort()
    return result


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--compiler', help='DMD or ldmd2 (default: $DMD, the pinned toolchain, then PATH)')
    parser.add_argument('--root', type=Path, default=ROOT, help='the checkout to scan (default: this one)')
    parser.add_argument('--json', action='store_true', help='print the verdict as JSON')
    args = parser.parse_args(argv)
    try:
        result = check(args.root.resolve(), compiler=args.compiler)
    except monitor.GateError as error:
        result = Result()
        result.errors.append(('tools/check_throwable_next.py', 0, str(error), 'see the message'))
    if args.json:
        print(json.dumps(result.as_json(), indent=2))
    else:
        for line in result.lines():
            print(line)
        print(result.summary())
    return 0 if result.ok else 1


if __name__ == '__main__':
    sys.exit(main())
