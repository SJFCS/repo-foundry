---

name: commit-pipeline
description: "Use when debugging or changing commit generation and validation in repo-foundry."
---

# Commit pipeline

Use this skill for the local commit workflow. Generic third-party Git guidance is subordinate to
this repository's policy.

## Active convention

```text
<type>(<scope>): <gitmoji> <subject>
```

The type comes first. The emoji belongs in the subject or, for some chore scopes, inside the
scope. The canonical values live in `.report-foundry/commit/policy.cjs`.

## Architecture

- `.report-foundry/commit/policy.cjs`: types, emoji, scopes, issue prefixes, path rules, AI limits.
- `.report-foundry/commit/core/context.cjs` and `core/resolver.cjs`: staged paths, scope
  resolution, and diff context.
- `.report-foundry/commit/core/workflow.cjs`: environment overrides, AI priority, and
  fallback.
- `.report-foundry/commit/cli/commit.cjs`: prepares commit context and launches czg.
- `.commitlintrc.cjs` and `.report-foundry/commit/adapters/`: adapter layer for czg and
  commitlint.
- `.report-foundry/commit/cli/prepare-commit-msg.sh`: Git hook entry and credential-provider
  selection.
- `.report-foundry/commit/cli/bitwarden.sh`: optional Bitwarden AI-key adapter.

## Entry points

- `git commit` starts `prepare-commit-msg.sh`; interactive messages continue through `commit.cjs`
  and czg, then commitlint validates the result.
- `git commit -m ...` skips the interactive czg path but still runs commitlint.
- `COMMITLINT_DEBUG=1 node .commitlintrc.cjs` prints the resolved context for the staged files.
- `node --test .report-foundry/commit/tests` runs the commit pipeline tests.
- `mise exec -- commitlint --edit <message-file>` validates a message without committing.

## AI and secrets

- AI is an optional accelerator. The deterministic path rules and commitlint remain authoritative.
- Never print `CZ_OPENAI_API_KEY`, `BW_SESSION`, a master password, or a full environment dump.
- Never add AI authorship trailers to the final commit.

## Rules

- Do not duplicate type, scope, or emoji lists outside `policy.cjs`.
- Do not commit or amend unless the user asked for that action.
