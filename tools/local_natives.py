#!/usr/bin/env python3
"""Local native DUB blocks around a local check, applied and reverted, never committed.

    python3 tools/local_natives.py apply              # emit the native blocks into this checkout's recipes
    python3 tools/local_natives.py revert             # put back exactly the recipes `apply` changed
    python3 tools/local_natives.py status             # what is applied now
    python3 tools/local_natives.py run -- <command>   # apply, run the command, revert (even when it fails)
    python3 tools/local_natives.py flags --package P  # print P's native versions and linker flags, writing no recipe

A checkout's committed recipes carry no `// BEGIN FLINT NATIVE` blocks: they point at one machine's install, so a
committed block breaks every other checkout (AGENTS.md: never commit them). Without them every check that links a
native provider fails locally: framework/java-security's tests ("OpenSSL SecureRandom provider failed"), its
link-closure audit (undefined EVP_Q_digest), and the definition of done's budgets step ("BUILD MEASUREMENT
BLOCKED"). The verifiers emit them the same way (coordination notes compile-scope-ab/runtime-ab.sh):

1. `.native/install` is a private copy of the shared install (the main checkout's .native, read only), so the shims
   this checkout builds never write the shared tree;
2. `tools/native_build.py --profile ci --target <host> --phase build --shims-only --emit-dub` builds this checkout's
   Flint C shims over that install and writes the blocks into every native package's recipes (and their benches);
3. `revert` restores each recipe `apply` changed from the copy it saved before, and refuses a recipe edited since
   (its content is neither what `apply` wrote nor what it found), so an intentional dub.sdl edit is never lost the
   way `git checkout -- $(git diff --name-only | grep dub.sdl)` loses it.

The saved state lives in .flint/local-natives/ (ignored). `apply` on an already applied checkout re-emits and keeps
the first saved originals. On venus run it under `measure_queue.py hold` like any build.

`flags` builds the same shims over the same install but writes no recipe: it prints, as JSON, the `versions` and
linker flags the blocks of a package's DUB closure would give (`{"versions": [...], "lflags": [...]}`). The Temurin
oracle's D runner uses it to link a replay that builds a real `SecureRandom` whether or not the run was started under
`run --` (api/compiler/oracle.json "natives").
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import platform
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
STATE_DIR = Path('.flint') / 'local-natives'
MARKER = '// BEGIN FLINT NATIVE'


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def host_target() -> str:
    machine = {'amd64': 'x86_64', 'arm64': 'aarch64'}.get(platform.machine().lower(), platform.machine().lower())
    system = platform.system()
    if system == 'Darwin':
        return 'macos-arm64'
    if system == 'Windows':
        return 'windows-x86_64'
    libc = 'glibc' if platform.libc_ver()[0] == 'glibc' else 'musl'
    return f'linux-{machine}-{libc}'


def recipes(root: Path) -> list[Path]:
    """Every dub.sdl of the checkout outside hidden and build directories: the files --emit-dub may write."""
    found = []
    for directory, children, files in os.walk(root):
        children[:] = sorted(c for c in children if not c.startswith('.') and c not in ('build', 'artifacts'))
        if 'dub.sdl' in files:
            found.append(Path(directory) / 'dub.sdl')
    return sorted(found)


def snapshot(root: Path) -> dict[str, bytes]:
    return {str(p.relative_to(root)): p.read_bytes() for p in recipes(root)}


def shared_install(root: Path, target: str) -> Path | None:
    """The main checkout's native install for `target`, when this checkout is a linked worktree."""
    common = subprocess.run(['git', 'rev-parse', '--path-format=absolute', '--git-common-dir'], cwd=root,
                            capture_output=True, text=True)
    if common.returncode != 0:
        return None
    main = Path(common.stdout.strip()).parent
    install = main / '.native' / 'install'
    return install if main.resolve() != root.resolve() and (install / target).is_dir() else None


def ensure_install(root: Path, target: str, log) -> None:
    """A private copy of the shared install, so this checkout's shim build never writes the shared tree."""
    install = root / '.native' / 'install'
    if (install / target).is_dir():
        return
    source = shared_install(root, target)
    if source is None:
        raise SystemExit(f'{install / target} is missing and no main checkout has one: build the natives first '
                         f'(python3 tools/native_build.py --profile ci --target {target} --phase build)')
    print(f'local-natives: copying {source} (read only) to {install}', file=log)
    install.parent.mkdir(parents=True, exist_ok=True)
    shutil.copytree(source, install, symlinks=True)


class State:
    """{recipe: {"original": saved file, "applied": sha256 of what apply wrote}} in .flint/local-natives."""

    def __init__(self, root: Path):
        self.dir = root / STATE_DIR
        self.file = self.dir / 'state.json'
        self.rows = json.loads(self.file.read_text()) if self.file.is_file() else {}

    def save(self):
        self.dir.mkdir(parents=True, exist_ok=True)
        self.file.write_text(json.dumps(self.rows, indent=1, sort_keys=True) + '\n')

    def original_path(self, recipe: str) -> Path:
        return self.dir / 'originals' / recipe

    def clear(self):
        shutil.rmtree(self.dir, ignore_errors=True)
        self.rows = {}


def record(root: Path, state: State, before: dict[str, bytes], after: dict[str, bytes]) -> list[str]:
    """Remember every recipe the emit changed: its first original and what was written now."""
    changed = sorted(r for r in after if before.get(r) != after[r])
    created = sorted(r for r in after if r not in before)
    if created:
        raise SystemExit('local-natives: the emit created recipes it should only edit: ' + ', '.join(created))
    for recipe in changed:
        row = state.rows.get(recipe)
        if row is None:
            saved = state.original_path(recipe)
            saved.parent.mkdir(parents=True, exist_ok=True)
            saved.write_bytes(before[recipe])
            row = state.rows[recipe] = {'original': digest(before[recipe])}
        row['applied'] = digest(after[recipe])
    state.save()
    return changed


def apply(root: Path, target: str, log=sys.stderr, emit=None) -> list[str]:
    state = State(root)
    before = snapshot(root)
    for recipe, row in state.rows.items():
        # A re-apply over an applied recipe keeps the first original; an edit since apply is refused.
        if recipe in before and digest(before[recipe]) not in (row['applied'], row['original']):
            raise SystemExit(f'local-natives: {recipe} changed since apply; revert it by hand first')
    if emit is None:
        ensure_install(root, target, log)
        command = [sys.executable, 'tools/native_build.py', '--profile', 'ci', '--target', target, '--phase', 'build',
                   '--shims-only', '--emit-dub']
        print('local-natives: ' + ' '.join(command[1:]), file=log)
        done = subprocess.run(command, cwd=root, stdout=log, stderr=log)
        if done.returncode != 0:
            # Whatever the failed emit wrote is still put back by revert.
            record(root, state, before, snapshot(root))
            raise SystemExit(f'local-natives: native_build.py failed ({done.returncode}); run revert')
    else:
        emit(root)
    changed = record(root, state, before, snapshot(root))
    print(f'local-natives: applied to {len(state.rows)} recipes ({len(changed)} changed now)', file=log)
    return sorted(state.rows)


def revert(root: Path, log=sys.stderr) -> list[str]:
    state = State(root)
    restored, refused = [], []
    for recipe, row in sorted(state.rows.items()):
        path = root / recipe
        current = digest(path.read_bytes()) if path.is_file() else None
        if current == row['original']:
            restored.append(recipe)
            continue
        if current != row['applied']:
            refused.append(recipe)
            continue
        path.write_bytes(state.original_path(recipe).read_bytes())
        restored.append(recipe)
    if refused:
        for recipe in restored:
            del state.rows[recipe]
        state.save()
        raise SystemExit('local-natives: edited since apply, left alone (restore from .flint/local-natives/originals '
                         'by hand): ' + ', '.join(refused))
    state.clear()
    print(f'local-natives: reverted {len(restored)} recipes', file=log)
    return restored


def status(root: Path) -> dict:
    state = State(root)
    rows = {}
    for recipe, row in sorted(state.rows.items()):
        path = root / recipe
        current = digest(path.read_bytes()) if path.is_file() else None
        rows[recipe] = ('applied' if current == row['applied'] else 'original' if current == row['original']
                        else 'edited')
    stray = [str(p.relative_to(root)) for p in recipes(root)
             if MARKER in p.read_text(encoding='utf-8', errors='replace') and str(p.relative_to(root)) not in rows]
    return {'recipes': rows, 'blocks_not_applied_here': stray}


def recipe_blocks(root: Path, target: str) -> dict[str, str]:
    """The native block of every native recipe, by repository-relative path, as --emit-dub would write it."""
    sys.path.insert(0, str(root / 'tools'))
    import native_build  # noqa: E402 (tools/native_build.py: the emit's own block builder, files untouched)
    native_build.WORKSPACE = native_build.Workspace(None)
    args = argparse.Namespace(lock=str(root / 'policy' / 'native-lock.json'), profile='ci', library=[], target=target,
                              phase='build', work_dir=str(root / '.native'), prefix=None, jobs=1, cc=None, cxx=None,
                              cmake_toolchain=None, sanitize=None, no_dependencies=False, no_shims=False,
                              retarget_dub=False, shims_only=True, workspace=None, with_codegen=False, emit_dub=False,
                              allow_webview=False, pkg_config='pkg-config')
    builder = native_build.Builder(args, json.loads((root / 'policy' / 'native-lock.json').read_text()))
    return builder.dub_recipe_blocks()


def closure_recipes(root: Path, package: str) -> list[str]:
    """The repository-relative recipes of a package's DUB closure (`dub describe :<package>`), in DUB's order."""
    described = subprocess.run(['dub', 'describe', ':' + package], cwd=root, capture_output=True, text=True)
    if described.returncode != 0:
        raise SystemExit(f'local-natives: dub describe :{package} failed: {described.stderr[-400:]}')
    out = []
    for row in json.loads(described.stdout).get('packages', []):
        path = Path(row.get('path', ''))
        if path.is_dir() and path.resolve().is_relative_to(root.resolve()):
            out.append(str((path.resolve() / 'dub.sdl').relative_to(root.resolve())))
    return out


def block_flags(blocks: dict[str, str], recipes: list[str]) -> dict[str, list[str]]:
    """The versions and linker flags the blocks of the given recipes declare, each once, at its first place."""
    versions, lflags = [], []
    for recipe in recipes:
        for line in blocks.get(recipe, '').splitlines():
            found = re.match(r'(versions|lflags) ("(?:[^"\\]|\\.)*")', line)
            if not found:
                continue
            value = json.loads(found.group(2))
            into = versions if found.group(1) == 'versions' else lflags
            if value not in into:
                into.append(value)
    return {'versions': versions, 'lflags': lflags}


def flags(root: Path, target: str, package: str, log=sys.stderr, blocks=None) -> dict[str, list[str]]:
    """A package's native versions and linker flags, built as `apply` builds them, with no recipe written."""
    if blocks is None:
        ensure_install(root, target, log)
        command = [sys.executable, 'tools/native_build.py', '--profile', 'ci', '--target', target, '--phase', 'build',
                   '--shims-only']
        print('local-natives: ' + ' '.join(command[1:]), file=log)
        if subprocess.run(command, cwd=root, stdout=log, stderr=log).returncode != 0:
            raise SystemExit('local-natives: native_build.py failed')
        blocks = recipe_blocks(root, target)
    return block_flags(blocks, closure_recipes(root, package))


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('command', choices=('apply', 'revert', 'status', 'run', 'flags'))
    parser.add_argument('--target', default=None, help='native target (default: this host)')
    parser.add_argument('--package', default=None, help='for flags: the DUB package (java-security)')
    parser.add_argument('argv', nargs=argparse.REMAINDER, help='for run: -- <command> [args...]')
    a = parser.parse_args(argv)
    target = a.target or host_target()
    if a.command == 'apply':
        apply(ROOT, target)
        return 0
    if a.command == 'revert':
        revert(ROOT)
        return 0
    if a.command == 'status':
        print(json.dumps(status(ROOT), indent=1))
        return 0
    if a.command == 'flags':
        if not a.package and a.argv[:1] == ['--package'] and len(a.argv) == 2:
            a.package = a.argv[1]  # `flags --package P`: REMAINDER takes what follows the command
        if not a.package:
            parser.error('flags needs --package')
        print(json.dumps(flags(ROOT, target, a.package)))
        return 0
    command = a.argv[1:] if a.argv[:1] == ['--'] else a.argv
    if not command:
        parser.error('run needs -- <command>')
    try:
        apply(ROOT, target)
        return subprocess.run(command, cwd=ROOT).returncode
    finally:
        revert(ROOT)


if __name__ == '__main__':
    sys.exit(main())
