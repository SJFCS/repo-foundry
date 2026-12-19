![repo-foundry banner](docs/assets/repo-foundry-banner.svg)

# repo-foundry（启仓）

[English](README.md) | 简体中文

repo-foundry 是一套面向新仓库的可复用工程基线。它把“提交到发布”的路径标准化为可读的
提交消息、按版本归档的 CHANGELOG、可恢复的发布流程和本地 Git 钩子。

它不要求替换现有技术栈，也不接管业务代码。仓库保留自己的语言、构建工具和目录结构，
只把提交、变更日志、Tag 和 GitHub Release 的流程变成默认能力。

## 核心特性

- **提交可读**：Conventional Commits、gitmoji、czg 和 commitlint 共享同一份规则。
- **历史可复现**：git-cliff 从真实提交历史生成按版本归档的 CHANGELOG。
- **发布可恢复**：Tag、CHANGELOG、分支推送和 GitHub Release 分别检查，中断后可以继续。
- **规则可维护**：工具版本、Git 钩子、提交策略和格式化配置都有唯一入口。

## 快速开始

### 1. 安装 mise

macOS：

```bash
brew install mise
```

Linux 或没有 Homebrew 的系统：

```bash
curl https://mise.run | sh
```

重新打开终端并确认：

```bash
mise --version
```

### 2. 初始化仓库

```bash
git clone https://github.com/SJFCS/repo-foundry.git
cd repo-foundry
mise trust
mise run setup
```

`mise run setup` 会安装 `.mise.toml` 中声明的工具，包括 Node、czg、git-cliff、GitHub CLI
和 Vale；随后同步 Elastic、TechTerms 两个 Vale 包，注册 Lefthook 钩子，并把当前仓库的
Git 编辑器设为 `cat`。存在 `devops` 环境配置时一并安装其中的工具。

初始化完成后，可运行 `mise run format` 格式化仓库文件，或运行 `mise run lint` 执行只读检查。

## 提交规范

仓库统一使用 Conventional Commits，并把 gitmoji 放在类型之后：

```text
<type>(<scope>): <gitmoji> <subject>
```

示例：

```text
feat(api): ✨ add health endpoint
fix(ui): 🐛 handle empty response
chore(🤖 ci): 🔧 update workflow
docs: 📝 refresh guide
```

`scope` 可以省略。类型、emoji、scope 和路径规则的唯一事实来源是
[.report-foundry/commit/policy.cjs](.report-foundry/commit/policy.cjs)。

## AI 提交摘要

![AI-assisted commit and commit conventions](docs/assets/repo-foundry-ai-commit.svg)

AI 是可选加速器，可以根据暂存差异建议 type、scope 和 subject。`git commit` 以 LeFthook
profile 为准；当前 profile 设置 `CZG_NO_AI=1`，所以钩子不会请求 AI，只使用仓库规则和
`czg`，但仍会要求人工确认 type 和 scope。启用 AI 后，模型只能在仓库允许的范围内建议
type 和 scope，最终仍由 commitlint 约束。没有密钥、请求失败或关闭 AI 时，流程会回退到
普通 czg 模式。

可以把 OpenAI 兼容配置写入本地 czg 配置：

```bash
export OPENAI_API_KEY="sk-..."

czg \
  --api-key="$OPENAI_API_KEY" \
  --api-endpoint="https://api.openai.com/v1" \
  --api-model="gpt-4o-mini"
```

本仓库的 AI 流程会读取 `CZ_OPENAI_API_KEY` 或 czg 的本地配置。LeFthook 会硬覆盖其中
配置的变量，因此 `CZG_NO_AI=... git commit` 不会改变 profile。需要一次性启用 AI 而不修改
`.lefthook.yaml` 时，直接运行：

```bash
CZG_NO_AI=0 node .report-foundry/commit/cli/commit.cjs
```

不要在提交消息或 Pull Request 中添加 AI 署名尾注。

## CHANGELOG 与发布

发布使用 setup 已安装的 `git-cliff` 和 `gh`，并需要可用的 GitHub 凭据。先检查状态：

```bash
git status --short --branch
git remote -v
gh auth status
```

首次发布前先登录 GitHub CLI，或在环境中提供 `GITHUB_TOKEN`：

```bash
gh auth login
```

使用可恢复的行内发布流程：

| 场景         | 命令                                |
| ------------ | ----------------------------------- |
| 自动推断版本 | `lefthook run release`              |
| 指定版本     | `lefthook run release -- vX.Y.Z`    |
| 自动确认版本 | `lefthook run release -- -y vX.Y.Z` |
| 使用中文界面 | `lefthook run release -- --lang zh` |

`lefthook run release` 会把 `--` 后的参数转发给发布脚本。脚本支持 `--lang zh|en`、
`-y/--yes`、`--help` 和可选版本号；版本号可以写成 `vX.Y.Z` 或 `X.Y.Z`。
使用 `-y` 时不会显示版本输入框，任一步失败都会立即退出。

再次运行时会跳过已经完成的步骤。`stdin` 不是 TTY 时，发布脚本只创建本地 annotated Tag，
不会推送、生成 CHANGELOG 或创建 GitHub Release。

每次发布都会生成对应的版本统计卡：

![repo-foundry release statistics](docs/assets/churn-long-11.svg)

## 仓库结构

| 路径                         | 作用                                     |
| ---------------------------- | ---------------------------------------- |
| `.report-foundry/commit/`    | 提交策略、路径规则、AI 适配和 commitlint |
| `.report-foundry/release/`   | 可恢复的发布入口、状态机和任务 UI        |
| `.report-foundry/changelog/` | CHANGELOG 生成、统计 SVG 和浏览工具      |
| `.agents/skills/`            | 仓库级操作流程                           |
| `.lefthook.yaml`             | Git 钩子、release 命令和格式化任务       |
| `.mise.toml`                 | 工具版本和 setup 任务                    |
| `.vale.ini`                  | 散文、拼写和技术术语检查                 |
| `docs/`                      | 配置说明、架构和操作指南                 |
| `CHANGELOG/`                 | 按版本归档的 CHANGELOG 和统计资源        |

## 致谢

repo-foundry 的流程设计参考了许多开源项目和公开规范。

### 灵感来源

- [koji](https://github.com/cococonscious/koji)：路径规则以及 type/scope 自动填充的参考。
- [Conventional Commits](https://www.conventionalcommits.org/)：提交类型和语义化版本的基础。
- [gitmoji](https://gitmoji.dev/)：用 emoji 表达提交意图。
- [Keep a Changelog](https://keepachangelog.com/)：面向读者的变更日志组织方式。
- [Commitizen](https://commitizen-tools.github.io/commitizen/) 和
  [cz-git](https://github.com/Zhengqbbb/cz-git)：交互式提交与规范化提示。
- [git-cliff](https://git-cliff.org/)：从 Git 历史生成 CHANGELOG。
- [Lefthook](https://github.com/evilmartians/lefthook) 和
  [mise](https://mise.jdx.dev/)：钩子编排与工具环境管理。
- [pre-commit](https://pre-commit.com/) 和 [prek](https://github.com/j178/prek)：本地检查清单。

### 直接使用

- 环境与钩子：mise、Lefthook、Prek、Gitleaks、git-cliff、GitHub CLI。
- 提交链路：czg、cz-git、commitlint、Node.js。
- 格式化与检查：Biome、Prettier、markdownlint-cli2、Vale、zhfmt、Lychee、Taplo、Ruff、
  shfmt、ShellCheck、Terraform、goimports。

感谢这些项目的维护者和贡献者。
