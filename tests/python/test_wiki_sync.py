import os
import tempfile
import unittest
from pathlib import Path

from tools.wiki import sync


class WikiSyncTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        (self.root / "docs" / "wiki").mkdir(parents=True)
        (self.root / "destination").mkdir()
        (self.root / "docs" / "wiki" / "Home.md").write_text(
            "# Home\n\n[Campaign](Campaign.md)\n",
            encoding="utf-8",
        )
        (self.root / "docs" / "wiki" / "Campaign.md").write_text(
            "# Campaign\n",
            encoding="utf-8",
        )

    def test_replaces_github_wiki_home_placeholder(self):
        home = self.root / "destination" / "Home.md"
        home.write_text(
            "Welcome to the nations-at-play wiki!",
            encoding="utf-8",
        )
        old_cwd = Path.cwd()
        os.chdir(self.root)
        try:
            sync.sync(self.root / "destination")
        finally:
            os.chdir(old_cwd)
        self.assertTrue(home.read_text(encoding="utf-8").startswith("<!-- nap-wiki "))
        self.assertIn("# Home", home.read_text(encoding="utf-8"))

    def test_preserves_unrecognized_existing_page(self):
        home = self.root / "destination" / "Home.md"
        home.write_text("# Manual edit\n", encoding="utf-8")
        old_cwd = Path.cwd()
        os.chdir(self.root)
        try:
            with self.assertRaisesRegex(SystemExit, "Preserving existing page"):
                sync.sync(self.root / "destination")
        finally:
            os.chdir(old_cwd)
