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
- `.report-foundry/commit/core/context.cjs` and `core/resolver.cjs`: staged paths, path
  matching, and the type/scope state machine.
- `.report-foundry/commit/core/workflow.cjs`: environment overrides, AI priority, and
  fallback.
- `.report-foundry/commit/cli/commit.cjs`: prepares commit context and launches czg.
- `.commitlintrc.cjs` and `.report-foundry/commit/adapters/`: adapter layer for czg and
  commitlint.
- `.report-foundry/commit/cli/prepare-commit-msg.sh`: Git hook entry and optional Bitwarden
  AI-key loading.

## Type and scope resolution

- A path rule matches when at least one staged file matches an include and no exclude pattern.
- One resolved type is selected automatically. Only different matching types create a type
  question; `typeMode` filters that conflict menu and never forces a single type into manual mode.
- Once a type is final, re-run rules for that type before merging AI values. This restores its
  breaking, footer-skip, subject, and scope defaults.
- Scopes are grouped by type. Different types keep isolated `scopeByType` candidates; rules with
  the same type merge candidates before applying `scopeMode`.
- `defaultScopeOverrides` is a default menu, not a hard allowlist. Path rules may declare custom
  scopes, and those values must be preserved through the AI merge.
- `scopeMode: candidates` asks for a scope, `first` takes the first candidate, and `join` combines
  all candidates for the selected type.

## AI merge

- AI is requested after the initial rule pass. A high-priority AI type is treated as the selected
  type and triggers a second rule resolution for that type.
- AI scope is then validated against the selected type's scope set before the type/scope
  questions are skipped.
- AI body skips the body question only when non-empty. Footer remains user-controlled unless
  `CZG_ISSUES` supplies it.

## Entry points

- `git commit` starts `prepare-commit-msg.sh`; interactive messages continue through `commit.cjs`
  and czg, then commitlint validates the result.
- `git commit -m ...` skips the interactive czg path but still runs commitlint.
- `CZG_DEBUG=1 git commit` prints the per-rule file matches, final context, and effective
  `skipQuestions` immediately before czg starts.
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
