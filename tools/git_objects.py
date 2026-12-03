"""Read committed files through one long-lived `git cat-file --batch` per checkout instead of a `git show` process
per file (coordinator, 2026-12-03: the structural gate spent ~55 s of its ~127 s starting about 11,700 `git show`
processes). `show(root, rev, path)` returns exactly what `git show rev:path` with `text=True` returned for a file: the
blob decoded in the locale's encoding with universal newlines, or None when the object is missing. Anything that
isn't a blob (a tree listing, say) falls back to `git show` itself, so callers see identical results."""
from __future__ import annotations

import io
import locale
import subprocess
import threading
from pathlib import Path

_readers: dict[Path, '_Reader'] = {}
_lock = threading.Lock()


def _text(data: bytes) -> str:
    # What subprocess's text mode does: decode in the locale encoding, then universal newlines.
    return io.TextIOWrapper(io.BytesIO(data), encoding=locale.getpreferredencoding(False)).read()


class _Reader:
    def __init__(self, root: Path):
        self.root = root
        self.process = subprocess.Popen(['git', 'cat-file', '--batch'], cwd=root, stdin=subprocess.PIPE,
                                        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        self.lock = threading.Lock()

    def read(self, spec: str):
        """(type, bytes) of `spec`, or (None, None) when it is missing."""
        with self.lock:
            self.process.stdin.write(spec.encode() + b'\n')
            self.process.stdin.flush()
            header = self.process.stdout.readline()
            if not header:
                raise RuntimeError('git cat-file --batch exited')
            parts = header.split()
            if len(parts) == 2 and parts[1] in (b'missing', b'ambiguous'):
                return None, None
            kind, size = parts[1].decode(), int(parts[2])
            data = self.process.stdout.read(size)
            self.process.stdout.read(1)  # the newline after the object
            return kind, data


def _reader(root) -> _Reader:
    root = Path(root).resolve()
    with _lock:
        reader = _readers.get(root)
        if reader is None or reader.process.poll() is not None:
            reader = _readers[root] = _Reader(root)
        return reader


def show(root, rev: str, path: str):
    """`git show rev:path` as text, or None when it doesn't exist (the old `returncode != 0`)."""
    spec = f'{rev}:{path}'
    if '\n' in spec:
        raise ValueError('a newline in a git object name')
    kind, data = _reader(root).read(spec)
    if kind is None:
        return None
    if kind == 'blob':
        return _text(data)
    shown = subprocess.run(['git', 'show', spec], cwd=root, capture_output=True, text=True)
    return shown.stdout if shown.returncode == 0 else None
