<a name="top"></a>

<p align="center">
  <img src="docs/assets/repo-foundry-banner.svg" alt="repo-foundry — 启仓" width="100%">
</p>

<p align="center">
  <a href="#quick-start"><img src="https://img.shields.io/badge/GIT_NATIVE-22D3EE?style=for-the-badge&logo=git&logoColor=0B1220" alt="Git native"></a>
  <a href="#commit-contract"><img src="https://img.shields.io/badge/CONVENTIONAL_COMMITS-8B5CF6?style=for-the-badge" alt="Conventional Commits"></a>
  <a href="#workflow"><img src="https://img.shields.io/badge/CHANGELOG_AUTOMATED-34D399?style=for-the-badge" alt="Automated changelog"></a>
  <a href="#commands"><img src="https://img.shields.io/badge/MACOS_%2B_LINUX-94A3B8?style=for-the-badge&logo=linux&logoColor=white" alt="macOS and Linux"></a>
</p>

<h3 align="center">一个面向新仓库的工程化起点。</h3>

<p align="center">
  <strong>repo-foundry</strong>（中文名：<strong>启仓</strong>）把提交规范、变更日志、版本发布与
  GitHub Release 收进同一套可维护流程。<br>
  不再在每次初始化项目时，重新拼装一遍工程基础设施。
</p>

<p align="center">
  <a href="#why">为什么</a> ·
  <a href="#workflow">工作流</a> ·
  <a href="#quick-start">快速开始</a> ·
  <a href="#commands">命令</a> ·
  <a href="#configuration">配置</a> ·
  <a href="#docs">文档</a>
</p>

---

<a name="why"></a>
<h2 align="center">为什么是 repo-foundry？</h2>

<p align="center">
  <em>好仓库不是偶然形成的，而是默认流程的结果。</em>
</p>

`repo-foundry` 不是另一个脚手架，也不要求团队换掉现有技术栈。它只回答四个问题：

- **提交是否可读？** 用 Conventional Commits、`commitlint` 和 `czg` 统一提交语义。
- **历史是否可信？** 用 `git-cliff` 从真实提交生成按版本归档的 CHANGELOG。
- **发布是否可恢复？** 用 `release.sh` 检查 Tag、Changelog、提交、推送和 Release，中断后可以继续。
- **规则是否可维护？** 每类规则只放在一个明确入口，避免脚本、钩子和 CI 各维护一份。

> 默认路径正确，比依赖每个人记住所有步骤更可靠。

<a name="workflow"></a>
<h2 align="center">一张图画清工作流</h2>

<p align="center">
  <img src="docs/assets/repo-foundry-workflow.svg" alt="从提交到发布的 repo-foundry 工作流" width="100%">
</p>

<p align="center">
  <sub>Capture → Compose → Ship：从一次变更，到一条可追溯的发布记录。</sub>
</p>

<a name="commit-contract"></a>
<h3 align="center">01 · 把提交变成契约</h3>

提交钩子负责在本地完成第一道检查：

- `lefthook` 编排 `prepare-commit-msg` 与 `commit-msg`。
- `czg` 提供交互式提交界面，路径规则可自动填入 `type` 与 `scope`。
- `commitlint` 校验最终提交信息，阻止格式漂移。
- `gitleaks` 在支持的源码文件上执行密钥扫描；可在 `.lefthook.yaml` 中扩展范围。

推荐提交格式：

```text
<type>(<scope>): <subject>
```

例如：

```text
feat(api): add health endpoint
fix(ui): handle empty response
docs: refresh repository guide
```

<h3 align="center">02 · 让历史自动成文</h3>

`.cliff.toml` 定义分组、作者、Issue 链接和 Markdown 模板。历史 CHANGELOG 按版本保存在
`CHANGELOG/`，每个文件只覆盖相邻 Tag 之间的提交。

```bash
./.report-foundry/changelog/changelog-gen-all.sh
```

已存在的 CHANGELOG 会保留正文，只补齐对应版本的统计 SVG 和图卡。

每个版本的统计卡由 `CHANGELOG/assets/release-stats-template.svg` 渲染为独立的
`CHANGELOG/assets/stats/CHANGELOG-<version>.svg`。数据来自 `git-cliff --context`，
不需要手工修改图形：

```bash
node .report-foundry/changelog/changelog-stats.mjs --latest
```

<h3 align="center">03 · 用可恢复的流程发布</h3>

`release.sh` 默认打开纯 Bash 发布控制台，依次检查：

```text
Tag → Changelog → Version commit → Push → GitHub Release
```

如果中途中断，再次运行只会补全仍然缺失的步骤，不会要求从头开始。推送到远端的版本
Tag 会自动触发 `.github/workflows/release.yml`，生成 GitHub Release。

<a name="quick-start"></a>
<h2 align="center">快速开始</h2>

<h3 align="center">1. 准备工具</h3>

macOS 示例：

```bash
brew install lefthook prek gitleaks git-cliff gh node
npm install --global @commitlint/cli czg
```

确认命令可用：

```bash
for cmd in git lefthook prek gitleaks git-cliff gh node commitlint czg; do
  command -v "$cmd" >/dev/null || echo "missing: $cmd"
done
```

<h3 align="center">2. 创建仓库</h3>

将本仓库作为 GitHub Template 使用，或复制到新目录后重新初始化：

```bash
git clone https://github.com/your-name/your-repo.git repo-foundry
cd repo-foundry
lefthook install
```

<h3 align="center">3. 完成第一次提交</h3>

```bash
git add README.md
git commit -m "docs: add project README"
```

优先暂存明确的文件，不要用 `git add .` 把无关改动混进同一个提交。
之后的日常提交可直接运行 `git commit`，进入交互式提交流程。

<h3 align="center">4. 发布第一个版本</h3>

确认工作区干净并已推送当前分支，然后运行：

```bash
./.report-foundry/changelog/release.sh
```

也可以直接指定版本：

```bash
./.report-foundry/changelog/release.sh v3.6.0
```

<a name="commands"></a>
<h2 align="center">常用命令</h2>

| 命令                                                          | 作用                                                          |
| ------------------------------------------------------------- | ------------------------------------------------------------- |
| `mise run setup`                                              | 安装工具并初始化本地 Git 钩子                                 |
| `mise run verify`                                             | 运行测试、Hook 校验、ShellCheck、Markdown、链接和密钥扫描     |
| `mise run verify:quick`                                       | 运行适合 pre-push 的快速校验                                  |
| `./.report-foundry/changelog/release.sh`                      | 进入 Tag → CHANGELOG → Push → GitHub Release 的交互式发布流程 |
| `./.report-foundry/changelog/release.sh --no-tui`             | 使用行内输出，适合不支持全屏 TUI 的终端                       |
| `./.report-foundry/changelog/changelog-gen-all.sh`            | 为所有历史语义版本生成 CHANGELOG                              |
| `node .report-foundry/changelog/changelog-stats.mjs --latest` | 生成最新版本的统计 SVG                                        |
| `./.report-foundry/changelog/changelog-view.sh`               | 浏览 CHANGELOG 并创建版本 Tag                                 |
| `./.report-foundry/commit/issue-github-czg.sh`                | 选择 GitHub Issue 并生成 `closes` / `refs` 引用               |
| `node --test .report-foundry/commit/tests`                    | 运行提交规则、AI 解析与上下文适配测试                         |
| `LEFTHOOK_EXCLUDE=czg git commit`                             | 临时跳过交互式提交步骤，保留 `commitlint` 校验                |
| `CZG_NO_RULES=1 git commit`                                   | 临时关闭路径规则自动填充                                      |

<a name="configuration"></a>
<h2 align="center">配置地图</h2>

| 文件                                            | 职责                                                   |
| ----------------------------------------------- | ------------------------------------------------------ |
| `.report-foundry/commit/policy.cjs`             | 提交类型、emoji、Scope、Issue 前缀、路径规则与 AI 策略 |
| `.report-foundry/commit/resolver.cjs`           | 暂存路径匹配、scope 合并、冲突处理与默认值计算         |
| `.report-foundry/commit/workflow.cjs`           | 环境变量边界、AI 优先级、失败回退与统一提交上下文      |
| `.commitlintrc.cjs`                             | commitlint + cz-git 的薄适配入口                       |
| `.report-foundry/commit/prepare-commit-msg.sh`  | Lefthook 调用的 Bash 环境准备入口                      |
| `.report-foundry/commit/commit.cjs`             | 唯一的交互式提交入口                                   |
| `.lefthook.yaml`                                | 提交钩子的执行顺序、命令配置与内嵌 prek 检查清单       |
| `.biome.jsonc`、`.prettierrc.yaml` 等           | 根目录格式化工具配置                                   |
| `docs/FORMATTING.md`                            | 格式化流程、依赖安装与注意事项                         |
| `.gitleaks.toml`                                | 密钥扫描规则与白名单                                   |
| `.cliff.toml`                                   | CHANGELOG 分组、模板、Issue 链接和版本范围             |
| `.report-foundry/changelog/changelog-stats.mjs` | 从 git-cliff JSON 渲染版本统计 SVG                     |
| `CHANGELOG/assets/release-stats-template.svg`   | CHANGELOG 的版本统计 SVG 模板                          |
| `.report-foundry/verify.sh`                     | 本地、pre-push、CI 与 Agent 共用的校验入口             |
| `.github/workflows/ci.yml`                      | Push / Pull Request 的仓库校验                         |
| `.github/workflows/release.yml`                 | 版本 Tag 触发的 GitHub Release                         |
| `.report-foundry/changelog/release.sh`          | 发布状态检查、补全与 GitHub Release 创建               |

### AI 提交摘要（可选）

`.report-foundry/commit/commit.cjs` 会读取 `CZ_OPENAI_API_KEY`，根据暂存差异生成 type、scope 和 subject。
AI 返回结果先合并进统一提交上下文，再传给 czg；`.commitlintrc.cjs` 不再解析 AI
响应或重复判断路径规则。
当前 `.report-foundry/commit/prepare-commit-msg.sh` 从 Bitwarden 的 `deepseek-key` 注入该变量，
因此需要先完成 Bitwarden CLI 配置：

```bash
git commit
```

如果想把密钥改为普通环境变量，请调整 `.report-foundry/commit/prepare-commit-msg.sh`。不想使用 AI
或尚未配置模型密钥时，直接传入提交信息：

```bash
git commit -m "docs: update README"
```

此时 `czg` 会跳过，`commitlint` 仍会校验提交格式。AI 只负责加速描述，不改变
仓库中的规则来源。

<a name="structure"></a>
<h2 align="center">项目结构</h2>

```text
repo-foundry/
├── .agents/
│   ├── agents/
│   │   └── reviewer.md         # 只读审查契约
│   ├── skills/
│   │   ├── commit-pipeline/
│   │   ├── release-changelog/
│   │   └── repo-foundry-maintenance/
│   └── README.md               # Skill 与 Agent 资产说明
├── .github/
│   └── workflows/
│       ├── ci.yml              # Push / Pull Request 校验
│       └── release.yml         # Tag 触发的 GitHub Release
├── .report-foundry/
│   ├── changelog/
│   │   ├── changelog-gen-all.sh # 生成全部历史 CHANGELOG
│   │   ├── changelog-stats.mjs # 渲染版本统计 SVG
│   │   ├── changelog-view.sh   # 浏览 CHANGELOG 并创建 Tag
│   │   └── release.sh          # 可恢复的发布控制台
│   └── commit/
│       ├── README.md           # 提交模块架构与规则说明
│       ├── issue-github-czg.sh # 从 GitHub Issue 生成提交引用
│       ├── prepare-commit-msg.sh # Lefthook Bash 入口与等待动画
│       ├── commit.cjs          # 唯一提交入口
│       ├── policy.cjs          # 提交规则的唯一事实来源
│       ├── context.cjs         # staged files / diff
│       ├── resolver.cjs        # 路径规则与上下文解析
│       ├── message.cjs         # 提交消息格式化
│       ├── workflow.cjs        # AI、规则与用户覆盖的编排
│       └── ai/                 # AI 请求、Prompt 与响应解析
├── CHANGELOG/                  # 按版本归档的变更记录
│   └── assets/
│       ├── release-stats-template.svg # 统计卡 SVG 模板
│       └── stats/              # 每版独立的统计 SVG
├── docs/
│   ├── assets/                 # README 横幅与工作流 SVG
│   └── *.md                    # 工具配置与操作说明
├── vendor/
│   ├── README.md               # 第三方资产说明
│   └── skills/git-workflow/    # 已归档、不会自动加载的通用 Git skill
├── .gitleaks.toml
├── .cliff.toml
├── .commitlintrc.cjs           # commitlint / cz-git 适配入口
├── .biome.jsonc                # JS / TS / CSS / JSON / YAML
├── .prettierrc.yaml            # Markdown / MDX 排版
├── .markdownlint-cli2.yaml     # Markdown lint
├── .mise.toml                  # 工具版本与统一任务
├── .shellcheckrc               # Shell 静态检查
├── .taplo.toml                 # TOML
├── .ruff.toml                  # Python
├── AGENTS.md                   # Agent 的项目事实与红线
└── .lefthook.yaml
```

<a name="docs"></a>
<h2 align="center">延伸阅读</h2>

- [版本、Tag 与 GitHub Release](<docs/Tag 与 GitHub Release.md>)
- [git-cliff 配置与工作流](docs/cliff.md)
- [提交模块（czg + commitlint）](./.report-foundry/commit/README.md)
- [代码与文档格式化](docs/FORMATTING.md)
- [Lefthook 提交钩子](docs/lefthook.md)
- [AI 提交摘要](#ai-提交摘要可选)
- [Agent 项目规则](AGENTS.md)
- [Bitwarden CLI Touch ID](docs/bitwarden-cli-touchid.md)

<h2 align="center">设计原则</h2>

1. **单一事实来源**：同一规则只维护一次，钩子、脚本和 CI 引用同一份配置。
2. **护栏尽量前置**：能在提交阶段发现的问题，不留给发布阶段。
3. **流程可恢复**：发布不是一次性长事务；中断后应知道缺什么、能补什么。
4. **历史可读**：提交和 CHANGELOG 首先服务于未来维护者，而不仅是自动化工具。
5. **AI 是加速器**：可以使用，但不能成为理解项目历史的唯一入口。

---

<p align="center">
  <strong>repo-foundry · 启仓</strong><br>
  <sub>Build the repository right, from the first commit.</sub>
</p>

<p align="center">
  <a href="#top">回到顶部 ↑</a>
</p>

```bash
brew install gibo
brew install lefthook
brew install git-cliff
npm install -g czg @commitlint/cli
```

## ai

```bash
czg \
--api-key="$BEANCOUNT_AI_API_KEY" \
--api-endpoint="<https://api.deepseek.com>" \
--api-model="deepseek-chat"

czg \
--api-endpoint="<https://api.deepseek.com>" \
--api-model="deepseek-chat"

CZ_OPENAI_API_KEY="$(bw-field deepseek-key key)" cz
```

czg break - 启动重大变更模式，在头部添加 ! 标识
