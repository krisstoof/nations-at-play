# Task setup and delivery

## Before editing
1. Inspect status, worktrees, local and remote branches and open PRs. Distinguish a new task from continuing the same unfinished work.
   - **Every new task:** run `git fetch origin`, verify the current `origin/main` tip and create a fresh local branch with `git switch --no-track -c <new-branch> origin/main`. For a separate worktree use `git worktree add --no-track -b <new-branch> <path> origin/main`. Never use the previous task branch, a PR head or an unverified local main as the starting point. If fetch fails, verify main through GitHub and use that exact commit in a local checkout when available.
   - Choose a unique name (feat/<issue>-name, fix/<issue>-name, chore/... or docs/...). If it already exists locally or remotely, even if empty or merged, choose another name. Leave existing branches untouched.
   - **Same unfinished task or open PR only:** inspect local edits and compare existing commits with main. Preserve and continue the actual work on its branch. A remote branch alone is insufficient evidence of work. If it contains no task changes and there is no local work, follow the new-task procedure. Check acceptance criteria and implement missing changes locally.
2. Before editing a new task, verify `git rev-parse HEAD` equals the verified main SHA exactly. An ancestry check alone allows extra commits. Run `python tools/preflight.py --branch <intended-branch> --base origin/main` with the planned name. If working from a separately verified main commit, pass its SHA as the base. Use --real for required local PRG inputs and --git-only for docs.
3. On a wrong branch, lock, stale base or unrelated work, isolate the task on a clean local worktree or separate local clone. Never remove locks, reset, auto-stash or overwrite user changes. Resolve environment gaps where possible. Record unavailable checks. Do not mark affected criteria passed.
4. Capture relevant baseline results before implementation. Use tools/run_tests.py for code. For docs-only work check links and changed files. For tooling run focused tests too.

## Review and PR
- Review the entire branch diff against the verified base plus uncommitted changes. Check scope, leaks, unintended files, license, hot loops, save compatibility and missing tests. Run git diff --check against the base. Fix in-scope findings, rerun affected checks and update relevant docs/wiki pages, provenance and release notes. Document significant architecture decisions with rationale and trade-offs.
- For authorized PR delivery, finish the local implementation, run applicable checks, review the diff and commit only task files. Confirm the branch contains the intended changes against the base. Never push an empty branch or use remote file edits as a substitute for local work.
- Recheck the destination and remote tip. Push the verified commit, then confirm the remote SHA before opening or updating the focused PR. If a push is rejected, fetch, reconcile locally and repeat affected checks before retrying. If publication is blocked, retain the local work and finish all independent checks.
- Follow .github/pull_request_template.md. Record each criterion with evidence and PASS/FAIL/SKIP. Refresh evidence for the latest revision. Keep incomplete existing PRs in draft and use Refs. Continue working while the draft is open. Use Closes only for fully satisfied issues. Verify remote head and CI before reporting results. Do not merge, force-push, rewrite history, publish releases or close issues prematurely.

## Definition of done
- For player decisions, report evidence or explicit gaps for each of the five observations in the PR template.
- Verify every applicable requirement against the final changes. For a UI fix, finish regression and integration checks, inspect affected layouts, refresh required screenshots and run the full suite before reporting success.
- Check the final diff, documentation and requested delivery. For PR work confirm the remote SHA matches the tested revision and inspect CI for that SHA. If work remains, apply the continuation rules in [AGENTS.md](../../AGENTS.md). Report blocked work as incomplete.
- Code and data changes are reviewable, maintainable and compatible with the existing project.
- Checks actually run are reported with results. Manual reproduction steps are supplied where needed.
- Documentation, data provenance and tests updated where applicable.
- No hidden scope expansion, unnecessary refactoring or speculative dependencies.
