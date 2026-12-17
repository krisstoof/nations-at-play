import tempfile
import unittest
from pathlib import Path
from subprocess import CalledProcessError
from unittest.mock import patch

from tools import preflight as p


class PreflightTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        p.git(self.root, "init", "-q", "-b", "main")
        self.commit()
        p.git(self.root, "switch", "-c", "feat/22")

    def commit(self):
        p.git(self.root, "-c", "user.name=Test", "-c", "user.email=test@example.invalid",
              "-c", "commit.gpgsign=false", "commit", "--allow-empty", "-m", "test")

    def check(self):
        p.check_git(self.root, "feat/22", "main")

    def test_clean_and_wrong_branch(self):
        self.check()
        with self.assertRaises(ValueError):
            p.check_git(self.root, "feat/17", "main")
        p.git(self.root, "switch", "main")
        with self.assertRaises(ValueError):
            p.check_git(self.root, "main", "main")

    def test_stale(self):
        p.git(self.root, "switch", "main")
        self.commit()
        p.git(self.root, "switch", "feat/22")
        with self.assertRaises(CalledProcessError):
            self.check()

    def test_existing_lock_untouched(self):
        lock = self.root / ".git/index.lock"
        lock.write_text("busy")
        with self.assertRaisesRegex(ValueError, "index.lock"):
            self.check()
        self.assertEqual(lock.read_text(), "busy")

    def test_preserve_work(self):
        work = self.root / "user.txt"
        work.write_text("local")
        with self.assertRaises(ValueError):
            self.check()
        self.assertEqual(work.read_text(), "local")

    def test_optional_and_required_data(self):
        with patch.object(p.run_tests, "choose_godot", return_value="godot"), \
             patch.object(p.run_tests, "command_version", return_value=("4.8.stable", None)), \
             patch.object(p.run_tests, "python_gis_available", return_value=True):
            p.check_runtime(self.root, False)
            with self.assertRaises(OSError):
                p.check_runtime(self.root, True)
