![repo-foundry banner](docs/assets/repo-foundry-banner.svg)

# repo-foundry

repo-foundry（启仓）是一套面向新仓库的工程化起点：用统一的提交格式、可恢复的发布流程、
自动生成的 CHANGELOG 和本地 Git 钩子，减少每个项目重复搭建基础设施的成本。

它不要求替换现有技术栈，也不接管业务代码。仓库保留自己的语言、构建工具和目录结构，
只把“提交到发布”这一段流程变成默认能力。

## 为什么是 repo-foundry

- **提交可读**：Conventional Commits、gitmoji、czg 和 commitlint 共享同一份规则。
- **历史可信**：git-cliff 从真实提交生成按版本归档的 CHANGELOG。
- **发布可恢复**：Tag、CHANGELOG、版本提交、推送和 GitHub Release 分开检查，中断后可继续。
- **规则可维护**：工具版本、钩子阶段、提交策略和格式化配置都有明确入口。

## 快速开始

### 安装 mise

macOS：

```bash
brew install mise
```

Linux 或没有 Homebrew 的 macOS：

```bash
curl https://mise.run | sh
```

安装后重新打开终端，确认 `mise --version` 可以执行。

### 初始化仓库

```bash
git clone https://github.com/SJFCS/repo_template.git repo-foundry
cd repo-foundry
mise trust
mise run setup
```

`mise run setup` 会完成三件事：

1. 安装 `.mise.toml` 中的基础工具。
2. 切换到 `devops` 环境，安装 `.mise.devops.toml` 中的补充工具。
3. 执行 `lefthook install`，启用本地 Git 钩子。

首次使用时只需要这一步，不需要逐个手工安装 Node、czg、git-cliff 或 Lefthook。

### 多环境

公共工具放在 `.mise.toml`，环境补充放在 `.mise.<env>.toml`。当前仓库提供一个
`devops` 环境，包含 Node、Go、Python 和 Dive 等工具：

```bash
mise -E devops install
mise -E devops run <task>
```

已有配置会被叠加，而不是互相替换。环境选择、清理方式和排查方法见
[mise 多环境与工具安装](docs/mise.md)。

### 第一次提交

```bash
git add README.md
git commit
```

`git commit` 会进入 czg 交互流程；路径规则可以自动填入 type 和 scope，AI 摘要会在
可用时参与生成，commitlint 负责最终校验。需要直接提交时也可以绕过交互：

```bash
git commit -m "docs: 📝 update guide"
```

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

`scope` 可以省略；类型、emoji、scope 和路径规则的唯一事实来源是
[.report-foundry/commit/policy.cjs](.report-foundry/commit/policy.cjs)。

## AI 提交摘要

![AI-assisted commit and commit conventions](docs/assets/repo-foundry-ai-commit.svg)

AI 可以阅读暂存差异，建议 type、scope 和 subject；最终结果仍由仓库规则和 commitlint
约束。没有密钥、请求失败或不想使用 AI 时，提交流程会退回普通 czg 模式。

### 设置 czg 的 OpenAI 配置

下面的命令使用 OpenAI 的 ChatGPT API 作为例子。运行一次即可把参数写入本地的 czg
配置：

```bash
export OPENAI_API_KEY="sk-..."

czg \
  --api-key="$OPENAI_API_KEY" \
  --api-endpoint="https://api.openai.com/v1" \
  --api-model="gpt-4o-mini"
```

直接使用 czg 原生 AI 模式：

```bash
czg ai -N=3 -M="gpt-4o-mini"
```

本仓库的 `git commit` 使用自己的 AI 适配层生成提交上下文，再交给 czg 和 commitlint。
它读取 `CZ_OPENAI_API_KEY` 或 czg 的本地配置，因此上面的 OpenAI 配置可以直接复用。
完整的类型表、scope 表、环境变量和 Bitwarden 回退方式见
[AI 提交与规范](docs/ai-commit.md)。

## CHANGELOG 与发布

![repo-foundry release console](docs/assets/changelog-release-example.svg)

推荐使用可恢复的发布控制台：

| 场景         | 命令                                      |
| ------------ | ----------------------------------------- |
| 自动推断版本 | `lefthook run release`                    |
| 指定版本     | `lefthook run release v3.8.0`             |
| 跳过逐步确认 | `lefthook run release -- -y v3.8.0`       |
| 行内输出     | `lefthook run release -- --no-tui v3.8.0` |

发布脚本按 `Tag → Changelog → Version commit → Push → GitHub Release` 检查；
再次运行时只补全仍然缺失的步骤。

每次发布还会生成对应的版本统计卡：

![repo-foundry release statistics](docs/assets/churn-long-11.svg)

其他常用入口：

```bash
# 为所有历史版本生成 CHANGELOG
./.report-foundry/changelog/changelog-gen-all.sh

# 生成最新版本的统计 SVG
node .report-foundry/changelog/changelog-stats.mjs --latest
```

命令参数、示例 SVG、手动发布流程和故障恢复见
[CHANGELOG 与 GitHub Release](docs/changelog-release.md)。

## 文档

- [mise 多环境与工具安装](docs/mise.md)
- [AI 提交与规范](docs/ai-commit.md)
- [提交模块架构](.report-foundry/commit/README.md)
- [CHANGELOG 与 GitHub Release](docs/changelog-release.md)
- [git-cliff 配置说明](docs/cliff.md)
- [配置地图与项目架构](docs/architecture.md)
- [代码与文档格式化](docs/FORMATTING.md)
- [Lefthook 配置](docs/lefthook.md)
- [Agent 项目规则](AGENTS.md)

## 致谢

repo-foundry 的流程设计和日常使用依赖许多开源项目与公开规范。

### 灵感来源

- [Conventional Commits](https://www.conventionalcommits.org/)：提交类型与语义化版本的基础。
- [gitmoji](https://gitmoji.dev/)：用 emoji 表达提交意图。
- [Keep a Changelog](https://keepachangelog.com/)：面向读者的变更日志组织方式。
- [Commitizen](https://commitizen-tools.github.io/commitizen/) 与
  [cz-git](https://github.com/Zhengqbbb/cz-git)：交互式提交与规范化提示。
- [git-cliff](https://git-cliff.org/)：从 Git 历史生成 CHANGELOG 的模型。
- [Lefthook](https://github.com/evilmartians/lefthook) 与
  [mise](https://mise.jdx.dev/)：钩子编排和工具环境管理方式。
- [pre-commit](https://pre-commit.com/) 与 [prek](https://github.com/j178/prek)：本地检查清单。

### 直接使用

- 环境与钩子：mise、Lefthook、prek、Gitleaks、git-cliff、GitHub CLI。
- 提交链路：czg、cz-git、commitlint、Node.js。
- 格式化与检查：Biome、Prettier、markdownlint-cli2、zhfmt、Lychee、Taplo、Ruff、
  shfmt、ShellCheck、Terraform、goimports、kubeconform。

感谢这些项目的维护者和贡献者，让一套小型仓库也能拥有清晰、可验证的工程流程。
