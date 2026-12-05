# CHANGELOG 与 GitHub Release

repo-foundry 把版本发布拆成五个可以分别检查的步骤：

```text
Tag → Changelog → Version commit → Push → GitHub Release
```

每一步都先检查现状，再决定是否执行。中途暂停、网络失败或人工退出后，重新运行脚本即可
继续补全，不需要从第一步重来。

![Release console example](assets/changelog-release-example.svg)

## 推荐入口

```bash
# 通过 Lefthook 进入全屏发布控制台，自动推断版本
lefthook run release

# 指定版本
lefthook run release v3.8.0

# 指定版本并连续执行剩余步骤
lefthook run release -- --auto v3.8.0

# 不使用全屏 TUI，适合远程终端、日志或无交互环境
lefthook run release -- --no-tui v3.8.0

# 包装器未把 stdin 接到终端时，强制从 /dev/tty 接管输入
lefthook run release -- --interactive v3.8.0

# 强制全屏；没有可用交互终端时直接失败，不静默降级
lefthook run release -- --force-tui v3.8.0

# 直接调用脚本也可以
./.report-foundry/changelog/release.sh
./.report-foundry/changelog/release.sh v3.8.0
./.report-foundry/changelog/release.sh --help
```

`lefthook run release` 使用 `interactive: true`，因此全屏 TUI 的输入和终端输出保持正常。
版本号是普通位置参数，可以直接放在 `release` 后面；`--no-tui`、`-y` 等选项会被 Lefthook
当作自身参数解析，所以必须放在 `--` 之后。

`--interactive` 只适用于仍有控制终端的环境，例如编辑器任务或包装脚本。`--tui` 在无法
交互时警告并回退到行内输出；`--force-tui` 则要求 stdin 和 stderr 都是交互式终端，否则
直接失败。CI、SSH 命令执行器或没有 `/dev/tty` 的沙箱无法凭空创建交互终端，此时应使用
`--non-interactive`，或先在本地终端补全发布步骤。

运行前确认：

```bash
git status --short --branch
git remote -v
gh auth status
```

如果准备创建 GitHub Release，需要先登录 GitHub CLI：

```bash
gh auth login
```

## 发布脚本的行为

| 当前状态               | 脚本动作                             |
| ---------------------- | ------------------------------------ |
| 没有本地或远端 Tag     | 创建 annotated Tag，并询问是否推送   |
| 本地有 Tag、远端没有   | 只补推 Tag                           |
| CHANGELOG 不存在       | 生成对应版本的 Markdown 和统计 SVG   |
| CHANGELOG 存在但未提交 | 生成版本提交并推送                   |
| 分支有未推送提交       | 推送当前分支                         |
| GitHub Release 不存在  | 创建 Release，优先使用对应 CHANGELOG |
| 全部就绪               | 直接结束，不重复创建                 |

发布控制台按从上到下分为当前步骤、任务、Git、日志和底部操作区。版本号输入和确认提示
只出现在底部独立区域；日志区只保留外部命令输出，不混入步骤说明或成功提示。

交互控制：

| 输入     | 作用                               |
| -------- | ---------------------------------- |
| `Enter`  | 执行当前步骤                       |
| `s`      | 跳过当前步骤并暂停                 |
| `a`      | 连续执行当前及后续步骤             |
| `q`      | 退出本次发布，保留已完成步骤       |
| `Ctrl-C` | 中断；下次运行继续检测未完成的任务 |

`--yes` 仍作为兼容别名保留，`--auto` 是推荐写法；它们只影响 CLI 自动确认，不会把 TUI
的 `y` 重新加回来。非交互环境下只执行能安全完成的本地动作，不会擅自发布远端内容。

## 版本号如何确定

未传入版本时，脚本通过 git-cliff 根据 Conventional Commits 推断下一个版本：

| 提交内容                         | 默认递增 |
| -------------------------------- | -------- |
| `BREAKING CHANGE` 或类型后的 `!` | MAJOR    |
| `feat`                           | MINOR    |
| `fix`、`perf` 或维护类提交       | PATCH    |

查看工具推断结果：

```bash
git cliff --bumped-version
```

不要在脚本或文档中手写固定版本。版本应由当前历史计算，或由发布者明确输入。

## 其他 CHANGELOG 命令

### 生成全部历史版本

```bash
./.report-foundry/changelog/changelog-gen-all.sh
```

可用参数：

| 参数         | 作用                                         |
| ------------ | -------------------------------------------- |
| `--force`    | 覆盖已存在的 CHANGELOG 正文                  |
| `--offline`  | 不访问 GitHub，不要求 `gh` 或 `GITHUB_TOKEN` |
| `--all-tags` | 包含 `-rc.1` 等预发布后缀                    |
| `--any-tags` | 收集任意 Tag，不做语义版本过滤               |

默认会保留已有 CHANGELOG 的正文，只补齐统计 SVG 和统计卡。

### 生成版本统计 SVG

```bash
# 最新版本
node .report-foundry/changelog/changelog-stats.mjs --latest

# 指定版本和提交范围
node .report-foundry/changelog/changelog-stats.mjs \
  --tag v3.8.0 \
  --range v3.7.3..v3.8.0
```

输出位置：

```text
CHANGELOG/assets/stats/CHANGELOG-<version>.svg
```

### 浏览 CHANGELOG 并创建本地 Tag

```bash
./.report-foundry/changelog/changelog-view.sh
```

这个入口适合先检查已有文件，再手工创建本地 Tag；它不会自动推送或创建 GitHub Release。

统计卡包含提交数、贡献者、Issue 引用、破坏性变更、提交类型分布和代码增删量。数据来自
git-cliff 上下文，不需要手工绘制。

## 手动发布

需要逐步操作时，可以按下面的流程执行：

```bash
# 1. 计算版本号
NEXT_VERSION=$(GITHUB_TOKEN="$(gh auth token)" git cliff --bumped-version)

# 2. 生成 CHANGELOG
CHANGELOG_MD="$(pwd)/CHANGELOG/CHANGELOG-${NEXT_VERSION#v}.md"
mkdir -p "$(dirname "$CHANGELOG_MD")"
GITHUB_TOKEN="$(gh auth token)" \
git cliff --unreleased --tag "$NEXT_VERSION" --output "$CHANGELOG_MD"

# 3. 生成统计 SVG
node .report-foundry/changelog/changelog-stats.mjs \
  --tag "$NEXT_VERSION" \
  --range "$(git describe --tags --abbrev=0 HEAD)..HEAD"

# 4. 提交版本文件并创建 annotated Tag
git add "$CHANGELOG_MD" "CHANGELOG/assets/stats/CHANGELOG-${NEXT_VERSION#v}.svg"
git commit -m "chore(version): bump to $NEXT_VERSION"
git tag -a "$NEXT_VERSION" -m "$NEXT_VERSION"

# 5. 推送提交和 Tag
git push origin main --follow-tags
```

创建 GitHub Release：

```bash
gh release create "$NEXT_VERSION" \
  --verify-tag \
  --title "$NEXT_VERSION" \
  --notes-file "$CHANGELOG_MD"
```

说明：

- `--output` 会保留 header、body 和 footer；`--prepend` 会移除 footer，不适合生成带完整链接的
  release notes。
- 版本 Tag 推荐使用 `vX.Y.Z`。
- 发布提交使用 `chore(version):`，`.cliff.toml` 会跳过这类提交，避免进入下一版 CHANGELOG。
- 历史 CHANGELOG 不应手工修改；需要修复时先确认生成范围和模板。

## 中断后如何恢复

| 缺失项               | 恢复方式                                             |
| -------------------- | ---------------------------------------------------- |
| 本地 Tag             | 重新运行 `release.sh`，选择创建 Tag                  |
| 远端 Tag             | 只补推指定 Tag，不要重建本地 Tag                     |
| CHANGELOG 或统计 SVG | 重新运行发布脚本，或使用 `changelog-gen-all.sh` 补齐 |
| 版本提交             | 检查工作区后让发布脚本提交，不要手工改写历史         |
| 分支推送             | 只推送当前分支，确认远端分支名                       |
| GitHub Release       | 重新执行 Release 步骤，不要重复创建 Tag              |

对已经推送的历史不要使用裸 `git push --force`；确实需要重写时使用
`--force-with-lease`，并先确认影响范围。

## 模块结构

`release.sh` 只负责定位目录并加载模块，业务逻辑集中在 `release/flow.sh`：

```text
.report-foundry/changelog/
├── release.sh
└── release/
    ├── main.sh
    ├── flow.sh
    └── ui/
        ├── core.sh
        ├── tasks.sh
        └── screen.sh
```

`ui/tasks.sh` 提供 `task_define`、`task_start`、`task_progress`、`task_done`、`task_stop`、
`task_skip` 和 `task_fail`；`ui/screen.sh` 负责把这些状态渲染成顶部任务窗格。Git 信息通过
独立的 `git_view_set` 更新，不与任务状态共用变量。

## FAQ

### 为什么自动推断成 `0.1.0`

仓库没有任何 Tag 时，git-cliff 无法计算增量，会返回 `0.1.0`。第一个 Tag 之前的所有历史都会
进入这个版本。之后的新提交会进入 `unreleased` 或下一个版本。

### 为什么 CHANGELOG 中出现 `unreleased`

版本边界来自 Git Tag。没有 Tag，或 Tag 之后还有提交，就会产生 `unreleased` 区域。

```bash
git tag
git describe --tags --always
```

### 为什么某些提交没有进入 CHANGELOG

`.cliff.toml` 启用了：

```toml
conventional_commits = true
filter_unconventional = true
```

不符合 Conventional Commits 的提交会被过滤。发布前先用
`git cliff --config .cliff.toml` 检查渲染结果。

### 为什么作者显示姓名而不是 GitHub 用户名

git-cliff 只有在拿到远端作者信息时才能解析 GitHub 用户名。本地未推送的提交通常回退到
`commit.author.name`。先推送提交，再生成 CHANGELOG；如果仍然没有用户名，检查作者邮箱是否
绑定 GitHub 账号，以及 API Token 是否可用。

更多 git-cliff 模板和离线命令见 [git-cliff 配置说明](cliff.md)。
