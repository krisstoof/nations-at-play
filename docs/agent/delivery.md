# Task setup and delivery

## Before editing
1. Inspect git status, current branch and open PRs. Refresh origin/main if available. Create a dedicated branch from the verified default tip (feat/<issue>-name, fix/<issue>-name, chore/... or docs/...). Resume a reviewed PR on its own branch. Verify branch creation succeeded. Never continue another issue on the previous branch.
2. On a fresh task run `python tools/preflight.py --branch <intended-branch>` using the planned name, not a value derived from HEAD. Use --real for required local PRG inputs, --git-only for docs, --base <verified-ref> for another known base. This checks local ancestry only. In API-only work verify remote base and branch SHA explicitly. For in-progress work inspect existing edits first and preserve them.
3. On a wrong branch, lock, stale base or unrelated work, isolate the task on a clean worktree or dedicated remote branch. Never remove locks, reset, auto-stash or overwrite user changes. Resolve environment gaps where possible. Record unavailable checks. Do not mark affected criteria passed.
4. Capture relevant baseline results before implementation. Use tools/run_tests.py for code. For docs-only work check links and changed files. For tooling run focused tests too.

## Review and PR
- Review the entire branch diff against the verified base plus uncommitted changes. Check scope, leaks, unintended files, license, hot loops, save compatibility and missing tests. Run git diff --check against the base. Fix in-scope findings, rerun affected checks and update relevant docs/wiki pages, provenance and release notes. Document significant architecture decisions with rationale and trade-offs.
- For code delivery open a focused PR following .github/pull_request_template.md. Record each criterion with evidence and PASS/FAIL/SKIP. For authorized PR delivery, commit and push scoped changes to the task branch, update the existing PR if present and refresh evidence for the latest revision. Keep incomplete work draft and use Refs. Continue working while the draft is open. Use Closes only for fully satisfied issues. Verify remote head and CI before reporting results. Do not merge, force-push, rewrite history, publish releases or close issues prematurely. Respect protections and preserve unrelated work.

## Definition of done
- For player decisions, report evidence or explicit gaps for each of the five observations in the PR template.
- Verify every applicable requirement against the final changes. For a UI fix, finish regression and integration checks, inspect affected layouts, refresh required screenshots and run the full suite before reporting success.
- Check the final diff, documentation and requested delivery. For PR work confirm the remote SHA matches the tested revision and inspect CI for that SHA. If work remains, apply the continuation rules in [AGENTS.md](../../AGENTS.md). Report blocked work as incomplete.
- Code and data changes are reviewable, maintainable and compatible with the existing project.
- Checks actually run are reported with results. Manual reproduction steps are supplied where needed.
- Documentation, data provenance and tests updated where applicable.
- No hidden scope expansion, unnecessary refactoring or speculative dependencies.
