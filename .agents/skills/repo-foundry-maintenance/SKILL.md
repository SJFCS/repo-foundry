---

name: repo-foundry-maintenance
description: "维护 repo-foundry 仓库自身时使用：修改 mise 工具链、Lefthook/prek、格式化配置、CI、GitHub 文档结构或排查本地钩子问题。Use when changing repository tooling, hooks, CI, or documentation in this repository."
tags: [repository, tooling, hooks, ci, mise, lefthook, documentation]
---

# repo-foundry maintenance

Use this skill when changing the repository's own engineering infrastructure rather than an
application feature.

## Read first

1. `AGENTS.md`
2. `.mise.toml`
3. `.lefthook.yaml`
4. `docs/FORMATTING.md` when formatting behavior is involved
5. `README.md` when a command, path, or repository map changes

## Source of truth

| Change                                     | Edit                        |
| ------------------------------------------ | --------------------------- |
| Tool versions or task entry points         | `.mise.toml`                |
| Git hook stages and commands               | `.lefthook.yaml`            |
| Formatting and lint rules                  | the matching root dotfile   |
| Broad checks used by hooks, CI, and agents | `.report-foundry/verify.sh` |
| CI execution                               | `.github/workflows/ci.yml`  |
| Repository facts and guardrails            | `AGENTS.md`                 |

Do not create parallel copies of a verification command in a hook, workflow, README, and skill.
Add it to the verification entry point and reference that entry point.

## Workflow

1. Inspect `git status` and the relevant source files.
2. Make the smallest change at the canonical source.
3. Update documentation in the same change when file names, commands, or behavior change.
4. Run the narrow check first, then the full check.
5. Report the exact checks and results.

## Common changes

### Add or upgrade a tool

- Edit the `[tools]` section of `.mise.toml`.
- Prefer a pinned version for reproducible CI unless the repository intentionally follows latest.
- Run `mise install`.
- Update commands or documentation that depend on the tool.

### Add a hook

- Put fast, deterministic checks in `pre-commit`.
- Use `pre-push` or CI for slower checks.
- Pass staged files through Lefthook; do not scan the whole repository when a staged-file check is enough.
- Remember that `stage_fixed: true` can include previously unstaged changes from the same file.
- Run `lefthook validate` and the hook command directly.

### Change formatting

- Change the tool configuration, not an undocumented command in a prompt.
- Do not run `biome check --write .` as a maintenance shortcut; it rewrites unrelated legacy code.
- Format only touched files.
- Keep `docs/FORMATTING.md` aligned with the actual hook.

### Change CI

- Reuse `mise run verify`.
- Keep `permissions` minimal.
- Do not put model credentials or interactive commands in CI.
- Make long-running or network-dependent checks separate from the required local path.

## Guardrails

- Do not add `skills/`, `registry/`, or `scripts/` solely because an older instruction mentioned them.
- Do not edit `vendor/` content as if it were first-party behavior.
- Do not rewrite historical `CHANGELOG/` files outside the release flow.
- Do not silently skip a failing check. Report it and fix the source when it is in scope.

## Finish criteria

- Relevant configuration and documentation agree.
- `mise run verify` passes, or the remaining failure is explained with the exact command and reason.
