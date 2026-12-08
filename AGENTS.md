# repo-foundry Agent Guide

## Purpose

This repository is a reusable engineering baseline for Git history, commits, changelogs,
releases, formatting, and local hooks. It is not currently a skill registry. Do not create
top-level `skills/`, `registry/`, or `scripts/` directories unless the task explicitly changes
the repository into one.

Read this file first. Tool-specific instruction files should point here instead of maintaining
a second copy of the rules.

## Sources of truth

| Concern                                     | Canonical source                                                                                                              |
| ------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------- |
| Runtime and tool versions                   | `.mise.toml`                                                                                                                  |
| Git hook orchestration                      | `.lefthook.yaml`                                                                                                              |
| Commit types, emoji, scopes, and path rules | `.report-foundry/commit/policy.cjs`                                                                                           |
| Commit workflow and AI fallback             | `.report-foundry/commit/core/workflow.cjs`                                                                                    |
| Commit module documentation                 | `.report-foundry/commit/README.md`                                                                                            |
| Formatting and lint configuration           | root dotfiles such as `.biome.jsonc`, `.prettierrc.yaml`, `.markdownlint-cli2.yaml`, `.vale.ini`, `.taplo.toml`, `.ruff.toml` |
| Release and changelog procedure             | `.report-foundry/changelog/` and `docs/`                                                                                      |
| Active repository skills                    | `.agents/skills/`                                                                                                             |
| Archived third-party skills                 | `vendor/skills/` (reference only, not auto-loaded)                                                                            |

When documentation and executable configuration disagree, treat the executable configuration as
the implementation and update the documentation in the same change.

## Commit contract

The repository's active convention is **Conventional Commits with a gitmoji after the type**:

```text
<type>(<scope>): <gitmoji> <subject>
```

Examples:

```text
feat(api): ✨ add health endpoint
fix(ui): 🐛 handle empty response
chore(🤖 ci): 🔧 update workflow
docs: 📝 refresh repository guide
```

Rules:

- Use the type and scope values from `.report-foundry/commit/policy.cjs`.
- Derive the version bump from git-cliff based on conventional commits; never guess or hardcode a release version.
- Do not add `Co-Authored-By: <AI>` or “Generated with” trailers.
- Do not commit, amend, rebase, force-push, tag, or publish unless the user explicitly asks.
- Never use `git push --force`; use `--force-with-lease` only when history rewriting was requested.

## Working rules

- Inspect the relevant source files and current diff before editing.
- Keep changes focused. Do not reformat unrelated code or rewrite historical CHANGELOG files.
- Update documentation when paths, commands, generated files, or configuration names change.
- Prefer repository commands over ad-hoc shell pipelines.
- Treat secrets as non-printable. Never echo environment variables that may contain credentials.
- Do not modify `.git`, rewrite published history, or discard user changes without explicit instruction.
