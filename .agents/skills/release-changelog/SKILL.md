---

name: release-changelog
description: "创建版本、生成或修复 CHANGELOG、推送 Tag、创建 GitHub Release，或恢复中断的发布流程时使用。Use for repo-foundry release, changelog, tag, and GitHub Release operations."
tags: [release, changelog, semver, git-cliff, github-release]
---

# Release and changelog

Use this skill for versioned releases. A release changes shared history and external state, so
confirm the intended version and remote before executing irreversible steps.

## Canonical entry points

```bash
./.report-foundry/changelog/release.sh
./.report-foundry/changelog/release.sh vX.Y.Z
./.report-foundry/changelog/changelog-gen-all.sh
./.report-foundry/changelog/changelog-stats.mjs --latest
./.report-foundry/changelog/changelog-view.sh
```

`release.sh` is resumable: it checks Tag, changelog, version commit, push, and GitHub Release, then
continues only with missing steps.

Use `--tui` for the full console, `--force-tui` when a missing TTY should be an error,
`--no-tui` for line-oriented interaction, and `--non-interactive` for a safe local Tag only.
Inside the console, `Enter` executes, `s` skips, `a` runs all remaining steps, and `q` exits.

## Preconditions

1. Confirm the requested version or derive it from commits since the latest tag.
2. Confirm the branch and remote:

   ```bash
   git status --short --branch
   git remote -v
   ```

3. Confirm `gh` authentication when creating a GitHub Release.
4. Run the repository checks:

   ```bash
   mise run verify
   ```

## Version policy

- Breaking change: MAJOR
- New feature: MINOR
- Fix or maintenance only: PATCH

For this repository, derive the bump from the actual commit history with git-cliff rather than
editing a version string by guesswork.

## Workflow

1. Inspect the next version and generated changelog before publishing.
2. Run the release script with the confirmed version.
3. Verify the local tag, version commit, changelog file, remote tag, and Release page.
4. If interrupted, rerun the script and let it detect missing steps.

## Rules

- Do not rewrite published history.
- Do not use bare `git push --force`.
- Do not modify historical CHANGELOG files by hand unless repairing a documented generation error.
- Do not publish, tag, or create a Release unless the user explicitly requested it.
- Never print release tokens or GitHub credentials.

## Recovery

If a release is partially complete:

- Missing local tag: rerun the release flow.
- Missing changelog: generate it from the correct tag range.
- Missing version commit: inspect the worktree before creating one.
- Missing remote tag: push only the intended tag.
- Missing GitHub Release: rerun the Release step; do not recreate the tag.
