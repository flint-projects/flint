"""git_objects.show returns exactly what `git show rev:path` (text=True) returned: files, trees, missing paths, CRLF
text and older revisions (coordinator, 2026-12-03)."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import git_objects  # noqa: E402


def git(root, *args):
    return subprocess.run(['git', *args], cwd=root, capture_output=True, text=True, check=True).stdout


class ShowTests(unittest.TestCase):
    def test_matches_git_show(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            git(root, 'init', '-q')
            git(root, 'config', 'user.email', 't@e'); git(root, 'config', 'user.name', 't')
            (root / 'd').mkdir()
            (root / 'd' / 'a.json').write_bytes(b'{"x": 1}\r\nsecond\rthird\n\xc3\xa9\n')
            git(root, 'add', '.'); git(root, 'commit', '-qm', 'one')
            (root / 'd' / 'a.json').write_text('changed\n')
            git(root, 'commit', '-qam', 'two')
            for rev, path in (('HEAD', 'd/a.json'), ('HEAD~1', 'd/a.json'), ('HEAD', 'd'), ('HEAD', 'missing'),
                              ('HEAD~1', 'missing/too')):
                shown = subprocess.run(['git', 'show', f'{rev}:{path}'], cwd=root, capture_output=True, text=True)
                self.assertEqual(git_objects.show(root, rev, path), shown.stdout if shown.returncode == 0 else None,
                                 (rev, path))


if __name__ == '__main__':
    unittest.main()
