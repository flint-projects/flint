"""measure_builds --framework-sizes measures framework probes in parallel (coordinator, 2026-12-03); the job count
comes from FLINT_PROBE_JOBS or the hardware threads and never exceeds the number of probes."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import measure_builds as mb  # noqa: E402


class ProbeJobsTests(unittest.TestCase):
    def test_one_job_per_six_threads(self):
        self.assertEqual(mb.probe_jobs(97, environ={}, cpus=24), 4)
        self.assertEqual(mb.probe_jobs(97, environ={}, cpus=32), 5)
        self.assertEqual(mb.probe_jobs(97, environ={}, cpus=4), 1)

    def test_never_more_jobs_than_probes(self):
        self.assertEqual(mb.probe_jobs(2, environ={}, cpus=64), 2)
        self.assertEqual(mb.probe_jobs(0, environ={}, cpus=64), 1)

    def test_the_environment_overrides(self):
        self.assertEqual(mb.probe_jobs(97, environ={'FLINT_PROBE_JOBS': '1'}, cpus=32), 1)
        self.assertEqual(mb.probe_jobs(97, environ={'FLINT_PROBE_JOBS': '8'}, cpus=4), 8)


if __name__ == '__main__':
    unittest.main()
