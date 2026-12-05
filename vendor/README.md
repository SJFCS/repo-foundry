# Vendored skills

This directory stores audited third-party skills for reference and controlled reuse.

Files here are **not auto-loaded** by the agent runtime. To activate one, review it, pin its
source/version, adapt it to this repository, and copy or export it to `.agents/skills/`.

## inventory

- `skills/git-workflow`: imported generic Git conventions. It is archived because its gitmoji
  ordering and sibling-skill references conflict with this repository's active policy. The active
  contract is `AGENTS.md` plus `.agents/skills/commit-pipeline/`.
