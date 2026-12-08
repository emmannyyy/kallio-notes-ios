# Rules for every Lead F card (1xx-kallio-*)

1. **Clean room.** Allowed sources: this repo's current working tree (read freely), the specs in
   `/Volumes/Regular Files/Repos/kallio-qa/specs/` (especially `kallio-format.md`), and public platform docs.
   Forbidden: the Xournal++ source (any checkout, including `emmannyyy/xournalpp`), Rnote or any other GPL notes app,
   the folders `kallio-notes-macos`, `kallio-notes-linux`, `kallio-notes-windows`, `xournal-android`,
   `xournal-web`, `XournalPad`, and **git history** of this repo (no `git log -p`, `git show <old commit>`, `git blame`).
2. **Machine (16 GB Mac).** Every `swift build`, `swift test`, `xcodebuild` or simulator run goes through the queue:
   `"/Volumes/Regular Files/Repos/kallio-qa/bin/kallio-heavy" "<label>" <command>`, in the foreground, one at a time.
   Use the repo scripts (`scripts/test.sh`, `scripts/build-app.sh`), never `swift test` directly. Never boot a
   simulator unless the card says so; shut it down after (`xcrun simctl shutdown all`).
3. **Files.** Change only the files the card lists. If you must touch another file, keep the change small and say
   why in your final message. Never hand-edit `*.xcodeproj`; edit `project.yml` and run `xcodegen generate`.
4. **Git.** Work in the worktree the card names, on its branch. Commit only your own paths
   (`git add <paths>`, never `git add -A`). No `git stash`. Commit message ends with
   `Co-Authored-By: <your model name> <noreply@anthropic.com>` (DeepSeek: `Co-Authored-By: DeepSeek V4.1 Flash <noreply@deepseek.com>`).
   Push the branch and open a PR to `master` with `gh pr create`; the body ends with
   `🤖 Generated with [Claude Code](https://claude.com/claude-code)`. Do not merge.
5. **No secrets**, no network calls in tests, never write to Supabase.
6. **Don't add, change or discuss licence files or licence headers.** New files get no licence header.
7. **Done** = the card's tests pass with the card's exact command, the build is clean (no new warnings in your
   files), and your final message lists: the PR URL, the files changed, the test command and its last lines of
   output, and anything you could not do.

