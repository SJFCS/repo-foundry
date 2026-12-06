---

name: release-changelog
description: "Use for repo-foundry release, changelog, tag, and GitHub Release operations."
---

# Release and changelog

Use this skill for versioned releases. A release changes shared history and external state, so
confirm the intended version and remote before executing irreversible steps.

## Canonical entry points

```bash
./.report-foundry/release/release.sh --help
./.report-foundry/release/release.sh
./.report-foundry/release/release.sh vX.Y.Z
./.report-foundry/release/release.sh -y vX.Y.Z
./.report-foundry/changelog/changelog-gen-all.sh
node .report-foundry/changelog/changelog-stats.mjs --latest
./.report-foundry/changelog/changelog-view.sh
```

The release CLI accepts:

```text
./release.sh [--lang zh|en] [-y|--yes] [version]
```

- `--lang zh|en` or `RELEASE_LANG=zh|en` changes the UI language only. The default is English.
- `-y` and `--yes` use the suggested version and run all remaining steps without confirmation.
  The run stops on the first failed task.
- A version may be written as `vX.Y.Z` or `X.Y.Z`.
- Without a version, the script resumes an unfinished resumable tag or asks git-cliff for the
  next version.
- The interactive prompt accepts `Enter` or `y` to execute, `s` to skip, `a` to run all remaining
  steps, and `Ctrl-C` to cancel.

`release.sh` is resumable and checks this chain:

```text
Tag -> Tag Push -> Changelog Create -> Changelog Commit -> Changelog Push -> Release
```

When stdin is not a TTY, the script only creates the local annotated Tag. It does not push, create
the changelog, or create a GitHub Release, even when `-y` is used.

## Preconditions

1. Confirm the branch and remote:

   ```bash
   git status --short --branch
   git remote -v
   ```

2. Confirm one GitHub credential source. Version inference, changelog generation, and Release
   creation need `GITHUB_TOKEN` or a logged-in `gh`:

   ```bash
   gh auth status
   # Alternatively, verify the token is available without printing it:
   test -n "${GITHUB_TOKEN:-}"
   ```

3. Inspect the version suggested by git-cliff before accepting it:

   ```bash
   GITHUB_TOKEN="$(gh auth token)" git cliff \
     --config .cliff.toml --bumped-version --use-branch-tags --offline
   ```

## Version policy

- Breaking change: MAJOR
- New feature: MINOR
- Fix or maintenance only: PATCH

Always derive the bump with git-cliff from the commit history. Do not edit release versions by
guesswork.

## Workflow

1. Run the canonical release script with the confirmed version.
2. Inspect `CHANGELOG/CHANGELOG-<version>.md` and
   `CHANGELOG/assets/stats/CHANGELOG-<version>.svg` when they are created.
3. Verify the local Tag, `chore(version): 🎉 bump to <tag>` commit, remote Tag, and GitHub Release.
4. If interrupted, rerun the script and let it detect missing steps.

Useful inspection commands:

```bash
git show --stat --oneline <tag>
git ls-remote --tags origin <tag>
gh release view <tag>
```

The other changelog entry points are separate utilities:

- `changelog-gen-all.sh` backfills historical versions. It supports `--force`, `--offline`,
  `--all-tags`, and `--any-tags`.
- `changelog-stats.mjs --latest` regenerates the latest statistics SVG. Use `--tag` and `--range`
  together for an explicit version range.
- `changelog-view.sh` only creates a local annotated Tag after selecting an existing CHANGELOG.

## Rules

- Do not rewrite published history.
- Do not use bare `git push --force`.
- Do not modify historical CHANGELOG files by hand unless repairing a documented generation error.
- Do not publish, tag, or create a Release unless the user explicitly requested it.
- Never print release tokens or GitHub credentials.

## Recovery

If a release is partially complete:

- Missing local tag: rerun the release flow.
- Missing remote Tag: push only the intended Tag.
- Missing changelog or statistics SVG: rerun Changelog Create and inspect both files.
- Missing changelog commit: inspect the worktree, then rerun Changelog Commit.
- Missing changelog push: rerun Changelog Push for the current branch.
- Missing GitHub Release: rerun Release; do not recreate the Tag.
- Draft Release: inspect it with `gh release view <tag>` and resolve it manually before retrying.
- Remote Tag points to another commit: stop and investigate. Do not move or overwrite the Tag.
