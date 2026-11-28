# 版本、Tag 与 GitHub Release 操作指南

- 相关脚本：`tool/tag-gh-release.sh`、`tool/changelog-contributors.sh`、
  `tool/changelog-split.sh`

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
`tool/tag-gh-release.sh` 不查询 GitHub 贡献者，也不会修改 `contributors.list`；
需要 New Contributors 时使用独立脚本 `tool/changelog-contributors.sh`。

如果同名文件已经存在，脚本会先询问是否覆盖；默认不覆盖。

## Changelog 配置与可选字段

`cliff.toml` 的 `[customize]` 段由仓库内辅助脚本读取；git-cliff 会忽略这个
自定义配置段，再由脚本转换成模板需要的环境变量：

```toml
[customize]
# "remote" 读取 origin；也可以直接写仓库 URL
repository = "remote"

github_contributors = true
contributors_file = "contributors.list"
contributors_update = true
```

- `repository = "remote"`：读取当前仓库的 `origin` remote，并转换成 HTTPS 地址。
- `repository = "https://github.com/your-name/your-repo"`：手动指定仓库地址；
  也支持 `git@github.com:your-name/your-repo.git` 和 `your-name/your-repo`。
- `github_contributors = true`：新贡献者脚本是否查询 GitHub 用户；只对本地名单中
  不存在的提交邮箱调用 GitHub API。
- `contributors_file`：本地名单路径，相对仓库根目录。
- `contributors_update = true`：新贡献者脚本成功输出后是否写回名单。

贡献者相关字段只由 `tool/changelog-contributors.sh` 读取；直接运行 `git cliff`
不会查询贡献者名单，也不会写回。

`CHANGELOG_REPO` 环境变量优先级最高，可用于 CI 覆盖 `[customize] repository`。

`cliff.toml` 支持以下环境变量：

| 字段 | 默认值 | 说明 |
| --- | --- | --- |
| `CHANGELOG_REPO` | 读取 `[customize] repository` | 覆盖仓库地址；remote 不可用时必须设置，否则生成失败 |
| `CHANGELOG_SHOW_AUTHORS` | `true` | 是否在每条变更后显示提交作者；设为 `false`、`0`、`no` 或 `off` 可关闭 |
| `CHANGELOG_CONTRIBUTORS` | 读取 `[customize] github_contributors` | 新贡献者脚本是否查询 GitHub 用户 |
| `CHANGELOG_CONTRIBUTORS_FILE` | 读取 `[customize] contributors_file` | 覆盖本地贡献者名单路径 |
| `CHANGELOG_CONTRIBUTORS_UPDATE` | 读取 `[customize] contributors_update` | 新贡献者脚本是否写回名单 |
| `CHANGELOG_NEW_CONTRIBUTORS` | 空 | 手动提供已渲染的 Markdown 新贡献者列表 |

`cliff.toml` 通过 git-cliff 的 `remote.github.owner` / `remote.github.repo`
读取当前仓库的 GitHub remote。`tool/tag-gh-release.sh`、
`tool/changelog-split.sh` 和 `tool/cliff-preview-default-template.sh`
还会从 `origin` 自动补全 `CHANGELOG_REPO`，也可以显式覆盖：

```bash
CHANGELOG_REPO=https://github.com/your-name/your-repo \
CHANGELOG_SHOW_AUTHORS=false \
./tool/changelog-split.sh
```

## 提交作者与 GitHub 账号

Git 提交本身只保存 `author.name` 和 `author.email`，不包含 GitHub 账号。
`cliff.toml` 的作者模板会读取 `commit.remote.username`，因此 git-cliff 会请求
GitHub API，按提交 SHA 匹配仓库提交并读取 `author.login`：

```bash
GITHUB_TOKEN="$(gh auth token)" \
git cliff --config ./cliff.toml | bat -l md
```

这条命令的调用链是：

1. shell 执行 `git cliff`；
2. git-cliff 读取 `cliff.toml`，解析本地 Git 历史；
3. 因为模板引用了 `remote.github.*` / `commit.remote.username`，git-cliff
   用自己的 HTTP 客户端分页请求 GitHub commits 和 closed PRs；
4. git-cliff 按提交 SHA 填充 `commit.remote.username`；
5. Tera 模板渲染出 `@username`，查不到时回退到本地作者姓名。

git-cliff 不会执行 `tool/changelog-contributors.sh`，也不会调用 GitHub 的
`/contributors` 接口。远程响应会缓存在 `~/Library/Caches/git-cliff-core`
（macOS），缓存命中时即使暂时没有网络也可能继续显示账号。用
`git cliff --offline` 可以强制关闭远程请求。

`gh auth token` 未登录或登录失效时会返回空值，命令仍可能因公开仓库匿名额度
或 git-cliff 缓存而成功；私有仓库或限流时则会回退到本地姓名。可先执行
`gh auth status` 检查，再运行 `gh auth login`。

查看 Markdown 必须用 `bat -l md` 或直接 `cat`。macOS 的 BSD `cat` 没有
`-l` 选项，`git cliff | cat -l md` 会把 `md` 当作文件名，报错并输出空内容，
看起来就像 API 查询失败。

在线生成时，作者会显示成可点击的账号，例如：

```text
41c9769 - 🐛 asd - [@SJFCS](https://github.com/SJFCS)
5b3fbaa <BREAKING> - (**changelog**) add support for GitHub trailers - [@oknozor](https://github.com/oknozor)
```

- 只有已经推送到 GitHub 的提交才能按 SHA 匹配到账号；本地未推送或被 rebase
  改写过的提交会回退到本地作者姓名。
- 提交邮箱没有关联 GitHub 账号时，GitHub API 的 `author.login` 可能为空，也会
  回退到本地作者姓名。
- git-cliff 会分页拉取仓库 commits 和 closed PRs，第一次运行可能较慢；
  `GITHUB_TOKEN` 可提高限流额度。
- `--offline` 会禁止网络请求，并回退到本地作者姓名：

```bash
git cliff --offline --config ./cliff.toml -o CHANGELOG.md
```

`BREAKING CHANGE:` footer 仍用于版本升级；红色 `BREAKING` 徽标位于短 hash
之后、`-` 之前，不额外展开 footer 内容。

## 新贡献者与本地名单

新贡献者由独立脚本处理，不接入 `tool/tag-gh-release.sh`。默认只输出 Markdown，
加 `--write` 才会修改 `contributors.list`：

```bash
# 默认范围：最新 tag..HEAD
./tool/changelog-contributors.sh

# 指定范围，或查看全部历史
./tool/changelog-contributors.sh --range v0.3.1..HEAD
./tool/changelog-contributors.sh --all

# 写回名单
./tool/changelog-contributors.sh --write

# 不调用 GitHub API，直接显示提交作者姓名
./tool/changelog-contributors.sh --offline
```

脚本流程：

1. 用 `git log` 读取范围内的提交作者，按邮箱去重。
2. 跳过 `contributors.list` 中已有的邮箱。
3. 对每个新邮箱只调用一次 GitHub API：
   `GET /repos/<owner>/<repo>/commits/<sha>`，读取 `author.login`。
4. 查到账号显示 `@username`；查不到时显示 commit 作者姓名，包括邮箱未关联
   GitHub 账号、提交尚未推送、API 不可用或使用 `--offline` 的情况。
5. 加 `--write` 且 API 可用时，把新记录追加到 `contributors.list`。

把结果注入 changelog footer：

```bash
export GITHUB_TOKEN="$(gh auth token)"
CHANGELOG_NEW_CONTRIBUTORS="$(./tool/changelog-contributors.sh)" \
  git cliff --config ./cliff.toml | bat -l md
```

这一步会依次执行 `tool/changelog-contributors.sh`、`git log`、每个新邮箱对应
的 `gh api /repos/<owner>/<repo>/commits/<sha>`，然后把生成的 Markdown 放进
`CHANGELOG_NEW_CONTRIBUTORS`。git-cliff 只读取该环境变量，不会自己启动脚本。
Token 必须在同一 shell 中先 `export`，否则命令替换里的 `gh api` 读不到。

名单是纯文本，可以手工维护或修正：

```text
email<TAB>name<TAB>GitHub username
song.jinfeng@outlook.com	SongJinfeng	SJFCS
```

GitHub API 需要已登录的 `gh`，或 CI 中可用的 `GITHUB_TOKEN`：

```bash
gh auth login
# 或
GITHUB_TOKEN=github_pat_xxx ./tool/changelog-contributors.sh --write
```

API 不可用时不会中断输出，贡献者会回退为提交姓名，且本次不会写回名单，下次
运行会重试。单条提交查不到（例如尚未推送）只回退当前作者，不影响其他提交。
若要完全离线：

```bash
./tool/changelog-contributors.sh --offline
```

关闭贡献者功能：

```bash
CHANGELOG_CONTRIBUTORS=false ./tool/changelog-contributors.sh
```

`tool/cliff-preview-default-template.sh` 只预览，不写回名单。
`tool/changelog-split.sh` 只负责按版本拆分，不查询也不写回贡献者名单；它会移除
全局 footer，避免把 footer 归到最后一个版本。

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
