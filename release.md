# 版本、Tag 与 GitHub Release 操作指南

- 相关脚本：`tool/changelog-split.sh`

## 发布一个新版本

在仓库根目录执行：

```bash
# 1. 计算版本版本号；
NEXT_VERSION=$(git cliff --bumped-version)

# 2. 把未发布内容追加到 CHANGELOG.md
CHANGELOG_DIR="$(pwd)/CHANGELOG"
CHANGELOG_MD=$CHANGELOG_DIR/${NEXT_VERSION#v}.md
[ -d "$CHANGELOG_DIR" ] || mkdir -p "$CHANGELOG_DIR"
[ -f $CHANGELOG_MD ] || : > $CHANGELOG_MD
git cliff --unreleased --tag "$NEXT_VERSION" --prepend $CHANGELOG_MD

# 3. 提交 changelog，并给这个提交打 tag
git add $CHANGELOG_MD
git commit -m "chore(version): $NEXT_VERSION"
git tag -a "$NEXT_VERSION" -m "$NEXT_VERSION"

# 4. 推送提交和 tag
git push origin main --follow-tags

## 4. 手动创建 GitHub Release

# 只 push tag 不会创建 GitHub Release 页面，需要额外调用 GitHub API 可使用 `gh`。

gh auth login

gh release create "$NEXT_VERSION" \
  --title "$NEXT_VERSION" \
  --notes-file "$CHANGELOG_MD"
```

说明：

- `--prepend` 要求 `CHANGELOG.md` 已存在，所以先用 `[ -f ... ] || : > ...` 创建空文件。
- tag 必须是语义化版本，推荐 `vX.Y.Z`。
- 发版提交用 `chore(version):`；`cliff.toml` 会跳过这类提交，不会进入下一版 changelog。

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

## FAQ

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