![repo-foundry banner](docs/assets/repo-foundry-banner.svg)

# repo-foundry

English | [简体中文](README.zh-CN.md)

repo-foundry is a reusable engineering baseline for new repositories. It standardizes the path
from commit to release with readable commit messages, versioned changelogs, resumable releases,
and local Git hooks.

It does not require replacing your existing stack or take over application code. The repository
keeps its own language, build tools, and directory layout; repo-foundry makes commits, changelogs,
Tags, and GitHub Releases default capabilities.

## Core features

- **Readable commits**: Conventional Commits, gitmoji, czg, and commitlint share one policy.
- **Reproducible history**: git-cliff generates versioned changelogs from real commit history.
- **Resumable releases**: Tags, changelogs, branch pushes, and GitHub Releases are checked
  independently and can continue after an interruption.
- **Maintainable rules**: tool versions, Git hooks, commit policy, and formatting configuration
  each have a canonical entry point.

## Quick start

### 1. Install mise

macOS:

```bash
brew install mise
```

Linux or systems without Homebrew:

```bash
curl https://mise.run | sh
```

Reopen the terminal and verify:

```bash
mise --version
```

### 2. Initialize the repository

```bash
git clone https://github.com/SJFCS/repo-foundry.git
cd repo-foundry
mise trust
mise run setup
```

`mise run setup` installs the tools declared in `.mise.toml`, including Node, czg, git-cliff,
GitHub CLI, and Vale. It then syncs the Elastic and TechTerms Vale packages, registers the
Lefthook hooks, and sets the repository-local Git editor to `cat`. When a `devops` environment is
configured, it also installs that environment's tools.

After initialization, run `mise run format` to format repository files, or `mise run lint` to run
the same checks without modifying files.

## Commit convention

The repository uses Conventional Commits with the gitmoji after the type:

```text
<type>(<scope>): <gitmoji> <subject>
```

Examples:

```text
feat(api): ✨ add health endpoint
fix(ui): 🐛 handle empty response
chore(🤖 ci): 🔧 update workflow
docs: 📝 refresh guide
```

`scope` is optional. The single source of truth for types, emoji, scopes, and path rules is
[.report-foundry/commit/policy.cjs](.report-foundry/commit/policy.cjs).

## AI commit summaries

![AI-assisted commit and commit conventions](docs/assets/repo-foundry-ai-commit.svg)

AI is an optional accelerator. The LeFthook profile is authoritative for `git commit`. The current
profile sets `CZG_NO_AI=1`, so the hook uses repository rules and `czg` without requesting AI; it
still performs manual type and scope selection. When AI is enabled, the model may choose type and
scope from values allowed by repository policy, `czg` confirms the message, and commitlint
validates it. If no key is available, a request fails, or AI is disabled, the flow falls back to
plain `czg`.

You can write OpenAI-compatible settings to the local czg configuration:

```bash
export OPENAI_API_KEY="sk-..."

czg \
  --api-key="$OPENAI_API_KEY" \
  --api-endpoint="https://api.openai.com/v1" \
  --api-model="gpt-4o-mini"
```

The repository's AI flow reads `CZ_OPENAI_API_KEY` or czg's local configuration. LeFthook hard
overrides its configured variables, so a one-off `CZG_NO_AI=... git commit` does not change the
profile. Run `commit.cjs` directly to exercise AI without editing `.lefthook.yaml`:

```bash
CZG_NO_AI=0 node .report-foundry/commit/cli/commit.cjs
```

Do not add AI authorship trailers to commit messages or pull requests.

## Changelog and releases

Releases use the `git-cliff` and `gh` installed by setup and require working GitHub credentials.
Check the current state first:

```bash
git status --short --branch
git remote -v
gh auth status
```

Before the first release, sign in to GitHub CLI or provide `GITHUB_TOKEN` in the environment:

```bash
gh auth login
```

Use the resumable inline release flow:

| Use case                 | Command                             |
| ------------------------ | ----------------------------------- |
| Infer the next version   | `lefthook run release`              |
| Use an explicit version  | `lefthook run release -- vX.Y.Z`    |
| Auto-confirm the version | `lefthook run release -- -y vX.Y.Z` |
| Use the Chinese UI       | `lefthook run release -- --lang zh` |

`lefthook run release` forwards arguments after `--` to the release script. The script supports
`--lang zh|en`, `-y/--yes`, `--help`, and an optional version. A version may be written as
`vX.Y.Z` or `X.Y.Z`. With `-y`, the version prompt is skipped and the run stops at the first
failed step.

Completed steps are skipped when the command is rerun. If stdin is not a TTY, the release script
only creates a local annotated Tag; it does not push, generate a changelog, or create a GitHub
Release.

Each release generates a version statistics card:

![repo-foundry release statistics](docs/assets/churn-long-11.svg)

## Repository layout

| Path                         | Purpose                                            |
| ---------------------------- | -------------------------------------------------- |
| `.report-foundry/commit/`    | Commit policy, path rules, AI adapter, and linting |
| `.report-foundry/release/`   | Resumable release entry point, state, and task UI  |
| `.report-foundry/changelog/` | Changelog generation, statistics SVG, and viewer   |
| `.agents/skills/`            | Repository-level operating procedures              |
| `.lefthook.yaml`             | Git hooks, release command, and formatting jobs    |
| `.mise.toml`                 | Tool versions and the setup task                   |
| `.vale.ini`                  | Prose, spelling, and technical term linting        |
| `docs/`                      | Configuration, architecture, and operating guides  |
| `CHANGELOG/`                 | Versioned changelogs and generated assets          |

## Acknowledgements

repo-foundry's workflow design draws on many open-source projects and public specifications.

### Inspiration

- [koji](https://github.com/cococonscious/koji): reference for path rules and automatic type/scope
  selection.
- [Conventional Commits](https://www.conventionalcommits.org/): the basis for commit types and
  semantic versioning.
- [gitmoji](https://gitmoji.dev/): expressing commit intent with emoji.
- [Keep a Changelog](https://keepachangelog.com/): reader-focused changelog organization.
- [Commitizen](https://commitizen-tools.github.io/commitizen/) and
  [cz-git](https://github.com/Zhengqbbb/cz-git): interactive commits and normalized prompts.
- [git-cliff](https://git-cliff.org/): generating changelogs from Git history.
- [Lefthook](https://github.com/evilmartians/lefthook) and
  [mise](https://mise.jdx.dev/): hook orchestration and tool environment management.
- [pre-commit](https://pre-commit.com/) and [prek](https://github.com/j178/prek): local checklists.

### Built with

- Environment and hooks: mise, Lefthook, Prek, Gitleaks, git-cliff, GitHub CLI.
- Commit pipeline: czg, cz-git, commitlint, Node.js.
- Formatting and checks: Biome, Prettier, markdownlint-cli2, Vale, zhfmt, Lychee, Taplo, Ruff,
  shfmt, ShellCheck, Terraform, goimports.

Thanks to the maintainers and contributors of these projects.
