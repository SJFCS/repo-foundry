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

脚本会先显示当前版本；如果当前版本之后还有提交，则调用
`git cliff --bumped-version --use-branch-tags` 根据 Conventional Commits
推断下一个版本，预填在 `版本:` 输入行中。调用 `git-cliff` 时会优先复用已有的
`GITHUB_TOKEN`，否则通过 `gh auth token` 获取：

```text
当前版本: 0.3.1
版本: 0.4.0
```

- 直接回车使用预填的推荐版本；
- 也可以输入其他版本，例如 `v1.14.0`；
- 支持 `vX.Y.Z` 和 `X.Y.Z`，也支持预发布版本和构建元数据。
- 版本号必须是三段式语义化版本；例如 `1.14` 需要写成 `1.14.0`。
- 如果当前版本已指向 `HEAD`，或 `git-cliff` 推断结果与当前版本相同，脚本会直接
  提示没有新的可发布提交并退出，不进入版本输入和后续确认。
- 显式传入与当前版本相同的版本会报错，避免对已存在的版本重复发布。

交互式确认按阶段执行，回答一项就立即执行对应阶段，执行完成后再询问下一项：

1. 确认创建并推送 annotated tag，默认 `N`；
2. 询问是否生成 `CHANGELOG/CHANGELOG-<版本>.md`，提交并推送，默认 `Y`；
3. 询问是否创建 GitHub Release，默认 `Y`。

changelog 的提交直接使用 `git commit -m "chore(version): bump to <版本>"`；
lefthook 在 `prepare-commit-msg` 收到 `message` 来源时直接跳过 czg。
tag 在运行脚本时指向当前 HEAD；changelog 随后单独提交并推送。生成 changelog
时使用 `git cliff --latest` 读取刚创建的 tag，因此先打 tag 不会丢失本版内容。
该 changelog 提交不在 tag 指向的提交内，但会用于 GitHub Release notes。
`tools/tag-create.sh` 不查询 GitHub 贡献者，也不会修改 `contributors.list`；
需要 New Contributors 时使用独立脚本 `tool/changelog-contributors.sh`。

如果同名文件已经存在，脚本会先询问是否覆盖，默认覆盖。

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
