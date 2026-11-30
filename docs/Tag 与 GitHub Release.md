# 版本、Tag 与 GitHub Release 操作指南

## 发布一个新版本

在仓库根目录执行：

```bash
# 创建 tag，按需生成 changelog 并发布 GitHub Release
./tools/tag-create.sh

# 指定范围，或查看全部历史
./tool/changelog-contributors.sh --range v0.3.1..HEAD
./tool/changelog-contributors.sh --all

```

交互式终端默认打开纯 Bash 全屏界面。界面使用备用屏幕，不依赖 Python、Rust
或 TUI 框架；`git`、`gh`、`git-cliff` 输出会收集到日志区，不会冲乱布局。
本地版本推断、`git ls-remote` 和 `gh release view` 执行期间都会显示转圈动画、
当前步骤和具体请求。转圈位于当前任务行最左侧的圆圈位置，标题保持静态；该步骤
完成后，转圈会恢复为 `✓`、`○` 或 `·` 状态标记：

```text
╭─ Release Console ───────────────────────────────────────────╮
│  remote · main · HEAD 97dc5f0                               │
│  Version v2.2.0                                             │
│                                                             │
│  1  ⠋ Tag        v2.2.0 @ 97dc5f0                  待推送   │
│  2  ○ Changelog  CHANGELOG/CHANGELOG-2.2.0.md      待生成   │
│  3  ○ Commit     chore(version): bump to v2.2.0    待提交   │
│  4  ✓ Push       main → origin/main                已同步   │
│  5  ○ Release    GitHub Release v2.2.0             待创建   │
╰─────────────────────────────────────────────────────────────╯

▶ 当前步骤：git push origin v2.2.0
┌─ 执行日志 ──────────────────────────────────────────────────┐
│  ▶ Tag · 创建并推送 annotated Tag v2.2.0                    │
│  目标提交: 97dc5f0                                          │
│  $ git tag -a v2.2.0 -m "Release v2.2.0"                    │
│  ✓ 已创建 Tag: v2.2.0                                       │
│  推送 Tag v2.2.0...                                         │
│  $ git push origin v2.2.0                                   │
└─────────────────────────────────────────────────────────────┘
[Ctrl-C] 中断
```

版本确认后，清单会显示具体 Tag、changelog 文件名、提交信息、推送目标和 Release
名称；状态随执行实时更新。脚本自身消息使用粗体、绿色、黄色和红色；外部命令输出
使用暗色，命令本身带有 `$` 前缀，便于区分日志来源。日志中的 ANSI 颜色和光标控制
码会被清除，不会再污染边框。终端尺寸变化后下次重绘会重新读取行列数。

交互模式会检查并展示五个步骤：

1. annotated Tag 是否存在并已推送；
2. `CHANGELOG/CHANGELOG-<版本>.md` 是否已生成；
3. `chore(version): bump to <版本>` 是否已提交；
4. 当前分支是否已推送到远端；
5. 对应的 GitHub Release 是否存在。

如果最新版本还有缺失项，脚本会优先补全当前版本，而不是继续推断下一个版本。
每发现一个缺失项就询问一次；回答 `y` 后执行当前步骤并重新检查，适合逐项确认。
回答 `n` 会停止本次补全，下次运行仍会重新检测该缺失项；回答 `a` 后会进入
“全部执行中”状态，持续显示转圈和当前步骤，直到所有缺失项都成功完成。
按 `Ctrl-C` 或 `n` 都会恢复终端并退出，下次运行继续检测缺失项；`q` 直接退出。

候选版本由
`git cliff --bumped-version --use-branch-tags` 根据 Conventional Commits
计算。调用 `git-cliff` 时会优先复用已有的 `GITHUB_TOKEN`，否则通过
`gh auth token` 获取。

- 直接回车使用预填的推荐版本；
- 也可以输入其他版本，例如 `v1.14.0`；
- 支持 `vX.Y.Z` 和 `X.Y.Z`，也支持预发布版本和构建元数据。
- 版本号必须是三段式语义化版本；例如 `1.14` 需要写成 `1.14.0`。
- 如果当前版本已完整指向 `HEAD`，或 `git-cliff` 推断结果与当前版本相同，脚本会
  直接提示没有新的可发布提交并退出。
- 显式传入已有版本时，脚本会检查并补全该版本缺失的 Tag、changelog 或 Release。

首次创建新版本时，确认顺序为：

1. 确认创建并推送 annotated tag，默认 `Y`（回车或 `y` 执行）；
2. 询问是否生成 `CHANGELOG/CHANGELOG-<版本>.md`，提交并推送，默认 `Y`；
3. 询问是否创建 GitHub Release，默认 `Y`。

某一步失败或按 `Ctrl-C` 中断后，直接再次运行脚本即可。脚本会根据实际状态跳过
已经完成的步骤，只询问仍缺失的 Tag、changelog 或 Release。若只中断在 changelog
生成之后、提交之前，脚本也允许恢复这个唯一的未提交 changelog 文件。
全部完成后会再次显示状态清单，并输出本次执行耗时。

changelog 的提交直接使用 `git commit -m "chore(version): bump to <版本>"`；
lefthook 在 `prepare-commit-msg` 收到 `message` 来源时直接跳过 czg。
tag 在运行脚本时指向当前 HEAD；changelog 随后单独提交并推送。生成 changelog
时使用 `git cliff --latest` 读取刚创建的 tag，因此先打 tag 不会丢失本版内容。
该 changelog 提交不在 tag 指向的提交内，但会用于 GitHub Release notes。
`tools/tag-create.sh` 不查询 GitHub 贡献者，也不会修改 `contributors.list`；
需要 New Contributors 时使用独立脚本 `tool/changelog-contributors.sh`。

设置 `NO_COLOR` 会禁用颜色。stdin 或 stderr 不是终端、或设置 `NO_TUI` 时，
脚本自动回退到原有的行内输出；也可以用 `--no-tui` 明确指定。非交互环境只创建
本地 Tag，不检查或补全后续步骤。

```bash
# 查看交互按键说明
./tools/tag-create.sh --help

# 强制全屏界面，或保留行内输出
./tools/tag-create.sh --tui
./tools/tag-create.sh --no-tui
```

## 提交作者与 GitHub 账号

Git 提交本身只保存 `author.name` 和 `author.email`，不包含 GitHub 账号。
`cliff.toml` 的作者模板会读取 `commit.remote.username`，因此 git-cliff 会请求
GitHub API，按提交 SHA 匹配仓库提交并读取 `author.login`：

```bash
GITHUB_TOKEN="$(gh auth token)" \
git cliff --config ./cliff.toml | bat -l md
```


## 手动发布

```bash
# 1. 计算版本号；
NEXT_VERSION=$(GITHUB_TOKEN="$(gh auth token)" git cliff --bumped-version)

# 2. 生成 CHANGELOG/CHANGELOG-<版本>.md
CHANGELOG_MD="$(pwd)/CHANGELOG/CHANGELOG-${NEXT_VERSION#v}.md"
mkdir -p "$(dirname "$CHANGELOG_MD")"
GITHUB_TOKEN="$(gh auth token)" \
git cliff --unreleased --tag "$NEXT_VERSION" --output "$CHANGELOG_MD"

# 3. 提交 changelog，并给这个提交打 tag
git add "$CHANGELOG_MD"
git commit -m "chore(version): $NEXT_VERSION"
git tag -a "$NEXT_VERSION" -m "$NEXT_VERSION"

# 4. 推送提交和 tag
git push origin main --follow-tags
```

## 手动创建 GitHub Release

```bash
# 只 push tag 不会创建 GitHub Release 页面，需要额外调用 GitHub API 可使用 `gh`。

gh auth login

gh release create "$NEXT_VERSION" \
  --title "$NEXT_VERSION" \
  --notes-file "$CHANGELOG_MD"
```

说明：

- `--output` 会保留 header、body 和 footer；git-cliff 的 `--prepend` 会主动移除
  footer，不适合用来生成带新贡献者区的单版本 release notes。
- 直接手动运行 `git cliff` 不会查询贡献者；需要新贡献者区时，用
  `CHANGELOG_NEW_CONTRIBUTORS="$(./tool/changelog-contributors.sh --range <范围>)"`
  注入，或使用 `--output` 保留 footer。
- tag 必须是语义化版本，推荐 `vX.Y.Z`。
- 发版提交用 `chore(version):`；`cliff.toml` 会跳过这类提交，不会进入下一版 changelog。

## 按版本拆分 Changelog

脚本位置：`tool/changelog-split.sh`

```bash
./tool/changelog-split.sh
```

默认输出到项目根目录的 `CHANGELOG/`：

```text
CHANGELOG/
├── CHANGELOG-unreleased.md
├── CHANGELOG-0.1.0.md
└── CHANGELOG-0.2.0.md
```

- 仓库没有 tag 时只会生成 `CHANGELOG/CHANGELOG-unreleased.md`。
- 文件名会去掉 `v` 前缀：tag `v0.1.0` 对应 `CHANGELOG/CHANGELOG-0.1.0.md`。
- 也可以指定输出目录：

```bash
./tool/changelog-split.sh /tmp/CHANGELOG
```

## 自动创建 GitHub Release

新建 `.github/workflows/release.yml`：

```yaml
name: Release

on:
  push:
    tags:
      - "v*"

permissions:
  contents: write

jobs:
  release:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v6
        with:
          fetch-depth: 0

      - name: Generate release notes
        uses: orhun/git-cliff-action@v4
        with:
          config: cliff.toml
          args: --latest --strip all
        env:
          OUTPUT: CHANGELOG.md
          CHANGELOG_REPO: https://github.com/${{ github.repository }}
          GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}

      - name: Create GitHub Release
        uses: softprops/action-gh-release@v3
        with:
          tag_name: ${{ github.ref_name }}
          body_path: CHANGELOG.md
        env:
          GITHUB_TOKEN: ${{ secrets.GITHUB_TOKEN }}
```

配置一次后，以后只需要：

```bash
git tag -a v0.2.0 -m v0.2.0
git push origin v0.2.0
```

推送 tag 后，Actions 会自动生成 Release 正文并创建 GitHub Release。

注意：

- `fetch-depth: 0` 必须保留，否则 Actions 拿不到完整 tag 历史。
- `permissions.contents: write` 必须保留，否则无法创建 Release。
- 示例里的 `--strip all` 会移除 footer。若要在 Actions 的 Release notes
  展示新贡献者，需要先注入 `CHANGELOG_NEW_CONTRIBUTORS`，并改成
  `--strip header`（保留 footer）。
- git-cliff 只负责生成 Markdown，不会自己发布 Release。
- 这个 workflow 只创建 GitHub Release，不会自动把 `CHANGELOG.md` 提交回仓库。

## FAQ

### 为什么自动推断是 `+0.1`（例如 `0.1.0`）而不是 `0.0.1`

`git cliff --bumped-version` 的规则：

- 有 tag 时按 Conventional Commits 递增：`feat` 增加次版本（`0.2.0` → `0.3.0`），
  `fix`/`perf` 增加修订版本（`0.2.0` → `0.2.1`），`BREAKING CHANGE` 增加主版本。
- 完全没有 tag 时，git-cliff 2.14.2 会固定返回 `0.1.0`，并打印
  `No releases found, using 0.1.0 as the next version`。

因此“总是 +0.1”通常是因为仓库还没有任何 tag。`tools/tag-create.sh` 直接采用
`git cliff --bumped-version --use-branch-tags` 的结果；没有 tag 时推荐 `0.1.0`。
如果只想发修订版本，也可以在提示中直接输入 `0.2.1`。

### 为什么 `git cliff` 后文档内是 `[unreleased]`

git-cliff 的版本边界来自 Git tag。当前仓库没有任何 tag 时所有提交都被归入 `unreleased`。查看 tag :

```bash
git tag 
# 0
```

- 打第一个 tag：此前全部历史都会进入这个版本。
- tag 之后的新提交：重新进入 `unreleased`。
- tag 指向 HEAD：`unreleased` 会为空。

想让旧历史拆成多个版本，需要给历史提交补 tag。

### 为什么 changelog 少了某些提交

`cliff.toml` 里开了：

```toml
conventional_commits = true
filter_unconventional = true
```

不符合 Conventional Commits 的提交会被过滤掉。
