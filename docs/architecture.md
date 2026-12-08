# 配置地图与项目架构

这份文档集中说明 repo-foundry 的配置入口、钩子阶段、模块边界和目录结构。同一类规则应只
维护在一个位置，其他脚本和文档引用该位置。

## 配置地图

| 关注点                  | 唯一入口                                                  | 说明                                                            |
| ----------------------- | --------------------------------------------------------- | --------------------------------------------------------------- |
| 工具版本与任务          | `.mise.toml`、`.mise.devops.toml`                         | 基础工具、devops 环境补充工具和 `setup` 任务                    |
| Git 钩子阶段            | `.lefthook.yaml`                                          | `pre-commit`、`prepare-commit-msg`、`commit-msg`                |
| 提交类型、emoji、scope  | `.report-foundry/commit/policy.cjs`                       | 类型列表、默认 scope、路径规则和 AI 限制                        |
| 暂存文件与路径解析      | `.report-foundry/commit/core/context.cjs`、`resolver.cjs` | 读取 staged diff、路径匹配和 scope 合并                         |
| AI 与人工覆盖编排       | `.report-foundry/commit/core/workflow.cjs`                | 环境变量、优先级和失败回退                                      |
| AI 请求与响应           | `.report-foundry/commit/ai/`                              | Prompt、HTTP 客户端和返回解析                                   |
| 交互式提交入口          | `.report-foundry/commit/cli/commit.cjs`                   | 启动 AI，再把上下文交给 czg                                     |
| commitlint 与 czg 适配  | `.commitlintrc.cjs`、`.report-foundry/commit/adapters/`   | 把统一策略转换为工具配置                                        |
| 密钥扫描                | `.gitleaks.toml`                                          | Gitleaks 规则与白名单                                           |
| CHANGELOG 生成          | `.cliff.toml`                                             | 分组、模板、作者、Issue 链接和版本范围                          |
| 版本统计 SVG            | `.report-foundry/changelog/changelog-stats.mjs`           | 从 git-cliff 上下文渲染统计卡                                   |
| 发布流程                | `.report-foundry/changelog/release.sh`                    | 薄入口；业务逻辑位于 `release/flow.sh`                          |
| 历史 CHANGELOG 批量生成 | `.report-foundry/changelog/changelog-gen.sh`              | 按 Tag 区间生成或补齐统计                                       |
| GitHub Release 自动化   | `.github/workflows/release.yml`                           | Tag 触发的远端发布                                              |
| 格式化与 lint           | 根目录点文件                                              | Biome、Prettier、markdownlint、Vale、Taplo、Ruff、ShellCheck 等 |
| Agent 资产              | `.agents/skills/`、`.agents/agents/`                      | 仓库级操作流程和审查契约                                        |

## Git 钩子阶段

Lefthook 按 Git 生命周期执行三个关键阶段：

| 阶段                 | 执行内容                                                       | 失败后果                                 |
| -------------------- | -------------------------------------------------------------- | ---------------------------------------- |
| `pre-commit`         | Prek 内置安全检查、按文件类型格式化与 lint、最终 Gitleaks 扫描 | 阻止创建提交，修复或暂存格式化结果后重试 |
| `prepare-commit-msg` | 读取凭据、AI 生成摘要、czg 交互、写入提交消息文件              | 阻止进入 `commit-msg` 校验               |
| `commit-msg`         | commitlint 校验最终消息格式                                    | 阻止提交，需重新编辑消息                 |

`pre-commit` 内部顺序：

1. `prek-builtin`：大文件、shebang、大小写冲突、合并冲突和符号链接等检查。
2. `formatters`：不同文件类型并行，同一类型内部按依赖顺序执行。
3. `gitleaks`：扫描最终暂存区，避免密钥进入历史。

## 提交模块分层

| 层           | 位置                                                               | 职责                                        |
| ------------ | ------------------------------------------------------------------ | ------------------------------------------- |
| Policy       | `policy.cjs`                                                       | 规则事实来源，不读取环境变量，不访问网络    |
| Core         | `core/context.cjs`、`core/resolver.cjs`                            | 暂存文件、diff、路径匹配、type/scope 状态机 |
| Workflow     | `core/workflow.cjs`                                                | AI、规则和用户覆盖的优先级，以及失败回退    |
| AI           | `ai/prompt.cjs`、`ai/client.cjs`、`ai/parser.cjs`                  | Prompt、OpenAI 兼容请求、返回校验           |
| Adapter      | `.commitlintrc.cjs`、`adapters/commitlint.cjs`、`adapters/czg.cjs` | 连接 czg 和 commitlint                      |
| Presentation | `core/message.cjs`、`cli/spinner.cjs`                              | 消息组合与终端状态                          |
| Entry        | `cli/commit.cjs`、`cli/prepare-commit-msg.sh`                      | 交互入口和 Git 钩子衔接                     |
| Credential   | `cli/bitwarden.sh`                                                 | 可选 Bitwarden 凭据适配器                   |
| Helper       | `cli/issue-github-czg.sh`                                          | 选择 GitHub Issue 并构造 `CZG_ISSUES`       |

统一上下文先由规则解析，再由 AI 补充，最后交给 czg 确认。commitlint 只消费最终消息，
不依赖网络或模型响应。

## CHANGELOG 与发布

| 组件                  | 输入                                     | 输出                                             |
| --------------------- | ---------------------------------------- | ------------------------------------------------ |
| `.cliff.toml`         | Git 历史、Tag、Issue 链接、作者信息      | Markdown 变更日志正文                            |
| `changelog-stats.mjs` | git-cliff 上下文和版本范围               | `CHANGELOG/assets/stats/CHANGELOG-<version>.svg` |
| `changelog-gen.sh`    | 仓库中的语义版本 Tag                     | 每个版本独立的 CHANGELOG 和统计 SVG              |
| `release.sh`          | 版本号、当前分支、远端和 GitHub 登录状态 | 加载模块并启动发布控制台                         |
| `release/flow.sh`     | 发布状态与版本上下文                     | Tag、CHANGELOG、版本提交、推送和 GitHub Release  |

发布脚本是可恢复的：每次运行都会重新检查状态，只执行仍然缺失的步骤。命令示例和故障恢复见
[CHANGELOG 与 GitHub Release](changelog-release.md)。

## 目录结构

```text
repo-foundry/
├── .agents/
│   ├── agents/
│   │   └── reviewer.toml
│   └── skills/
│       ├── commit-pipeline/
│       ├── release-changelog/
│       └── repo-foundry-maintenance/
├── .github/
│   └── workflows/
│       └── release.yml
├── .report-foundry/
│   ├── changelog/
│   │   ├── changelog-gen.sh
│   │   ├── changelog-stats.mjs
│   │   ├── release.sh
│   │   └── release/
│   │       ├── main.sh
│   │       ├── flow.sh
│   │       └── ui/
│   │           ├── core.sh
│   │           ├── screen.sh
│   │           └── tasks.sh
│   └── commit/
│       ├── README.md
│       ├── policy.cjs
│       ├── ai/
│       ├── adapters/
│       ├── cli/
│       ├── core/
│       └── tests/
├── CHANGELOG/
│   └── assets/
│       ├── release-stats-template.svg
│       └── stats/
├── docs/
│   ├── assets/
│   ├── ai-commit.md
│   ├── architecture.md
│   ├── changelog-release.md
│   ├── mise.md
│   └── ...
├── .cliff.toml
├── .commitlintrc.cjs
├── .lefthook.yaml
├── .mise.toml
├── .mise.devops.toml
├── .vale.ini
├── AGENTS.md
└── README.md
```

## 设计原则

1. **单一事实来源**：同一规则只维护一次，钩子、脚本和文档引用同一份配置。
2. **护栏前置**：能在提交阶段发现的问题，不留给发布阶段。
3. **流程可恢复**：中断后应能知道缺什么，并只补全缺失步骤。
4. **历史可读**：提交和 CHANGELOG 首先服务于未来维护者。
5. **AI 可替换**：AI 是加速器，不是提交、校验或发布的必要条件。
