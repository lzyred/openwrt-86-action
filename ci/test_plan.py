import subprocess
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

import plan


class FeedTests(unittest.TestCase):
    def test_tree_change_and_unrelated_commit(self):
        with TemporaryDirectory() as tmp:
            root = Path(tmp)

            def git(*args):
                return subprocess.check_output(['git', '-C', tmp, *args], text=True).strip()

            def update(name, value):
                (root / name).mkdir(exist_ok=True)
                (root / name / 'Makefile').write_text(value)
                git('add', '.')
                git('-c', 'user.name=test', '-c', 'user.email=test@example.org',
                    'commit', '-qm', name)
                return git('rev-parse', 'HEAD')

            git('init', '-q')
            old = update('proxy', 'one')
            other = update('unrelated', 'two')
            new = update('proxy', 'three')
            self.assertEqual(plan.changes(tmp, old, other, ['proxy']), [])
            self.assertEqual(plan.changes(tmp, old, new, ['proxy']), ['proxy'])

    def test_failed_release_does_not_advance_baseline(self):
        with TemporaryDirectory() as tmp:
            folder = Path(tmp)
            before = Path('feeds.lock').read_bytes()
            (folder / 'previous.lock').write_bytes(before)
            with patch.object(plan, 'resolve', side_effect=[('a'*40, ['themes/luci-theme-argon']),
                                                           ('b'*40, [])]), \
                    patch('sys.argv', ['plan.py', 'poll', tmp]):
                plan.main()
            self.assertEqual(before, (folder / 'previous.lock').read_bytes())
            self.assertNotEqual(before, (folder / 'feeds.lock').read_bytes())
