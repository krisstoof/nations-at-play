# Task setup and delivery

## Before editing
1. Inspect local status, branches, worktrees and open PRs. Fetch remote refs when available. Start new work on a dedicated local branch from the verified default tip (feat/<issue>-name, fix/<issue>-name, chore/... or docs/...). Verify the checkout. Never start a new issue on the previous issue's branch.
   - If the task branch already exists remotely, compare its commits and diff against the base and inspect local commits and uncommitted changes. A branch with no unique changes still needs implementation. Continue locally from the current base.
   - For existing task changes, reuse the local checkout or track the matching remote branch locally. Preserve local edits and reconcile divergent histories without rewriting them. Verify each criterion locally and implement what is missing. If all criteria already pass, report evidence without manufacturing a diff or duplicate PR.
   - If the name belongs to unrelated work, choose a distinct local name and leave the other branch untouched.
2. On a fresh task run `python tools/preflight.py --branch <intended-branch>` using the planned name, not a value derived from HEAD. Use --real for required local PRG inputs, --git-only for docs, --base <verified-ref> for another known base. This checks local ancestry only. For in-progress work inspect existing edits first and preserve them.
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
