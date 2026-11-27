git cliff |cat -l md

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
# 以下命令默认在仓库根目录执行；如果在 tool/ 目录，使用 --config ../cliff.toml
git cliff --config ./cliff.toml -o CHANGELOG.md
git cliff | bat -l md

cat CHANGELOG.md

# GitHub 链接完全在本地拼接
# cliff.toml 开头的 postprocessors 会把 $REPO 替换成仓库地址，不会查询 GitHub API。
# 提交和 compare 链接都不需要 GITHUB_TOKEN，也不需要额外传 --offline。
git cliff --config ./cliff.toml -o CHANGELOG.md

# 仓库地址只需修改 cliff.toml 开头 postprocessors 中的 replace 值。
# New Contributors 已移除，因为它需要调用 GitHub API 判断是否首次贡献。

# issue 链接：cliff.toml 的 link_parsers 会把 refs #1、closes #2
# 以及 closed #1, #2、裸 #1, #2、closed:#3 这些写法链接到 GitHub issues；
# 历史提交里的 closed #3、fixes #3 也继续兼容。
# 仓库地址同样复用 $REPO。
# czg 自带的 footerPrefixesSelect 一次只能选一种前缀。需要混用时，用
# issue-github-czg.sh 在单屏列表里用 TAB 多选 “类型 + ISSUE” 行，例如 closes #1, refs #2。
# 关闭 ISSUE 统一用 closes，refs 只引用但不关闭。若只要统一前缀，
# 可设置 CZ_ISSUE_PREFIX=closes|refs，列表会只显示该类型。
# czg 的 formatMessageCB 会为手写的逗号分隔列表补齐同一种前缀。
# 手写时用空格分隔也可以，例如 closes #1 #2 会规范为 closes #1, closes #2。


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

# 版本、tag、GitHub Release 和分版本 changelog：见 release.md
