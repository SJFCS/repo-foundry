# Repository Agent Skills

Internal workflows for developing and maintaining repo-foundry. Follow the
[root guide](../AGENTS.md) for repository-wide rules.

## Active skills

| Skill               | Purpose                                                                                  |
| ------------------- | ---------------------------------------------------------------------------------------- |
| `commit-pipeline`   | Debug or change commit context generation, path rules, AI fallback, czg, and commitlint. |
| `release-changelog` | Run or repair the resumable Tag to GitHub Release flow and changelog utilities.          |

## Layout and conventions

- Each active skill lives at `.agents/skills/<name>/SKILL.md`.
- The frontmatter requires `name` and `description`; keep the description focused on when the
  skill applies.
- Add `references/`, `scripts/`, `evals/`, or `agents/` only when the workflow needs them.
- Keep sibling references relative and repository paths canonical.
- Verify commands, flags, and file locations against the current implementation before documenting
  them.
- List only skills that currently exist. Remove deleted or planned skills from the active table.
