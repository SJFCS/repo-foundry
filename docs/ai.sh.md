# 查看 Markdown：macOS 用 bat -l md，或直接交给 cat；不要写 cat -l md。

## aaa
cliff.toml:49 的 commit_author 逻辑是：

1. 有 commit.remote.username → 输出 [@SJFCS](...)
2. 查不到 → 回退 commit.author.name，也就是 SongJinfeng

git-cliff 只能通过 GitHub API 拿到远端已有 commit 的作者账号；本地未推送的 commit 没有 remote 信息，所以回退成姓名。

处理方式：先 git push，再重新生成 changelog。如果 push 后仍然没有，再检查该 author 邮箱是否绑定 GitHub 账号，或 GitHub API token / 限流。
  Worked for 21s • 15:54


# BSD cat 没有 -l，`| cat -l md` 会把 md 当文件名，导致管道输出为空。
GITHUB_TOKEN="$(gh auth token)" git cliff --config ./cliff.toml | bat -l md

# git 钩子在 lefthook.yml 中读取 Bitwarden，并只传给本次 node 进程：
#   CZ_OPENAI_API_KEY="$key" node tools/czg-ai-better.js
# 默认读取 fields 中 name=key 的字段，可用这些变量覆盖：
#   CZG_AI_BW_ITEM=deepseek-key
#   CZG_AI_BW_FIELD=key
# 需要当前 Git 进程可访问 BW_SESSION；命令行和仓库配置中不保存密钥。
# Bitwarden 处于 locked 状态时，钩子会通过 /dev/tty 提示输入 Master password，
# 用 --passwordenv 跳过桌面生物识别；解锁后只用临时 BW_SESSION 重试一次，
# 不会写回仓库或 shell 配置。

CZ_OPENAI_API_KEY="$(bw-field deepseek-key key)" cz

czg \
--api-key="$BEANCOUNT_AI_API_KEY" \
--api-endpoint="https://api.deepseek.com" \
--api-model="deepseek-chat"

czg \
--api-endpoint="https://api.deepseek.com" \
--api-model="deepseek-chat"

czg break - 启动重大变更模式，在头部添加 ! 标识

# czg 内置 AI 模式会固定先问 type，并绕过 skipQuestions。
# 这里改为先由包装脚本生成 AI 摘要，再用普通模式启动 czg：
#   CZ_OPENAI_API_KEY="$(bw-field deepseek-key key)" node tools/czg-ai-better.js
# `git commit` 经 lefthook 已自动调用该脚本。
# AI 提示词在 commitlint.config.js 的 buildAiQuestion（prompt.aiQuestionCB）。
# AI 返回 type/scope/subject/body；合法 type/scope 会传给 czg 自动选中。
# scope 缺失或无效时会自动重试一次；type 专属 scope 仍严格校验。
# type 默认规则优先，只有规则没有 type 时采用 AI；非法值自动回退：
#   CZG_AI_TYPE_PRIORITY=ai git commit   # AI type 优先
#   CZG_AI_SCOPE_PRIORITY=ai git commit  # AI scope 优先
# 默认生成中英双语 subject/body；如需只生成中文：
#   CZG_AI_BILINGUAL=0 git commit
# 想手动重选 type：CZG_AI_MANUAL_TYPE=1 git commit
# 想保留 body/footer 等完整问题：CZG_AI_FAST=0 git commit
# 不热补丁 czg，确认菜单只保留原生 Y/n/e/h；
# 需要修改文案时用 e 打开编辑器。

# 提交规则在 commitlint.config.js 第 1 区（函数在第 3 区）：
# files 匹配暂存路径，mode=all|any，! 前缀表示排除；
# type/scope 自动填入并跳过对应问题；markBreaking=false 自动选 No；
# defaultSubject 设置描述预置值：回车采用，Tab/右方向键补全后可编辑；
# CZG_SUBJECT="更新文档" 可临时覆盖预置描述。
# skip 可跳过 body、markBreaking、breaking、footerPrefix、footer、confirmCommit。
# 例：暂存区只有 docs/、CHANGELOG/、*.md 时自动 docs，并跳过 scope/破坏性变更。
# 多条规则分别命中部分暂存文件时，也会在 type 相同时合并并自动填入 scope。
# 多个同 type 规则都设置 defaultSubject 时，摘要会合并填充。
# 多条规则命中不同 type 时不做自动填充，回到手动选择。
# scopeMode=candidates|first|join 控制多个命中时的行为。
# 手动覆盖：
#   CZG_TYPE=docs CZG_SCOPE=api git commit
#   CZG_SUBJECT="更新文档" CZG_BODY="补充详细说明" git commit
#   CZG_MARK_BREAKING=1 git commit
#   CZG_NO_RULES=1 git commit
#   CZG_SCOPE_MODE=first git commit
# 查看当前暂存区命中哪条规则：
#   node commitlint.config.js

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

# 提交链接、compare 链接和仓库地址在本地拼接。
# 提交作者默认只有本地 Git 姓名/邮箱；cliff.toml 读取 commit.remote.username 后，
# git-cliff 会自己请求 GitHub API，按提交 SHA 匹配并显示真实的 author.login。
# 这条链路不执行外部脚本，也不调用 GitHub 的 /contributors 接口；查到的远程
# 响应会被 git-cliff 缓存在 ~/Library/Caches/git-cliff-core。
GITHUB_TOKEN="$(gh auth token)" git cliff --config ./cliff.toml | bat -l md

# 未推送的提交、未关联 GitHub 账号的邮箱或 API 查不到时会回退到本地作者姓名。
# 完全不联网时使用 --offline：
git cliff --offline --config ./cliff.toml -o CHANGELOG.md

# 仓库地址在 cliff.toml 的 [customize] repository 中设置：
#   "remote" 读取 origin；也可以直接写 https://github.com/owner/repo
# 注意：[customize] 只由仓库脚本读取，git-cliff 本身不识别这个段。直接运行
# git cliff 时，仓库地址来自 CHANGELOG_REPO 或 remote.github.owner/repo。
# New Contributors 由独立脚本 tool/changelog-contributors.sh 生成；
# tool/tag-gh-release.sh 不查询也不写回名单，changelog-split.sh 不查询名单。
# git-cliff 不会自动执行该脚本，所以直接运行 git cliff 不会有 New Contributors。
# 要同时得到正文作者和新贡献者，先把 Token 放进当前 shell，再注入脚本结果：
#   export GITHUB_TOKEN="$(gh auth token)"
#   CHANGELOG_NEW_CONTRIBUTORS="$(./tool/changelog-contributors.sh --range v0.3.1..HEAD)" \
#     git cliff --config ./cliff.toml | bat -l md
# 贡献者脚本内部通过 gh api 查询单个 commit 的 author.login；gh api 会读取
# 上面导出的 GITHUB_TOKEN。两条链路互相独立，但都只匹配已推送到 GitHub 的提交。

# issue 链接：cliff.toml 的 link_parsers 会把 refs #1、closes #2
# 以及 closed #1, #2、裸 #1, #2、closed:#3 这些写法链接到 GitHub issues；
# 历史提交里的 closed #3、fixes #3 也继续兼容。
# 仓库地址同样复用 $REPO。
# 手动运行 czg 时只显示一个 ISSUE 输入框，可直接输入完整引用，例如
# closes #1, refs #2；留空即跳过。这样不需要在前缀列表和编号输入之间来回切换。
# 需要从 GitHub 多选时，用 issue-github-czg.sh 在单屏列表里按 TAB 选择
# “类型 + ISSUE” 行。
# 关闭 ISSUE 统一用 closes，refs 只引用但不关闭。若只要统一前缀，
# 可设置 CZ_ISSUE_PREFIX=closes|refs，列表会只显示该类型。
# 设置 CZG_ISSUES 后，czg 会跳过 Issue 前缀和编号输入框，直接使用该变量。
# issue-github-czg.sh 会通过 CZG_ISSUES 把选好的引用直接拼进最终消息。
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
