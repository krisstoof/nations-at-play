# Task setup and delivery

## Before editing
1. In the primary folder record `git status --short --branch --untracked-files=all` before editing. Inspect existing staged and unstaged changes once. For a new task run the startup command in [AGENTS.md](../../AGENTS.md). Treat the before/after status and verified branch as the baseline. Protect files before running generators. Preserve the baseline on resume.
2. The command checks the proposed name and remote main together, fetches only stale or missing main and runs a safe local switch. If the project Python is unavailable, use Git directly. Verify the tip via `git ls-remote origin refs/heads/main` or GitHub, fetch missing commits with `git fetch --no-write-fetch-head origin`, then use `git switch --no-overwrite-ignore --no-track -c <new-branch> <verified-sha>`. Confirm root, branch and exact HEAD. If metadata writes are denied, address the specific permission once. Do not retry unchanged commands or relocate the task.
3. For an existing branch inspect work before switching. Never repeat --start after a successful switch, even if a later check fails. Preserve actual edits from earlier isolated branches and transfer verified work safely. Leave empty old branches untouched. If transfer is unclear or Git blocks the switch, identify the conflict and continue independent work. Never discard changes or bypass safeguards.
4. Ordinary features need no pre-edit test run. For fixes use a minimal reproduction or regression test. For required before/after comparisons gather targeted evidence. Run a full baseline only if explicitly required or essential to isolate a cross-project regression. For docs check scope and links.

## Clean up task outputs

1. Prefer targeted capture flags. A HUD run with `--capture` can overwrite screenshots for earlier PRs, including `artifacts/pr-81-event-journal/`. Keep logs and temporary backups outside the repository.
2. After tests and after committing, compare status, staged and unstaged diffs with the baseline. Commit missing deliverables, including required screenshots and UIDs for new scripts. Keep unfinished implementation recoverable if blocked.
3. Undo only verified byproducts of your own commands. For a previously clean tracked file with only disposable changes, use `git restore --source=HEAD --worktree -- <exact-path>` after checking the index and current contents. Unstage only your own accidental additions on previously clean paths. Delete only exact untracked scratch files you created and verified unchanged. Never use blanket restore, reset, stash, clean or directory deletion.
4. Preserve user edits, concurrent changes and uncertain files. Never infer ownership from a filename, extension or directory, including old `.task-*-preserved` backups. For mixed edits undo only your own identifiable changes. If attribution is unclear, keep the file and explain why.
5. Recheck after any later command that writes files. A clean start should end clean. Otherwise verify that unrelated working files and index entries are unchanged. Report the final status, including unresolved leftovers, without hiding changes through ignore rules.

## Review and PR
- Review the entire branch diff against the verified base plus uncommitted changes. Check scope, leaks, unintended files, license, hot loops, save compatibility and missing tests. Run git diff --check against the base. Fix in-scope findings, rerun affected checks and update relevant docs/wiki pages, provenance and release notes. Document significant architecture decisions with rationale and trade-offs.
- For authorized PR delivery, finish the local implementation, run applicable checks, review the diff and commit only task files. Use explicit paths and `git commit --only -- <task-files>` to exclude other staged changes. Confirm the branch contains the intended changes against the base. Never push an empty branch or use remote file edits as a substitute for local work.
- Recheck the destination and remote tip. Push the verified commit, then confirm the remote SHA before opening or updating the focused PR. If a push is rejected, fetch, reconcile locally and repeat affected checks before retrying. If publication is blocked, retain the local work and finish all independent checks.
- Follow .github/pull_request_template.md. Record each criterion with evidence and PASS/FAIL/SKIP. Refresh evidence for the latest revision. For an assigned issue, include its number in the PR body. Use `Closes #<number>` for a fully satisfied issue targeting main. Otherwise use `Refs #<number>` and keep incomplete work in draft. Continue while the draft is open. Read the published PR back, verify the correct issue reference and check the issue for the PR link when available. Repair a missing or incorrect reference and include both URLs in the final report. Never invent a ticket for unnumbered work. Verify remote head and CI before reporting results. Do not merge, force-push, rewrite history, publish releases or close issues prematurely.

## Definition of done
- For player decisions, report evidence or explicit gaps for each of the five observations in the PR template.
- Verify every applicable requirement against the final changes. For a UI fix, finish regression and integration checks, inspect affected layouts, refresh required screenshots and run the full suite before reporting success.
- Check the final diff, documentation and requested delivery. For PR work confirm the remote SHA matches the tested revision and inspect CI for that SHA. If work remains, apply the continuation rules in [AGENTS.md](../../AGENTS.md). Report blocked work as incomplete.
- Code and data changes are reviewable, maintainable and compatible with the existing project.
- Checks actually run are reported with results. Manual reproduction steps are supplied where needed.
- Documentation, data provenance and tests updated where applicable.
- No hidden scope expansion, unnecessary refactoring or speculative dependencies.
