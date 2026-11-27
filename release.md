# 版本、Tag 与 GitHub Release 操作指南

- 仓库：`SJFCS/repo_template`
- 日期：2026-11-27
- 维护：SongJinfeng
- 相关脚本：`tool/changelog-split.sh`

## 1. 为什么现在全是 `[unreleased]`

git-cliff 的版本边界来自 Git tag，不来自提交时间，也不来自 GitHub Release。

当前仓库没有任何 tag：

```bash
git tag | wc -l
# 0
```

所以所有提交都被归入 `unreleased`。

- 打第一个 tag：此前全部历史都会进入这个版本。
- tag 之后的新提交：重新进入 `unreleased`。
- tag 指向 HEAD：`unreleased` 会为空。
- tag 名称默认只要包含数字就能识别，例如 `v0.1.0`、`1.0.0`。

想让旧历史拆成多个版本，需要给历史提交补 tag；当前仓库还没有这一步。

## 2. 发布一个新版本

在仓库根目录执行：

```bash
cd /Users/admin/Workspace/MY/gitconfigrepo

# 1. 计算下一个版本；当前仓库会得到 0.1.0
next=$(git cliff --bumped-version)

# 2. 把未发布内容追加到 CHANGELOG.md
[ -f CHANGELOG.md ] || : > CHANGELOG.md
git cliff --unreleased --tag "v$next" --prepend CHANGELOG.md

# 3. 提交 changelog，并给这个提交打 tag
git add CHANGELOG.md
git commit -m "chore(version): v$next"
git tag -a "v$next" -m "v$next"

# 4. 推送提交和 tag
git push origin main --follow-tags
```

说明：

- `--prepend` 要求 `CHANGELOG.md` 已存在，所以先用 `[ -f ... ] || : > ...` 创建空文件。
- tag 必须是语义化版本，推荐 `vX.Y.Z`。
- 发版提交用 `chore(version):`；`cliff.toml` 会跳过这类提交，不会进入下一版 changelog。
- 本机开了 `tag.gpgSign=true`，`git tag -a` 会尝试 GPG 签名。如果只是本地试，或签名失败：

```bash
git -c tag.gpgSign=false -c tag.forceSignAnnotated=false \
  tag -a "v$next" -m "v$next"
```

## 3. 按版本拆分 Changelog

脚本位置：`tool/changelog-split.sh`

```bash
./tool/changelog-split.sh
```

默认输出到项目根目录的 `changelog/`：

```text
changelog/
├── unreleased.md
├── 0.1.0.md
└── 0.2.0.md
```

- 当前没有 tag，所以只会生成 `changelog/unreleased.md`。
- 文件名会去掉 `v` 前缀：tag `v0.1.0` 对应 `changelog/0.1.0.md`。
- 也可以指定输出目录：

```bash
./tool/changelog-split.sh /tmp/changelog
```

## 4. 手动创建 GitHub Release

只 push tag 不会创建 GitHub Release 页面，需要额外调用 GitHub API 或 `gh`。

```bash
gh auth status
./tool/changelog-split.sh

gh release create "v$next" \
  --title "v$next" \
  --notes-file "changelog/${next#v}.md"
```

也可以不生成分版本文件，直接现场生成 Release 正文：

```bash
git cliff --latest --strip all > /tmp/release-notes.md
gh release create "v0.1.0" --title "v0.1.0" --notes-file /tmp/release-notes.md
```

- `--latest`：取最新 tag 对应的一次发布。
- `--strip all`：去掉全局 header/footer，只留该版本内容。
- 必须在 tag 创建之后再执行，否则 `--latest` 不是你要发布的版本。

## 5. 自动创建 GitHub Release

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

## 6. 推荐日常顺序

```bash
cd /Users/admin/Workspace/MY/gitconfigrepo

next=$(git cliff --bumped-version)
[ -f CHANGELOG.md ] || : > CHANGELOG.md
git cliff --unreleased --tag "v$next" --prepend CHANGELOG.md

git add CHANGELOG.md
git commit -m "chore(version): v$next"
git tag -a "v$next" -m "v$next"
git push origin main --follow-tags

./tool/changelog-split.sh
```

如果配置了自动 Release，push tag 之后不需要再手动执行 `gh release create`。

## 7. 常见问题

### 为什么打了 tag 还有 `[unreleased]`

tag 之后又产生了新提交。这是正常的；下次发版会进入新版本。

### 为什么 tag 没被识别

默认 tag 规则是“包含数字”。像 `release`、`stable` 这种没有数字的 tag 会被忽略。

### 为什么 changelog 少了某些提交

`cliff.toml` 里开了：

```toml
conventional_commits = true
filter_unconventional = true
```

不符合 Conventional Commits 的提交会被过滤掉。

### GitHub Release 正文是空的

优先检查：

```bash
git fetch --tags
git tag --sort=-creatordate | head
git cliff --latest
```

如果 `git cliff --latest` 本身有内容，通常是 Actions 缺少 `fetch-depth: 0`。

### 第一个版本为什么包含全部历史

因为它是第一个 tag，没有上一个 tag 作为边界。想要历史版本，需要给旧提交补 tag。
