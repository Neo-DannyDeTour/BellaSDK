---
name: push
description: Group uncommitted changes into small, logical conventional commits and push to GitHub.
---

# `/push` — Atomic Commits & Push

Split all uncommitted changes into small, logical commits (one per feature, fix, asset, or config change) and push to `origin`.

## Steps

1. **Inspect working tree**:
   - Run `git status --short` and `git diff --stat`.
   - If working tree is clean and nothing is ahead of `origin`, report clean status and stop.

2. **Safety check**:
   - Pause and ask user before staging if any untracked secrets (`.env`, `*.key`, credentials) or unexpected large binaries appear.
   - Never force-push (`--force`) or rewrite history.

3. **Group into atomic commits**:
   - Partition modified/untracked files into small, cohesive groups by scope/feature/change (e.g., one commit per system, scene, asset, or doc update).
   - Never lump unrelated changes into one large commit.

4. **Commit each group**:
   - Stage only the files for the current group: `git add <files>`.
   - Write a Conventional Commit message:
     - Header: `<type>(<scope>): <summary>` (`<= 72` chars; types: `feat`, `fix`, `refactor`, `perf`, `docs`, `chore`, `test`, `assets`).
     - Body: concise bulleted list of what changed and why.
   - Run `git commit -m "<header>" -m "<body>"`.

5. **Fetch & pull remote changes**:
   - Run `git fetch origin`.
   - Set `BRANCH=$(git branch --show-current)`.
   - If `origin/$BRANCH` exists, run `git pull --rebase origin "$BRANCH"`.

6. **Resolve conflicts (if rebase pauses)**:
   - List conflicted files with `git diff --name-only --diff-filter=U`.
   - Auto-resolve only unambiguous, mechanical hunks (e.g., non-overlapping additions).
   - **Pause and ask user** on any semantic code conflict or `.tscn`/`.tres` scene/resource conflict.
   - Stage resolved files (`git add <files>`) and run `git rebase --continue` until rebase finishes.
   - If conflicts were resolved, run `gdformat --check`, `gdlint`, and headless GUT tests on affected files before pushing.

7. **Push to GitHub**:
   - Run `git push` (or `git push -u origin "$BRANCH"` if no upstream is set).
   - If push still fails, stop and report to user.

8. **Report**:
   - List created commit hashes + headers, pulled/rebased status, any resolved conflicts, and confirm push target branch.
