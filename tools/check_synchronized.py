#!/usr/bin/env python3
"""The D synchronized gate (FLINT-E0539): `python3 tools/check_synchronized.py [--json]`.

D's `synchronized` takes druntime's per-object monitor, an OS mutex that is recursive per OS thread. The fibers of one
reactor worker are one owner to it, so a body that suspends a fiber (I/O that waits, a ParkLock, park, yieldUntil, a
wait in flint:log or engine-sql, or a call into code that does) lets another fiber of the same worker in, and a
contending fiber on another worker blocks its OS thread instead of suspending (engines-3, engines-4). Fiber-correct
exclusion is flint.conc's ParkLock (`flint.conc.parker.sectionOwner`) or the monitor engine (`enterSynchronized`).

Every `synchronized` statement or attribute in the library source (`source/`) of a framework, Boot or engine package
(`framework/`, `boot/`, `packages/engine-*` in the root dub.sdl) needs a row in policy/synchronized-allowlist.json,
keyed by package, file (relative to `source/`) and enclosing function, so edits around a block don't churn the list:
- `reviewed`: audited, with the reason its body can never suspend a fiber;
- `grandfathered`: blocks not yet audited when the gate landed (2026-12-04), reason "not yet audited". This section
  only shrinks: it may never hold more than GRANDFATHER_CAP rows, and a package's rows move to `reviewed` (or the
  block to a ParkLock) when the package cuts over to compiled code or is next touched.
A function with more blocks than rows fails; a row whose block is gone fails (the list shrinks with the code); a row
without a reason, a reviewed row that says "not yet audited", and a key in both sections fail. A package whose
directory isn't in this checkout (an extracted repo) is skipped.
"""
import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CODE = 'FLINT-E0539'
ALLOWLIST = 'policy/synchronized-allowlist.json'
GRANDFATHER_CAP = 107
NOT_AUDITED = 'not yet audited'
FIX = ("druntime's monitor is recursive per OS thread, so a body that suspends a fiber lets another fiber of its "
       'worker in: use flint.conc ParkLock (sectionOwner) or the monitor engine, or add a reviewed row with the '
       f'reason it never suspends to {ALLOWLIST}')

SYNCHRONIZED = re.compile(r'\bsynchronized\b')
FUNCTION = re.compile(r'^\s*(?:(?:override|private|package(?:\([\w.]*\))?|public|protected|static|final|abstract|'
                      r'shared|const|synchronized|@\w+)\s+)*[\w!\[\]().*]+\s+(\w+)\s*\(')
KEYWORDS = {'if', 'while', 'for', 'foreach', 'foreach_reverse', 'synchronized', 'return', 'switch', 'catch', 'with',
            'scope', 'assert', 'new', 'cast', 'version', 'static'}


def _blank(text):
    """The source with comments, strings and character literals blanked, line breaks kept."""
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    from check_exchange_retention import _blank as blank
    return blank(text)


def gated_packages(root):
    """{name: directory} of the framework, Boot and engine packages the root dub.sdl lists."""
    out = {}
    recipe = root / 'dub.sdl'
    if not recipe.is_file():
        return out
    for directory in re.findall(r'subPackage\s+"([^"]+)"', recipe.read_text(encoding='utf-8')):
        top = directory.split('/')[0]
        if not (top in ('framework', 'boot') or directory.startswith('packages/engine-')):
            continue
        sdl = root / directory / 'dub.sdl'
        if not sdl.is_file():
            continue
        name = re.search(r'^name "([^"]+)"', sdl.read_text(encoding='utf-8'), re.M)
        if name:
            out[name.group(1)] = directory
    return out


def enclosing_function(lines, at):
    for j in range(at, max(-1, at - 120), -1):
        match = FUNCTION.match(lines[j])
        if match and match.group(1) not in KEYWORDS:
            return match.group(1)
    return ''


def blocks(source_dir):
    """(file relative to source/, line, function) for every `synchronized` in code (comments and strings skipped)."""
    for path in sorted(source_dir.rglob('*.d')):
        lines = _blank(path.read_text(encoding='utf-8', errors='replace')).split('\n')
        for number, line in enumerate(lines):
            for _ in SYNCHRONIZED.finditer(line):
                yield path.relative_to(source_dir).as_posix(), number + 1, enclosing_function(lines, number)


class Result:
    def __init__(self):
        self.findings = []  # (where, message)
        self.blocks = 0
        self.reviewed = 0
        self.grandfathered = 0
        self.packages = 0

    @property
    def ok(self):
        return not self.findings

    def lines(self):
        return [f'{where}: {CODE}: {message}' for where, message in self.findings]

    def summary(self):
        return (f'synchronized gate ({CODE}): {self.blocks} D synchronized block(s) in {self.packages} framework, Boot '
                f'and engine package(s); {self.reviewed} reviewed, {self.grandfathered} grandfathered '
                f'(cap {GRANDFATHER_CAP}, shrink-only)')

    def as_json(self):
        return {'code': CODE, 'ok': self.ok, 'blocks': self.blocks, 'reviewed': self.reviewed,
                'grandfathered': self.grandfathered, 'findings': self.lines()}


def check(root=ROOT, allowlist=None):
    root = Path(root)
    result = Result()
    path = Path(allowlist) if allowlist else root / ALLOWLIST
    document = json.loads(path.read_text(encoding='utf-8')) if path.is_file() else {}
    sections = {'reviewed': document.get('reviewed', []), 'grandfathered': document.get('grandfathered', [])}
    result.reviewed, result.grandfathered = len(sections['reviewed']), len(sections['grandfathered'])
    if result.grandfathered > GRANDFATHER_CAP:
        result.findings.append((ALLOWLIST, f'the grandfathered section only shrinks: {result.grandfathered} rows, cap '
                                           f'{GRANDFATHER_CAP}; audit a block and move it to reviewed instead'))
    allowed, section_of = {}, {}
    for section, rows in sections.items():
        for row in rows:
            key = (row.get('package', ''), row.get('file', ''), row.get('function', ''))
            reason = (row.get('reason') or '').strip()
            if not reason:
                result.findings.append((ALLOWLIST, f'{section} row {key} has no reason'))
            elif section == 'reviewed' and reason == NOT_AUDITED:
                result.findings.append((ALLOWLIST, f'reviewed row {key} says "{NOT_AUDITED}": audit it, or keep '
                                                   'it grandfathered'))
            elif section == 'grandfathered' and reason != NOT_AUDITED:
                result.findings.append((ALLOWLIST, f'grandfathered row {key} has a reason: move it to reviewed'))
            if section_of.setdefault(key, section) != section:
                result.findings.append((ALLOWLIST, f'{key} is both reviewed and grandfathered'))
            allowed[key] = allowed.get(key, 0) + 1
    seen = {}
    present = set()
    for name, directory in sorted(gated_packages(root).items()):
        source = root / directory / 'source'
        if not source.is_dir():
            continue
        present.add(name)
        result.packages += 1
        for file, line, function in blocks(source):
            result.blocks += 1
            key = (name, file, function)
            seen[key] = seen.get(key, 0) + 1
            if seen[key] > allowed.get(key, 0):
                result.findings.append((f'{directory}/source/{file}:{line}',
                                        f'D synchronized in {function or "<module scope>"}() of {name}; {FIX}'))
    for key, count in sorted(allowed.items()):
        if key[0] in present and seen.get(key, 0) < count:
            result.findings.append((ALLOWLIST, f'{section_of[key]} row {key} names a block that no longer exists: '
                                               'remove it'))
    return result


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--json', action='store_true')
    args = parser.parse_args(argv)
    result = check()
    if args.json:
        print(json.dumps(result.as_json(), indent=1))
    else:
        for line in result.lines():
            print(line)
        print(result.summary())
    return 0 if result.ok else 1


if __name__ == '__main__':
    sys.exit(main())
