"""The merge train runs the porter gate on venus beside each full-mode remote verification (coordinator,
2026-12-03): a red local gate fails the candidate, a local gate that could not run never blocks, and budget or A/B
modes don't run it."""
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import merge_train as mt  # noqa: E402


class Store:
    def __init__(self, root):
        self.root = Path(root)


class Remote:
    supports_modes, name, budget = True, 'desktop', False

    def __init__(self, result):
        self.result, self.calls = result, []

    def __call__(self, commit, repo, mode='full', apps=None, tight=None, **extra):
        self.calls.append((commit, mode))
        return self.result


class Local:
    def __init__(self, result):
        self.result, self.calls = result, []

    def __call__(self, commit):
        self.calls.append(commit)
        return self.result


class LocalGateTests(unittest.TestCase):
    def train(self, remote, local):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        return mt.Train(Store(directory.name), worktree=directory.name, verifiers=[remote], local_gate=local)

    def test_combine(self):
        self.assertEqual(mt.combine((True, 'r'), (True, 'l'))[0], True)
        self.assertEqual(mt.combine((True, 'r'), (False, 'l'))[0], False)  # a red porter gate fails the candidate
        self.assertEqual(mt.combine((False, 'r'), (True, 'l'))[0], False)
        self.assertEqual(mt.combine((True, 'r'), (None, 'l'))[0], True)  # a gate that could not run never blocks
        self.assertIsNone(mt.combine((None, 'r'), (False, 'l'))[0])  # the remote's "could not run" stands
        self.assertIn('l', mt.combine((True, 'r'), (False, 'l'))[1])

    def test_full_mode_runs_both(self):
        remote, local = Remote((True, 'remote ok')), Local((False, 'porter gate red'))
        ok, log = self.train(remote, local).verify('c' * 40)
        self.assertFalse(ok)
        self.assertEqual(local.calls, ['c' * 40])
        self.assertIn('porter gate red', log)

    def test_other_modes_skip_the_local_gate(self):
        remote, local = Remote((True, 'ok')), Local((False, 'red'))
        train = self.train(remote, local)
        self.assertTrue(train.verify('c' * 40, mode='budget', apps=['x'])[0])
        self.assertTrue(train.verify('c' * 40, mode='ab', apps=['x'], ab_base='b' * 40)[0])
        self.assertEqual(local.calls, [])

    def test_no_local_gate_is_the_old_behaviour(self):
        remote = Remote((True, 'ok'))
        self.assertEqual(self.train(remote, None).verify('c' * 40), (True, 'ok'))


if __name__ == '__main__':
    unittest.main()
