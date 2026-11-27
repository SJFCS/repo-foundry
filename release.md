# 版本、Tag 与 GitHub Release 操作指南

- 相关脚本：`tool/tag-gh-release.sh`、`tool/changelog-split.sh`

## 发布一个新版本

在仓库根目录执行：

```bash
./tool/tag-gh-release.sh
```

脚本会先显示当前版本，并把推荐的下一个版本预填在 `版本:` 输入行中：

```text
当前版本: 0.3.1
版本: 0.4.0
```

- 直接回车使用预填的推荐版本；
- 也可以输入其他版本，例如 `v1.14.0`；
- 支持 `vX.Y.Z` 和 `X.Y.Z`，保存时会去掉 `v` 前缀。
- 版本号必须是三段式语义化版本；例如 `1.14` 需要写成 `1.14.0`。

随后脚本生成 `CHANGELOG/CHANGELOG-<版本>.md`，例如
`CHANGELOG/CHANGELOG-1.14.0.md`，并询问是否创建 tag、是否发布 GitHub Release。

如果同名文件已经存在，脚本会先询问是否覆盖；默认不覆盖。

## Changelog 可选字段

`cliff.toml` 支持以下环境变量：

| 字段 | 默认值 | 说明 |
| --- | --- | --- |
| `CHANGELOG_REPO` | 自动读取 git remote | 覆盖仓库地址；remote 不可用时必须设置，否则生成失败 |
| `CHANGELOG_SHOW_AUTHORS` | `true` | 是否在每条变更后显示提交作者；设为 `false`、`0`、`no` 或 `off` 可关闭 |

`cliff.toml` 通过 git-cliff 的 `remote.github.owner` / `remote.github.repo`
读取当前仓库的 GitHub remote。`tool/tag-gh-release.sh`、
`tool/changelog-split.sh` 和 `tool/cliff-preview-default-template.sh`
还会从 `origin` 自动补全 `CHANGELOG_REPO`，也可以显式覆盖：

```bash
CHANGELOG_REPO=https://github.com/your-name/your-repo \
CHANGELOG_SHOW_AUTHORS=false \
./tool/changelog-split.sh
```

`BREAKING CHANGE:` footer 仍用于版本升级和红色 `BREAKING` 徽标，不额外展开 footer 内容。

也可以直接传入版本，跳过交互输入：

```bash
./tool/tag-gh-release.sh v1.14.0
```

## 手动发布

```bash
# 1. 计算版本号；
NEXT_VERSION=$(git cliff --bumped-version)

# 2. 生成 CHANGELOG/CHANGELOG-<版本>.md
CHANGELOG_MD="$(pwd)/CHANGELOG/CHANGELOG-${NEXT_VERSION#v}.md"
mkdir -p "$(dirname "$CHANGELOG_MD")"
[ -f "$CHANGELOG_MD" ] || : > "$CHANGELOG_MD"
git cliff --unreleased --tag "$NEXT_VERSION" --prepend "$CHANGELOG_MD"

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

- `--prepend` 要求目标文件已存在，所以先用 `[ -f ... ] || : > ...` 创建空文件。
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
- git-cliff 只负责生成 Markdown，不会自己发布 Release。
- 这个 workflow 只创建 GitHub Release，不会自动把 `CHANGELOG.md` 提交回仓库。

## FAQ

### 为什么自动推断是 `+0.1`（例如 `0.1.0`）而不是 `0.0.1`

`git cliff --bumped-version` 的规则：

- 有 tag 时按 Conventional Commits 递增：`feat` 增加次版本（`0.2.0` → `0.3.0`），
  `fix`/`perf` 增加修订版本（`0.2.0` → `0.2.1`），`BREAKING CHANGE` 增加主版本。
- 完全没有 tag 时，git-cliff 2.14.2 会固定返回 `0.1.0`，并打印
  `No releases found, using 0.1.0 as the next version`。

因此“总是 +0.1”通常是因为仓库还没有任何 tag。`tool/tag-gh-release.sh` 在没有 tag 时
把推荐版本改为 `0.0.1`；如果只想发修订版本，也可以在提示中直接输入 `0.2.1`。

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
