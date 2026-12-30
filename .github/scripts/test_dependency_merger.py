"""Exercise the merger's decisions without touching GitHub."""
import importlib.util
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('merger', HERE / 'dependency_merger.py')
merger = importlib.util.module_from_spec(spec)
spec.loader.exec_module(merger)


def run(run_id, path, status='completed', conclusion='success', event='pull_request'):
    return {'id': run_id, 'path': path, 'status': status, 'conclusion': conclusion, 'event': event}


class CheckState(unittest.TestCase):
    def state(self, runs, workflow='publish.yml', steps=True):
        def fake(path, *args, **kwargs):
            if '/jobs' in path:
                return {'jobs': [{'conclusion': 'failure', 'steps': [{}] if steps else []}]}
            return {'workflow_runs': runs}
        with patch.object(merger, 'gh', side_effect=fake):
            return merger.check_state('o/r', 'sha', workflow)[0]

    def test_no_runs_means_none(self):
        self.assertEqual(self.state([]), 'none')

    def test_latest_run_per_workflow_wins(self):
        runs = [run(1, '.github/workflows/publish.yml', conclusion='cancelled'),
                run(2, '.github/workflows/publish.yml')]
        self.assertEqual(self.state(runs), 'success')

    def test_running_is_pending(self):
        self.assertEqual(self.state([run(1, '.github/workflows/publish.yml', status='in_progress')]),
                         'pending')

    def test_failure_with_steps_is_code(self):
        self.assertEqual(self.state([run(1, '.github/workflows/publish.yml', conclusion='failure')]),
                         'failure')

    def test_failure_without_steps_is_blocked(self):
        runs = [run(1, '.github/workflows/publish.yml', conclusion='failure')]
        self.assertEqual(self.state(runs, steps=False), 'blocked')

    def test_gate_missing_means_none(self):
        self.assertEqual(self.state([run(1, '.github/workflows/other.yml')]), 'none')


class Release(unittest.TestCase):
    def test_patch_bump(self):
        self.assertEqual(merger.next_version('0.4.9'), '0.4.10')

    def test_changelog_entry_goes_above_the_newest(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'CHANGELOG.md'
            path.write_text('# Changelog\n\n## [1.0.0]\n\n- first\n')
            merger.prepend_changelog(path, '1.0.1', 'Dependency updates: #3')
            self.assertEqual(path.read_text(), '# Changelog\n\n## [1.0.1]\n\n- Dependency updates: #3\n\n'
                             '## [1.0.0]\n\n- first\n')

    def test_changelog_without_heading_refuses(self):
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / 'CHANGELOG.md'
            path.write_text('# Changelog\n')
            with self.assertRaises(ValueError):
                merger.prepend_changelog(path, '1.0.1', 'x')


class Candidates(unittest.TestCase):
    def test_bots_and_labelled_repairs_only(self):
        human = {'draft': False, 'user': {'type': 'User'}, 'labels': []}
        bot = {'draft': False, 'user': {'type': 'Bot'}, 'labels': []}
        repair = {'draft': False, 'user': {'type': 'User'}, 'labels': [{'name': merger.AI_LABEL}]}
        self.assertEqual([merger.is_candidate(p) for p in (human, bot, repair)], [False, True, True])


class RepairCap(unittest.TestCase):
    def test_a_queued_repository_always_fits_and_a_new_one_waits(self):
        red = [{'repo': f'o/{n}'} for n in range(merger.MAX_REPAIR_REPOS)]
        log = []
        self.assertTrue(merger.repair_slot('o/0', red, log, '#1'))
        self.assertFalse(merger.repair_slot('o/new', red, log, '#2'))
        self.assertTrue(merger.repair_slot('o/new', red[:-1], log, '#3'))
        self.assertEqual(len(log), 1)
        self.assertIn('deferred', log[0])


if __name__ == '__main__':
    unittest.main()
