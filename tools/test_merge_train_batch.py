"""Check the merge train's batched flint budget (owner, 2026-12-03): the batched verifier leaves per-submission
verification, a batch that changes nothing the apps build is not measured, and a red batch reports its range."""
import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import merge_train as mt  # noqa: E402


class Store:
    def __init__(self, root):
        self.root, self.events, self.claims, self.live, self.paused = Path(root), [], [], False, False
        self.released = []

    def leases(self):
        return {mt.SLOT: {'agent': 'merge-train'}} if self.live else {}

    def lease_live(self, lease):
        return self.live

    def queue_view(self, slot):
        return {'paused': self.paused}, None, None

    def claim(self, *args):
        self.claims.append(args)

    def release(self, *args):
        self.released.append(args)

    def event(self, kind, **fields):
        self.events.append((kind, fields))


class Train:
    mail = True

    def __init__(self, main, changed, ab):
        self.main, self._changed, self.ab, self.sent, self.verified, self.verifications = main, changed, ab, [], None, 0
        self.worktree = Path('.')

    def _fetch(self):
        return self.main

    def changed(self, old, new):
        return self._changed

    def closure_names(self):
        return {'java'}

    def show(self, commit, path):
        return ''

    def verify(self, commit, verifier, mode, apps, ab_base):
        self.verified = (commit, mode, ab_base)
        return self.ab

    def keep_log(self, kind, log):
        return '/tmp/batch.log'

    def _send(self, role, text):
        self.sent.append(text)


class BatchedBudgetTests(unittest.TestCase):
    def setUp(self):
        self.saved = (mt.closure_paths, mt.budget_misses)
        mt.closure_paths = lambda root: ('framework/java/',)
        mt.budget_misses = lambda out: [('petclinic-rest', 'list pets', 100, 105, 5.0, None)]
        self.directory = tempfile.TemporaryDirectory()
        root = Path(self.directory.name)
        (root / 'train').mkdir()
        (root / 'train' / 'verifiers.json').write_text(json.dumps({'verifiers': [
            {'name': 'posidon', 'host': 'h', 'push_to': 'x', 'budget': True, 'batched': True},
            {'name': 'desktop', 'host': 'd', 'push_to': 'y'}]}))
        self.store = Store(root)
        self.state = root / 'train' / 'batch-budget.json'

    def tearDown(self):
        mt.closure_paths, mt.budget_misses = self.saved
        self.directory.cleanup()

    def run_batch(self, main, changed, ab, hours, slot=True):
        train = Train(main, changed, ab)
        mt.batched_budget(self.store, train, 'merge-train', lambda line: None, now=10_000_000 + hours * 3600, slot=slot)
        return train, json.loads(self.state.read_text())

    def test_the_budget_thread_measures_beside_a_landing_train(self):
        self.run_batch('a' * 40, [], (True, ''), 0)
        self.store.live = True  # a train holds apps-landing
        train, _ = self.run_batch('b' * 40, ['framework/java/source/x.d'], (True, ''), 4)
        self.assertIsNone(train.verified)  # inline (slot=True): it waits for the train
        train, state = self.run_batch('b' * 40, ['framework/java/source/x.d'], (True, ''), 4, slot=False)
        self.assertEqual(train.verified, ('b' * 40, 'ab', 'a' * 40))  # the thread measures meanwhile
        self.assertEqual(self.store.claims, [])  # and never claims the slot
        self.assertEqual(state['measured'], 'b' * 40)

    def test_a_paused_queue_stops_the_budget_thread_too(self):
        self.run_batch('a' * 40, [], (True, ''), 0)
        self.store.paused = True
        train, _ = self.run_batch('b' * 40, ['framework/java/source/x.d'], (True, ''), 4, slot=False)
        self.assertIsNone(train.verified)

    def test_a_restarted_scheduler_releases_its_predecessors_lease(self):
        self.assertFalse(mt.release_stale_lease(self.store, 'merge-train', lambda line: None))  # nothing held
        self.store.live = True  # the replaced scheduler's lease, still within its TTL
        self.assertFalse(mt.release_stale_lease(self.store, 'someone-else', lambda line: None))  # not ours: kept
        self.assertEqual(self.store.released, [])
        self.assertTrue(mt.release_stale_lease(self.store, 'merge-train', lambda line: None))
        self.assertEqual(self.store.released[0][:2], (mt.SLOT, 'merge-train'))

    def test_trains_stack_up_to_eight_submissions(self):
        self.assertEqual(mt.MAX_TRAIN, 8)

    def test_the_batched_verifier_leaves_per_submission_verification(self):
        self.assertEqual([v.name for v in mt.load_verifiers(self.store)], ['desktop'])
        self.assertEqual(mt.load_batch_verifier(self.store).name, 'posidon')

    def test_batches(self):
        _, state = self.run_batch('a' * 40, [], (True, ''), 0)
        self.assertEqual(state['measured'], 'a' * 40)  # the first batch only records its base
        train, state = self.run_batch('b' * 40, ['docs/x.md'], (True, ''), 4)
        self.assertIsNone(train.verified)  # nothing the apps build changed: identical binaries, no A/B
        self.assertEqual(state['measured'], 'b' * 40)
        train, state = self.run_batch('c' * 40, ['framework/java/source/x.d'], (False, ''), 8)
        self.assertEqual(train.verified, ('c' * 40, 'ab', 'b' * 40))
        self.assertEqual(state['regressions'][0]['range'], 'b' * 40 + '..' + 'c' * 40)
        self.assertEqual(state['measured'], 'c' * 40)
        self.assertTrue(train.sent)
        train, _ = self.run_batch('d' * 40, ['framework/java/source/y.d'], (True, ''), 9)
        self.assertIsNone(train.verified)  # within BATCH_HOURS of the last batch: nothing runs


if __name__ == '__main__':
    unittest.main()
