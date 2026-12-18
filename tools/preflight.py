"""Non-destructive checks before starting work on a Nations at Play branch."""
import argparse
import os
from pathlib import Path
import subprocess
import sys
import tempfile

if __package__:
    from . import run_tests
else:
    import run_tests


def git(root, *args):
    return subprocess.run(["git", "--no-optional-locks", *args], cwd=root,
                          check=True, text=True, capture_output=True).stdout.strip()


def check_git(root, expected, base, *, preserve_local_changes=False):
    git_dir = Path(git(root, "rev-parse", "--absolute-git-dir"))
    common = Path(git(root, "rev-parse", "--path-format=absolute", "--git-common-dir"))
    if not git_dir.samefile(common):
        raise ValueError("linked worktree detected. Return to the primary project folder.")
    print("Project", root.resolve())
    current = git(root, "branch", "--show-current")
    if not current or current == "main" or current != expected:
        raise ValueError(f"expected a task branch {expected}, found {current or 'detached HEAD'}")
    head = git(root, "rev-parse", "HEAD")
    upstream = git(root, "rev-parse", "--verify", "--end-of-options", base + "^{commit}")
    print(f"Git {current} {head} / local {base} {upstream}")
    git(root, "merge-base", "--is-ancestor", upstream, head)
    if head != upstream:
        raise ValueError("new task must start exactly at the verified main commit")
    index = root / git(root, "rev-parse", "--git-path", "index")
    if os.path.lexists(str(index) + ".lock"):
        raise ValueError("index.lock exists. Check for active Git processes. Never delete automatically.")
    # Probe the actual worktree index directory without locking or modifying Git state.
    with tempfile.NamedTemporaryFile(dir=index.parent, prefix="nap-probe-"):
        pass
    if git(root, "ls-files", "--unmerged"):
        raise ValueError("unresolved conflicts. Preserve the index and inspect git status.")
    changes = git(root, "status", "--porcelain", "--untracked-files=all")
    if changes:
        if not preserve_local_changes:
            raise ValueError("inspect git status here. For unrelated changes rerun with --preserve-local-changes.")
        print("WARN existing edits must stay out of task commits:", changes, sep="\n")


def check_runtime(root, real):
    venv = root / (".venv/Scripts/python.exe" if os.name == "nt" else ".venv/bin/python")
    python = run_tests.choose_python(None, venv, sys.executable)
    godot = run_tests.choose_godot(None)
    if not godot:
        raise ValueError("Godot missing. Set GODOT_BIN.")
    for binary, name in [(python, "Python"), (godot, "Godot")]:
        version, error = run_tests.command_version(binary, name)
        if error:
            raise ValueError(error)
        print(name, version)
        if name == "Godot" and not version.startswith("4.8."):
            raise ValueError("expected Godot 4.8.x as in the Windows export workflow")
    if not run_tests.python_gis_available(python, root):
        raise ValueError("GIS imports unavailable. See tools/gis/requirements.txt")
    folder = root / "data/generated/prg-pl-2025"
    try:
        for name in ("region_catalog.json", "map_geometry.json"):
            with (folder / name).open("rb") as stream:
                if not stream.read(1):
                    raise OSError("empty " + name)
    except OSError as error:
        if real:
            raise
        print("SKIP optional PRG:", error)
    else:
        print("PRG catalog and geometry readable. Use --real with run_tests.py for validation.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--branch", required=True, help="intended task branch")
    parser.add_argument("--base", default="origin/main", help="already fetched base ref")
    parser.add_argument("--preserve-local-changes", action="store_true",
                        help="allow reviewed unrelated edits in the primary checkout")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--real", action="store_true", help="require readable PRG inputs")
    mode.add_argument("--git-only", action="store_true", help="documentation-only changes")
    args = parser.parse_args()
    try:
        check_git(run_tests.ROOT, args.branch, args.base, preserve_local_changes=args.preserve_local_changes)
        if not args.git_only:
            check_runtime(run_tests.ROOT, args.real)
    except subprocess.CalledProcessError as error:
        print("FAIL", error, error.stderr.strip() or "Check base ancestry and local history.")
        return 1
    except (ValueError, OSError) as error:
        print("FAIL", error)
        return 1
    print("PASS preflight")
    return 0


if __name__ == "__main__":
    sys.exit(main())
