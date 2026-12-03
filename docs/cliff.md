只处理 v0.1.0 之后、v0.2.0 之前的提交。
git cliff --offline \
--config cliff.toml \
--tag v0.2.0 \
"v0.1.0..v0.2.0" > CHANGELOG/CHANGELOG-0.2.0.md

git cliff --offline \
--config cliff.toml \
--tag v0.2.0

筛选 git-cliff 认为哪些 tag 是“有效 tag”。这里写死了只匹配 v0.1.0 这一个 tag。
git cliff --offline \
--config cliff.toml \
--tag-pattern '^v0\.1\.0$' \
--latest \
--tag v0.1.0 > CHANGELOG/CHANGELOG-0.1.0.md

--latest：表示从最新的 tag 开始处理提交。因为 --tag-pattern 已经把可识别的 tag 限定为 v0.1.0，所以 --latest 实际上就把 v0.1.0 当成了“最新 tag”，从而只处理与 v0.1.0 相关的提交。

git-cliff 本身对预发布 tag 没有限制，它通过 tag_pattern（正则表达式）来决定哪些 tag 被视为版本边界。你需要改两处：

## 逻辑

cliff.toml:49 的 commit_author 逻辑是：

1. 有 commit.remote.username → 输出 [@SJFCS](...)
2. 查不到 → 回退 commit.author.name，也就是 SongJinfeng

git-cliff 只能通过 GitHub API 拿到远端已有 commit 的作者账号；本地未推送的 commit 没有 remote 信息，所以回退成姓名。

处理方式：先 git push，再重新生成 changelog。如果 push 后仍然没有，再检查该 author 邮箱是否绑定 GitHub 账号，或 GitHub API token / 限流。
Worked for 21s • 15:54

## 查看

```bash
GITHUB_TOKEN="$(gh auth token)" git cliff --config ./cliff.toml | bat -l md

# 完全不联网时使用 --offline

git cliff --offline --config ./cliff.toml -o CHANGELOG.md
```

## 版本统计 SVG

生产入口使用 `cliff.toml`。`statistics.toml` 仅保留为 Markdown 文本统计的参考配置，
不会生成图形资源。

统计卡采用“固定 SVG 模板 + git-cliff 上下文”的方式生成：

```bash
# 最新 Tag
node .report-foundry/changelog/changelog-stats.mjs --latest

# 指定范围
node .report-foundry/changelog/changelog-stats.mjs \
  --tag v3.5.0 \
  --range v3.4.0..v3.5.0
```

模板在 `CHANGELOG/assets/templates/release-stats.svg`，输出在
`CHANGELOG/assets/stats/CHANGELOG-<version>.svg`。`changelog-gen-all.sh` 和
`release.sh` 会自动执行这一步。

统计卡的时间窗口按相邻版本的实际间隔显示：跨天使用天数，同日发布使用小时或分钟，
因此一天内多次发布也能看出每次发布相距多久。

CHANGELOG 中的图片使用 `raw.githubusercontent.com/.../main/CHANGELOG/assets/...` 绝对
地址。这样做是因为 GitHub Release 的 Markdown 不保证解析仓库相对路径；同时每个版本
使用独立文件名，历史统计不会被下一版覆盖。

keepachangelog.toml：采用Keep a Changelog 格式的变更日志。
github.toml：GitHub 格式的变更日志。
github-keepachangelog.toml：前两种格式的结合。
gitlab.toml：专为 GitLab Releases 定制的发布说明格式。
gitlab-keepachangelog.toml：GitLab 和 Keep a Changelog 格式的结合。
detailed.toml：包含指向提交记录链接的变更日志。
minimal.toml：最简变更日志。
scoped.toml：变更日志及其提交记录按其作用域分组。
scopesorted.toml：变更日志，提交记录按范围分组，并按组排序。
cocogitto.toml：类似于cocogitto 格式的变更日志。
unconventional.toml：非常规提交的变更日志。
