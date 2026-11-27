czg \
--api-key="你的DeepSeek_API_Key" \
--api-endpoint="https://api.deepseek.com" \
--api-model="deepseek-chat"

czg break - 启动重大变更模式，在头部添加 ! 标识

brew install gibo
brew install lefthook
brew install git-cliff
npm install -g czg @commitlint/cli

# czg 是 cz-git 官方自带的独立命令行交互工具，无需额外装 commitizen（git cz） + cz-git（适配器）。   
  # 默认会在当前目录及父级目录查找 commitlint.config.*（如 commitlint.config.js / commitlint.config.cjs / commitlint.config.mjs / commitlint.config.ts）以及 cz.config.*。   
# @commitlint/cli（查/拦截阶段）：提供 commitlint 命令，通常挂在 Git 的 commit-msg hook（比如由 lefthook 触发）。
  # 每次真正执行 git commit 时，它读取 .commitlintrc.js 里的 rules，检查提交信息是否符合规则；不合规就直接报错中断提交。

# 方式二：先输出为 .md 文件，再用你的 cat 查看渲染结果
git cliff --config ./cliff.toml -o CHANGELOG.md
git cliff | bat -l md

cat CHANGELOG.md

# GitHub 链接与 New Contributors
# git-cliff 会使用 cliff.toml 中 remote.github 的 owner/repo 生成提交、PR 和作者链接。
# 公开仓库且提交量不大时可以不传 Token；私有仓库或历史较长时建议传入 GITHUB_TOKEN，避免 API 鉴权失败或限流。
GITHUB_TOKEN=你的Token git cliff --config ./cliff.toml -o CHANGELOG.md

# 离线模式仍会生成提交链接，但 New Contributors 依赖的 PR 与首次贡献信息会省略。
git cliff --config ./cliff.toml --offline -o CHANGELOG.md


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
