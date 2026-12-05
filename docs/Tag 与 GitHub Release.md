# 版本、Tag 与 GitHub Release 操作指南

## 手动发布

```bash
# 1. 计算版本号；
NEXT_VERSION=$(GITHUB_TOKEN="$(gh auth token)" git cliff --bumped-version)

# 2. 生成 CHANGELOG/CHANGELOG-<版本>.md
CHANGELOG_MD="$(pwd)/CHANGELOG/CHANGELOG-${NEXT_VERSION#v}.md"
mkdir -p "$(dirname "$CHANGELOG_MD")"
GITHUB_TOKEN="$(gh auth token)" \
git cliff --unreleased --tag "$NEXT_VERSION" --output "$CHANGELOG_MD"

# 2.1 生成对应的统计 SVG
node .report-foundry/changelog/changelog-stats.mjs \
  --tag "$NEXT_VERSION" \
  --range "$(git describe --tags --abbrev=0 HEAD)..HEAD"

# 3. 提交 changelog，并给这个提交打 tag
git add "$CHANGELOG_MD" "CHANGELOG/assets/stats/CHANGELOG-${NEXT_VERSION#v}.svg"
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
- 发版提交用 `chore(version):`；`.cliff.toml` 会跳过这类提交，不会进入下一版 changelog。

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

`.cliff.toml` 里开了：

```toml
conventional_commits = true
filter_unconventional = true
```

不符合 Conventional Commits 的提交会被过滤掉。
