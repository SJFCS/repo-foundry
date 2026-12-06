# AGENTS.md

本仓库是一个可恢复的行内 Bash 发布工具，同时包含可复用的任务 UI 与演示。
修改前先阅读 `ARCHITECTURE.md`，它描述当前状态机、数据流和发布不变量。

## 设计边界

- 不使用全屏 TUI。任务面板固定在上方，确认、转圈和结果都在当前终端行内完成。
- 不引入隐式状态变量。任务状态以 `TASK_*` 数组为唯一真相，业务层不维护镜像状态。
- 调度器只负责“刷新状态 → 选可执行任务 → 交互 → 调用动作”，不按任务 id
  编写业务分支。
- 业务动作直接调用 `task_begin`、`task_finish_ok`、`task_finish_fail` 表达
  生命周期；失败兜底由 `task_invoke` 完成。
- 不为单次需求继续拆层或增加绕行抽象。现有 `support → task-ui → release`
  分层已经足够，新增模块必须有明确职责。
- 默认英文界面，支持 `--lang zh|en` 与 `RELEASE_LANG=zh|en`；技术名词
  （`Tag`、`Changelog`、`Release`、`GitHub`）保持英文。

## 状态规则

- `pending`、`failed` 可被调度；`failed` 表示可重试。
- CLI `-y/--yes` 是全自动模式：自动采用推荐版本，不显示版本输入框；
  任一任务进入 `failed` 后立即退出，不自动重试。
- `blocked` 只用于显示等待某个依赖。
- `done` 才满足依赖。
- `warning`、`unknown` 需要人工处理或重新查询，不满足依赖，也不会自动执行。
- `skipped` 会向直接下游级联跳过；`_task_set` 不会覆盖已经 skipped 的任务。
- 数据源确认任务仍需执行时，保留 `failed` 和失败原因，不能静默改回 pending。

## 发布不变量

- 发布链固定为：
  `Tag → Tag Push → Changelog Create → Changelog Commit → Changelog Push → Release`
- `target_commit` 是 Tag 应指向的提交。已有 Tag 时它来自 Tag 的实际提交；
  新 Tag 时它来自启动时的 HEAD。面板里的 `HEAD` 是实时 HEAD，两者不能混用。
- Tag 必须在当前 HEAD 或可恢复的 changelog-only HEAD 上创建或恢复。
- Changelog 产物是 Markdown 加可选统计 SVG。状态判断必须同时检查已存在的
  SVG，提交引用也取两者最近一次提交。
- Changelog Push 判断的是“该提交是否已进入 `origin/<branch>`”，不是整条
  分支是否完全同步。
- GitHub Release 以 Tag 精确匹配；Draft 不算已发布。
- `release_complete` 还要求远端 Tag 与本地 Tag 指向同一个提交。
- 恢复旧版本时，Tag 之后只允许该版本 Markdown/SVG 的净变化；混入其它文件
  就按新版本发布。
- 远端 Tag 和 Release 列表每次运行只查询并缓存一次；不要在任务循环中重复请求。

## 代码约定

- 所有函数都必须有紧邻的函数注释，至少写明用途、参数和返回码；有副作用时
  写明副作用。
- 公共状态更新使用语义函数，不直接写 `TASK_STATES` 等数组。
- 外部命令带副作用时优先复用 `task_exec`；交互确认后调用动作函数
  `release_action_<id>` 或演示函数 `demo_business_<id>`。
- 保持 Bash 3.2 可解析；入口在旧 Bash 上会尝试切换到 Homebrew Bash。
- 使用 `set -euo pipefail`，但错误处理要给出可读中文信息，不能只留下退出码。
- 不增加无关网络请求或自动 `git fetch`。刷新远端状态必须经过现有缓存层。
- 所有运行时可见文案必须通过 `support/i18n.sh` 的 `msg`；注释继续使用中文。
- 文案切换只改变显示，不得改变任务状态值、依赖关系或业务分支。
- 除当前任务外，不顺手重构或修复其它模块。

## 验证

每次修改至少执行：

```bash
bash -n release.sh demo.sh release-simple.d/*/*.sh
/opt/homebrew/bin/bash -n release.sh demo.sh release-simple.d/*/*.sh
shellcheck -x release.sh demo.sh release-simple.d/*/*.sh
git diff --check HEAD
./release.sh --help
./release.sh --lang en --help
./demo.sh --yes
./demo.sh --lang en --yes
```

涉及发布动作时，再用临时仓库和假的 `git-cliff`、`node`、`gh`、裸远端验证：

- 全新发布链
- 已发布版本重入
- 统计 SVG 单独修改后的追加提交与恢复
- Tag 或 Release 缺失、Draft、远端 Tag 指向不同提交
- Ctrl-C、跳过、普通交互失败重试、`-y` 首次失败即停

临时验证目录不要放进仓库。不要把测试用假命令提交。
