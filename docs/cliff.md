## 查看

```bash
GITHUB_TOKEN="$(gh auth token)" git cliff --config ./.cliff.toml | bat -l md

# 完全不联网时使用 --offline
git cliff --offline --config ./.cliff.toml -o CHANGELOG.md


# 只处理 v0.1.0 之后、v0.2.0 之前的提交。
git cliff --offline\
--config .cliff.toml\
--tag v0.2.0\
"v0.1.0..v0.2.0" > CHANGELOG/CHANGELOG-0.2.0.md

git cliff --offline\
--config .cliff.toml\
--tag v0.2.0

# 筛选 git-cliff 认为哪些 tag 是“有效 tag”。这里写死了只匹配 v0.1.0 这一个 tag。
git cliff --offline\
--config .cliff.toml\
--tag-pattern '^v0\.1\.0$'\
--latest\
--tag v0.1.0 > CHANGELOG/CHANGELOG-0.1.0.md
# --latest：表示从最新的 tag 开始处理提交。因为 --tag-pattern 已经把可识别的 tag 限定为 v0.1.0，所以 --latest 实际上就把 v0.1.0 当成了“最新 tag”，从而只处理与 v0.1.0 相关的提交。
# git-cliff 本身对预发布 tag 没有限制，它通过 tag_pattern（正则表达式）来决定哪些 tag 被视为版本边界。你需要改两处：
```

## 版本统计 SVG

生产入口使用 `.cliff.toml`；版本统计 SVG 由 `changelog-stats.mjs` 生成。

统计卡采用“固定 SVG 模板 + git-cliff 上下文”的方式生成：

```bash
# 最新 Tag
node .report-foundry/changelog/changelog-stats.mjs --latest

# 指定范围
node .report-foundry/changelog/changelog-stats.mjs \
  --tag v3.5.0 \
  --range v3.4.0..v3.5.0
```

模板在 `CHANGELOG/assets/release-stats-template.svg`，输出在
`CHANGELOG/assets/stats/CHANGELOG-<version>.svg`。`changelog-gen.sh` 和
`release.sh` 会自动执行这一步。

统计卡的时间窗口按相邻版本的实际间隔显示：跨天使用天数，同日发布使用小时或分钟，
因此一天内多次发布也能看出每次发布相距多久。
