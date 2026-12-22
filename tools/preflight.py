"""Check the current task branch or explicitly start a new one in this checkout."""
import argparse
import os
from pathlib import Path
import subprocess
import sys

if __package__:
    from . import run_tests
else:
    import run_tests


def git(root, *args):
    return subprocess.run(["git", "--no-optional-locks", *args], cwd=root,
                          check=True, text=True, capture_output=True).stdout.strip()


def inspect_checkout(root, preserve_local_changes):
    git_dir = Path(git(root, "rev-parse", "--absolute-git-dir"))
    common = Path(git(root, "rev-parse", "--path-format=absolute", "--git-common-dir"))
    if not git_dir.samefile(common):
        raise ValueError("linked worktree detected. Return to the primary project folder.")
    print("Project", root.resolve())
    index = root / git(root, "rev-parse", "--git-path", "index")
    if os.path.lexists(str(index) + ".lock"):
        raise ValueError("index.lock exists. Check for active Git processes. Never delete automatically.")
    if git(root, "ls-files", "--unmerged"):
        raise ValueError("unresolved conflicts. Preserve the index and inspect git status.")
    changes = git(root, "status", "--porcelain", "--untracked-files=all")
    if changes and not preserve_local_changes:
        raise ValueError(f"review these changes before using --preserve-local-changes:\n{changes}")
    return changes


def start_branch(root, branch):
    """Check both remote names in one read. Fetch only if origin/main is stale."""
    if branch == "main" or git(root, "check-ref-format", "--branch", branch) != branch:
        raise ValueError("use a literal task branch name")
    if git(root, "branch", "--list", branch):
        raise ValueError(f"local branch already exists: {branch}")
    main = "refs/heads/main"
    task = f"refs/heads/{branch}"
    refs = git(root, "ls-remote", "--heads", "origin", main, task)
    tips = {ref: sha for sha, ref in (line.split() for line in refs.splitlines())}
    if main not in tips or task in tips:
        raise ValueError("missing remote main or task branch already published")
    tracking = "refs/remotes/origin/main"
    if git(root, "for-each-ref", "--format=%(objectname)", tracking) != tips[main]:
        git(root, "fetch", "--no-write-fetch-head", "--no-tags", "origin", f"{main}:{tracking}")
        if git(root, "rev-parse", tracking) != tips[main]:
            raise ValueError("remote main changed during fetch. Recheck before switching.")
    git(root, "switch", "--no-overwrite-ignore", "--no-track", "-c", branch, tips[main])
    return tips[main]


def check_git(root, expected, base, *, preserve_local_changes=False, start=False):
    changes = inspect_checkout(root, preserve_local_changes)
    if start:
        base = start_branch(root, expected)
        if git(root, "status", "--porcelain", "--untracked-files=all") != changes:
            raise ValueError("status changed during switch. Inspect local edits on the new branch.")
    current = git(root, "branch", "--show-current")
    if not current or current == "main" or current != expected:
        raise ValueError(f"expected a task branch {expected}, found {current or 'detached HEAD'}")
    head = git(root, "rev-parse", "HEAD")
    upstream = git(root, "rev-parse", "--verify", "--end-of-options", base + "^{commit}")
    print(f"Git {current} {head} / verified remote main" if start else f"Git {current} {head} / local {base} {upstream}")
    git(root, "merge-base", "--is-ancestor", upstream, head)
    if head != upstream:
        raise ValueError("new task must start exactly at the verified main commit")

    if changes:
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
        print(name, version, binary)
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
    source = parser.add_mutually_exclusive_group()
    source.add_argument("--base", help="already fetched base ref (default origin/main)")
    source.add_argument("--start", action="store_true", help="create and switch to a new local branch from verified remote main")
    parser.add_argument("--preserve-local-changes", action="store_true",
                        help="allow reviewed unrelated edits in the primary checkout")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--real", action="store_true", help="require readable PRG inputs")
    mode.add_argument("--git-only", action="store_true", help="documentation-only changes")
    args = parser.parse_args()
    try:
        check_git(run_tests.ROOT, args.branch, args.base or "origin/main",
                  preserve_local_changes=args.preserve_local_changes, start=args.start)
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
