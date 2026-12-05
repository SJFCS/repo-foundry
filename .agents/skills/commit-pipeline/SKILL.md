---

name: commit-pipeline
description: "处理本仓库提交链路时使用：czg 交互、commitlint 校验、AI 提交摘要、Bitwarden 凭据回退、提交消息排障或修改提交规则。Use when debugging or changing commit generation and validation in repo-foundry."
tags: [git, commits, commitlint, czg, ai, bitwarden]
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

- `policy.cjs`: types, emoji, scopes, issue prefixes, path rules, AI limits.
- `resolver.cjs` and `context.cjs`: staged paths, scope resolution, and diff context.
- `workflow.cjs`: environment overrides, AI priority, and fallback.
- `commit.cjs`: interactive entry point.
- `.commitlintrc.cjs` and `commitlint.cjs`: adapter layer for czg and commitlint.
- `prepare-commit-msg.sh`: optional Bitwarden and AI-key preparation.

## Debugging sequence

1. Inspect staged files and the current message:

   ```bash
   git status
   git diff --cached --stat
   ```

2. Inspect the resolved commit context:

   ```bash
   node .commitlintrc.cjs
   ```

3. Run the focused tests:

   ```bash
   node --test .report-foundry/commit/tests
   ```

4. Test the message path without committing:

   ```bash
   printf '%s\n' 'feat(api): ✨ add health endpoint' >/tmp/commit-msg
   mise exec -- commitlint --edit /tmp/commit-msg
   ```

5. Run the quick repository check:

   ```bash
   mise run verify:quick
   ```

## AI and secrets

- AI is an optional accelerator. The deterministic path rules and commitlint remain authoritative.
- Bitwarden, Keychain, or model failures must not make an ordinary commit impossible.
- Never print `CZ_OPENAI_API_KEY`, `BW_SESSION`, a master password, or a full environment dump.
- Never add AI authorship trailers to the final commit.

## Rules

- Do not duplicate type, scope, or emoji lists outside `policy.cjs`.
- Do not make commitlint depend on network access or an LLM response.
- Preserve non-interactive behavior for `git commit -m` and CI.
- Do not commit or amend unless the user asked for that action.
