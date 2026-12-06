# CHANGELOG 与 GitHub Release

![Release console example](assets/changelog-release-example.svg)

## 自动发布

```bash
# 通过 Lefthook 进入全屏发布控制台，自动推断版本
lefthook run release

# 指定版本
lefthook run release v3.8.0
```

### 发布脚本的行为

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
./.report-foundry/changelog/changelog-gen.sh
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
