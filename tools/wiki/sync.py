"""Render relative repository links for GitHub Wiki. Refuse unmanaged edits."""
import hashlib
from pathlib import Path
import re
import sys


INITIAL_PAGES = {
    "Home.md": {
        "NAP-WIKI-START",
        "Welcome to the nations-at-play wiki!",
    },
}


def digest(body):
    return hashlib.sha256(body.encode()).hexdigest()


def sync(dest):
    pages = {}
    root = Path("docs/wiki")
    for src in root.glob("*.md"):
        text = src.read_text(encoding="utf-8")
        for link in re.findall(r"\]\(([\w-]+\.md)\)", text):
            if not (root / link).is_file():
                raise SystemExit(f"Broken link {src} -> {link}")
        body = re.sub(r"\]\(([\w-]+)\.md\)", r"](\1)", text)
        out = dest / src.name
        if out.is_symlink():
            raise SystemExit(f"Refusing symlink {out.name}")
        if out.exists():
            old = out.read_text(encoding="utf-8")
            marker, _, previous = old.partition("\n")
            managed = marker == f"<!-- nap-wiki {digest(previous)} -->"
            initial = old.strip() in INITIAL_PAGES.get(out.name, set())
            if not (managed or initial):
                raise SystemExit(f"Preserving existing page {out.name}. Reconcile edits in docs/wiki first.")
        pages[out] = f"<!-- nap-wiki {digest(body)} -->\n{body}"
    for out, page in pages.items():
        out.write_text(page, encoding="utf-8")


if __name__ == "__main__":
    sync(Path(sys.argv[1]))
