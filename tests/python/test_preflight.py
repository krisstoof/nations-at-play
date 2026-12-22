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

    def test_git_check_needs_no_write_probe(self):
        with patch("tempfile.NamedTemporaryFile", side_effect=PermissionError("read-only Git metadata")):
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

    def test_new_task_rejects_extra_commit(self):
        self.commit()
        with self.assertRaisesRegex(ValueError, "exactly"):
            self.check()

    def test_primary_checkout_preserves_existing_changes(self):
        staged = self.root / "staged.txt"
        staged.write_text("staged")
        p.git(self.root, "add", staged.name)
        staged.write_text("unstaged")
        (self.root / "other.txt").write_text("untracked")
        p.git(self.root, "switch", "--no-track", "-c", "feat/79", "main")
        before = p.git(self.root, "status", "--porcelain")
        with patch("builtins.print") as output:
            p.check_git(self.root, "feat/79", "main", preserve_local_changes=True)
        self.assertIn("WARN", str(output.call_args))
        self.assertEqual(p.git(self.root, "status", "--porcelain"), before)
        self.assertEqual(p.git(self.root, "show", ":staged.txt"), "staged")
        self.assertEqual(staged.read_text(), "unstaged")
        self.assertEqual((self.root / "other.txt").read_text(), "untracked")

    def test_linked_worktree_rejected_even_with_local_changes_allowed(self):
        with tempfile.TemporaryDirectory() as temp:
            linked = Path(temp) / "linked"
            p.git(self.root, "worktree", "add", "-b", "feat/79", str(linked), "main")
            with self.assertRaisesRegex(ValueError, "primary project folder"):
                p.check_git(linked, "feat/79", "main", preserve_local_changes=True)

    def test_local_changes_option_does_not_allow_unmerged_entries(self):
        original = p.git
        with patch.object(p, "git") as commands:
            commands.side_effect = lambda root, *args: (
                "conflict" if args == ("ls-files", "--unmerged") else original(root, *args))
            with self.assertRaisesRegex(ValueError, "unresolved conflicts"):
                p.check_git(self.root, "feat/22", "main", preserve_local_changes=True)

    def prepare_origin(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        remote = Path(temp.name)
        p.git(remote, "init", "--bare", "-q")
        p.git(self.root, "remote", "add", "origin", str(remote))
        p.git(self.root, "push", "-q", "origin", "main")
        return remote

    def start(self, branch="feat/161", preserve=False):
        p.check_git(self.root, branch, "origin/main", start=True, preserve_local_changes=preserve)

    def test_start_skips_fetch_and_leaves_prior_branch_and_edits_intact(self):
        remote = self.prepare_origin()
        self.commit()
        old = p.git(self.root, "rev-parse", "HEAD")
        (self.root / "user.txt").write_text("local")
        with self.assertRaisesRegex(ValueError, "review these changes"):
            self.start()
        with patch.object(p, "git", wraps=p.git) as commands:
            self.start(preserve=True)
        self.assertNotIn("fetch", [call.args[1] for call in commands.call_args_list])
        self.assertEqual(p.git(self.root, "branch", "--show-current"), "feat/161")
        self.assertEqual(p.git(self.root, "rev-parse", "HEAD"), p.git(remote, "rev-parse", "main"))
        self.assertEqual(p.git(self.root, "rev-parse", "feat/22"), old)
        self.assertEqual((self.root / "user.txt").read_text(), "local")
        self.assertFalse(p.git(remote, "branch", "--list", "feat/161"))

    def test_start_fetches_stale_main_without_writing_fetch_head(self):
        remote = self.prepare_origin()
        self.commit()
        p.git(self.root, "push", "-q", str(remote), "HEAD:refs/heads/main")
        old = self.root / ".git/FETCH_HEAD"
        old.write_text("unchanged")
        self.start()
        self.assertEqual(old.read_text(), "unchanged")
        self.assertEqual(p.git(self.root, "rev-parse", "origin/main"), p.git(remote, "rev-parse", "main"))

    def test_start_rejects_existing_branches(self):
        remote = self.prepare_origin()
        p.git(remote, "branch", "feat/161", "main")
        for branch in ("main", "feat/22", "feat/161"):
            with self.assertRaises(ValueError):
                self.start(branch)
        self.assertEqual(p.git(self.root, "branch", "--show-current"), "feat/22")

    def test_start_does_not_overwrite_untracked_collision(self):
        path = self.root / "local.txt"
        p.git(self.root, "switch", "main")
        path.write_text("remote")
        p.git(self.root, "add", path.name)
        self.commit()
        self.prepare_origin()
        p.git(self.root, "switch", "feat/22")
        path.write_text("mine")
        with self.assertRaises(CalledProcessError):
            self.start(preserve=True)
        self.assertEqual(path.read_text(), "mine")
        self.assertEqual(p.git(self.root, "branch", "--show-current"), "feat/22")

    def test_optional_and_required_data(self):
        with patch.object(p.run_tests, "choose_godot", return_value="godot"), \
             patch.object(p.run_tests, "command_version", return_value=("4.8.stable", None)), \
             patch.object(p.run_tests, "python_gis_available", return_value=True):
            p.check_runtime(self.root, False)
            with self.assertRaises(OSError):
                p.check_runtime(self.root, True)
