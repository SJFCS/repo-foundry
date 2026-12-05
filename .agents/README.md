# Agent assets

This directory contains the activation layer for AI coding tools.

## Layout

- `skills/<name>/SKILL.md`: first-party procedures for this repository.
- `agents/<name>.md`: portable role contracts. A runtime only uses them if it supports
  project-level agents.
- `vendor/` does not belong here. Audited third-party material lives in `../vendor/skills/`
  and is not auto-loaded.

## Rules

- Keep project facts and invariants in the root `AGENTS.md`, not in every skill.
- Write a skill only for a repeatable procedure that has a clear verification step.
- Do not place secrets, personal paths, or machine-specific state in skills or agents.
- When commands change, update the skill and `AGENTS.md` in the same change.
- Prefer calling `mise run verify` or a narrower documented command over copying shell logic.

## Current first-party skills

- `repo-foundry-maintenance`: repository tooling, hooks, CI, documentation, and troubleshooting.
- `commit-pipeline`: the czg, commitlint, AI summary, and fallback path.
- `release-changelog`: changelog generation and the resumable release flow.
