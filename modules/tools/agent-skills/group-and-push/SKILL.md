---
name: group-and-push
description: Group uncommitted git changes into logical, atomic commits and push them to the remote branch. Use when asked to group changes into commits and push, or invoked as /group-and-push.
---

# Group and push

Group uncommitted changes into logical, atomic commits and push the current branch to its remote.

## Steps

1. **Inspect the working tree and history.**
   - Run `git status`, `git diff`, and `git diff --cached` to inspect all modified, deleted, and untracked files.
   - Run `git log -n 10 --oneline` to match the repository commit message format.
   - Check the current branch and upstream tracking branch with `git status -sb`.
   - If there are no uncommitted changes and no unpushed commits, report that and stop. If there are only unpushed commits, confirm whether to push them or push if the user requested it.

2. **Check for unsafe files.**
   - Do not commit secrets, credentials, `.env` files, private keys, or unintended build artifacts.
   - Leave those files unstaged and report them to the user.

3. **Group changes into atomic commits.**
   - Group related changes so each commit represents one coherent change (for example: separate refactoring from behaviour changes, keep tests with the code they test, separate unrelated fixes).
   - If a single file contains unrelated changes, stage only the relevant hunks when practical.
   - Respect already-staged changes instead of silently discarding them.

4. **Stage and commit each group.**
   - Stage only the files or hunks for the current group.
   - Write a concise, all-lowercase commit message. Follow the repository's semantic/conventional commit format (such as `feat:`, `fix:`, `refactor:`, `docs:`, `test:`, `chore:`) when the repository uses it.
   - Do not bypass git hooks (`--no-verify`) unless the user explicitly asks.
   - Repeat until all intended changes are committed.

5. **Push to the remote.**
   - Push the current branch (`git push`, or `git push -u origin <branch>` if no upstream branch is configured).
   - Never force-push (`--force` or `--force-with-lease`) or amend already-pushed commits unless the user explicitly asks.

6. **Report the result.**
   - List each created commit (short SHA and subject).
   - State the remote and branch pushed to.
   - List any files intentionally left uncommitted.
