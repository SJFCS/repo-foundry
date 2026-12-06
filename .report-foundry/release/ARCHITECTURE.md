# Architecture

更新时间：2026-12-06

本文件描述当前实现，不描述未来计划。Agent 的操作约束见根目录
`AGENTS.md`，模块 API 见 `release-simple.d/README.md`。

## 1. 目标与边界

发布工具的目标是用行内交互完成一条可中断、可恢复的 Git/GitHub 发布流程：

1. 显示本地 Tag、远端 Tag 和 GitHub Release 的当前状态。
2. 结合已有 Tag 与 git-cliff 推荐值给出可编辑版本。
3. 按依赖顺序执行六个发布任务。
4. 中断或失败后，下一次运行能从数据源恢复，而不是依赖进程内残留状态。

非目标：

- 不实现全屏 TUI。
- 不把 Git、GitHub 或 changelog 业务写进通用任务 UI。
- 不引入数据库或持久化任务状态；Git refs、提交、文件系统和 GitHub 就是状态源。

## 2. 总览

```text
stdin / TTY
    │
    ▼
release.sh
  CLI · 仓库初始化 · 版本选择 · 发布调度
    │
    ├── release-simple.d/support/      终端消息、临时文件、转圈
    ├── release-simple.d/task-ui/      任务状态、依赖、提示、绘制、执行
    └── release-simple.d/release/      Git/GitHub/changelog/版本业务
```

模块加载顺序就是依赖顺序：

```text
terminal → i18n → process
         → task state → style → dependencies → render → prompt → exec → runtime
         → release config → git → github → changelog → version → status
         → release tasks → release actions
```

任务 UI 不依赖发布业务；`demo.sh` 只加载 `support` 和 `task-ui`，用于证明这一点。

## 3. 目录职责

| 路径                      | 职责                                     |
| ------------------------- | ---------------------------------------- |
| `release.sh`              | CLI、仓库初始化、版本选择、发布主循环    |
| `support/terminal.sh`     | 颜色、info/success/warn/error/die        |
| `support/i18n.sh`         | `zh`/`en` 可见文案选择                   |
| `support/process.sh`      | 临时文件、命令检查、带转圈的通用命令执行 |
| `task-ui/state.sh`        | 任务定义、查询和唯一低层状态写入点       |
| `task-ui/style.sh`        | 状态到图标、颜色的映射                   |
| `task-ui/dependencies.sh` | 等待、可执行选择、跳过级联               |
| `task-ui/render.sh`       | 顶部面板、行内任务行和日志行偏移         |
| `task-ui/prompt.sh`       | Y/s/a 输入、默认确认、取消               |
| `task-ui/exec.sh`         | 转圈生命周期、成功/失败回写、失败兜底    |
| `task-ui/runtime.sh`      | EXIT 清理和 INT/TERM 处理                |
| `release/config.sh`       | SemVer、changelog 路径、Tag 映射         |
| `release/git.sh`          | 本地/远端 Tag 缓存、提交推送判断         |
| `release/github.sh`       | token 懒加载、Release 列表缓存           |
| `release/changelog.sh`    | 提交消息、产物状态、提交引用             |
| `release/version.sh`      | git-cliff 推荐版本                       |
| `release/status.sh`       | 可恢复判断与发布完成判断                 |
| `release/tasks.sh`        | 数据源到六个任务状态的映射               |
| `release/actions.sh`      | 六个发布动作的副作用                     |
| `demo.sh`                 | 不依赖发布业务的非线性任务图示例         |

## 4. 任务状态机

### 4.1 存储

任务定义保存在平行数组中：

```text
TASK_IDS / TASK_LABELS / TASK_ACTIONS / TASK_DEPS
TASK_STATES / TASK_TEXTS / TASK_DETAILS
```

它们是任务状态的唯一来源。发布层不维护第二套“当前步骤”或“是否完成”变量。

### 4.2 状态语义

| 状态      | 图标 | 含义             | 可调度 | 满足依赖 |
| --------- | ---- | ---------------- | ------ | -------- |
| `pending` | `○`  | 待处理           | 是     | 否       |
| `blocked` | `○`  | 等待前置任务     | 否     | 否       |
| `running` | `→`  | 正在执行         | 否     | 否       |
| `done`    | `✓`  | 已完成           | 否     | 是       |
| `failed`  | `✗`  | 执行失败，可重试 | 是     | 否       |
| `warning` | `!`  | 需要人工处理     | 否     | 否       |
| `unknown` | `?`  | 数据源无法确认   | 否     | 否       |
| `skipped` | `↷`  | 本次跳过         | 否     | 否       |

`failed` 在数据源仍确认“需要执行”时保留，避免下一轮刷新把失败原因覆盖成
普通待处理。外部状态真正变为 done 时仍会写入完成。

### 4.3 调度循环

```text
定义任务
  ↓
刷新业务数据 → 更新任务状态
  ↓
传播 skipped 到下游
  ↓
绘制面板
  ↓
选择第一个“依赖全部 done”的 pending/failed
  ↓
确认/跳过 → 执行业务 → 回到刷新
```

相关函数：

- `task_next_runnable`：只选 pending 或 failed。
- `task_cascade_all_skipped_deps`：反复扫描，直到没有新的跳过传播。
- `task_invoke`：调用业务函数；失败且业务未写状态时补写 failed，并始终
  让主循环继续。

普通交互模式最多执行 20 轮，避免持续失败造成无限循环；CLI `-y/--yes`
则在第一次任务失败时立即退出，不进入下一轮重试。

## 5. 行内 UI

面板每次重绘的固定结构：

```text
发布任务  Release vX.Y.Z
owner/repo · main · HEAD <实时 HEAD>

  ✓ 1 Tag              [已创建] <hash> @ vX.Y.Z
  ...

  Enter=确认 · s=跳过 · a=全部执行 · Ctrl-C=取消
```

任务行前缀与普通日志都在面板下方。`TASK_LOG_LINES` 记录面板之后新增的行数，
`task_refresh_header` 用保存/恢复光标的方式回到面板位置重绘，不重复打印整块面板。

转圈使用后台子进程，每 0.1 秒覆盖当前任务行。业务结束时必须调用
`task_finish_ok` 或 `task_finish_fail`，两者都会停止转圈并写回任务状态。

输入规则：

- Enter / `y` / `Y`：执行
- `s` / `S`：跳过当前任务
- `a` / `A`：执行当前任务，并自动执行后续可运行任务
- Ctrl-C：取消并以 130 退出

### 5.1 中英文

界面默认英文。入口在加载任务和业务前解析 `--lang zh|en`，也可用
`RELEASE_LANG=zh|en` 指定初始语言。所有运行时可见文案统一调用
`support/i18n.sh` 的 `msg <key> [参数...]`；`msg` 内部按 `RELEASE_LANG`
选择格式串，不改任务状态、依赖或业务分支。

技术名词保持英文，例如 `Tag`、`Changelog`、`Release`、`GitHub`。命令自身
输出和源代码注释不翻译。

CLI `-y/--yes` 是全自动失败即停模式：

- 自动采用推荐版本，不显示版本输入框。
- 任务按 `apply_all` 连续执行。
- 任一任务进入 `failed` 后立即返回非零，不重试后续轮次。
- 手动输入 `a` 只表示全部执行，仍保留普通交互模式的失败重试。

## 6. 发布业务链

```text
Tag
 └─ Tag Push
     └─ Changelog Create
         └─ Changelog Commit
             └─ Changelog Push
                 └─ Release
```

每个任务都有两层：

1. `release_refresh_*`：从 Git/GitHub/文件系统推导当前状态。
2. `release_action_<id>`：用户确认后执行副作用。

数据源已经证明完成的步骤直接标记 done，因此中断后重跑不会重复执行。

### 6.1 提交与 Tag 语义

- `target_commit`：Tag 应指向的提交。已有 Tag 时取 Tag 实际提交，新 Tag
  时取启动 HEAD。
- 面板 `HEAD`：每轮从 Git 重新读取，Changelog Commit 后会变化。
- Tag 动作用 `target_commit` 创建 annotated Tag，避免动作执行时 HEAD 已推进
  而导致目标漂移。

### 6.2 Changelog

产物路径：

```text
CHANGELOG/CHANGELOG-<version>.md
CHANGELOG/assets/stats/CHANGELOG-<version>.svg
```

Markdown 是必需产物；当前动作同时尝试生成统计 SVG。状态层兼容历史版本没有
SVG 的情况，但 SVG 一旦存在或已被 Git 跟踪，就必须与 HEAD 一致。

`changelog_status` 返回：

- `MISSING`：Markdown 不存在。
- `DIRTY`：Markdown/SVG 未跟踪、被修改或被删除。
- `COMMITTED`：两者都处于 HEAD 状态，或 SVG 从未存在。

提交消息由 `CHANGELOG_COMMIT_PREFIX` 与 Tag 生成，创建提交和任务展示共用
同一函数。提交引用取 Markdown 与 SVG 最近一次提交，避免只修改 SVG 时引用
到旧的 Markdown 提交。

统计脚本自己负责原子写入目标 SVG；其 stdout 必须丢弃，不能重定向到 SVG
文件本身，否则状态日志可能覆盖 SVG 内容。

### 6.3 推送判断

`commit_is_pushed <commit>` 检查该提交是否为 `origin/<branch>` 的祖先。
它回答“这个提交是否已经进入远端分支”，不是比较本地和远端 HEAD 是否相同。

判断使用本地 remote-tracking ref，不主动 fetch：

- 优点：发布循环不增加网络请求。
- 代价：远端被外部改写后，本地 `origin/<branch>` 可能短暂过旧。

## 7. 数据源与缓存

每次进程运行只查询一次：

- 本地最新合法 SemVer Tag：`latest_local_tag_ref`
- 远端 Tag 列表：`load_remote_tags`
- GitHub Release 列表：`load_remote_releases`
- GitHub token：`load_github_token`

结果写入全局缓存变量，后续任务刷新复用。Tag Push 或 Release Create 成功后
会主动回填对应缓存，避免刚执行完的步骤再查一次 API。

Release 列表缓存包含：

```text
name \x1f tag_name \x1f published_at \x1f draft
```

使用非空白分隔符，保证 Release Name 为空时字段不会串位。

## 8. 恢复与完成判定

### 8.1 可恢复

`release_head_is_resumable` 接受两种情况：

1. HEAD 就是目标 Tag 的提交。
2. Tag 是 HEAD 的祖先，且 `Tag..HEAD` 的净改动只有该版本的 Markdown/SVG。

因此可以恢复：

- 正常的一个 changelog 提交
- 修复统计 SVG 后产生的追加 changelog 提交

如果净改动混入其它文件，就视为新业务提交，不会把它补进旧 Tag。

### 8.2 完整发布

`release_complete` 同时要求：

1. 本地 Tag 存在。
2. 远端 Tag 存在，且指向与本地 Tag 相同的提交。
3. Changelog Markdown/SVG 已提交且干净。
4. Changelog 提交已进入 `origin/<branch>`。
5. 同一 Tag 存在已发布的 GitHub Release。

Draft Release 不算完成，会在任务面板显示为 warning。

## 9. 错误处理

- 可恢复的数据源异常映射为 `unknown`，任务不会被自动执行。
- 需要人工修正的确定异常映射为 `warning`。
- 动作执行失败映射为 `failed`，保留失败消息和详情，下一轮可重试。
- `-y` 模式下动作失败会直接停止发布并返回非零，不再重试。
- 用户跳过映射为 `skipped`，下游级联跳过。
- `task_exec` 失败时把 stderr 保存到 `.git/release-simple-error.log`；
  终端只显示摘要和保存路径，完整错误可再次查看。
- Ctrl-C 在确认行显示取消结果；不在确认行时输出统一中断提示。退出码均为 130。

## 10. Demo

`demo.sh` 使用非线性依赖图：

```text
prepare ─────→ build ─┐
                      ├→ test ─┐
lint ─────────────────┘        ├→ deploy
package ───────────────────────┘
```

`prepare`、`lint`、`package` 没有依赖，用于验证任务框架不要求所有任务都接入
同一条链。`demo.sh` 同时包含模拟业务生命周期、调度与绘制，可通过
`--lang en` 独立验证任务 UI 的英文显示。

## 11. 扩展方式

新增一个普通任务：

```bash
task_define id "Label" "动作描述" [dep...]
```

新增发布任务：

1. 在 `release/tasks.sh` 增加 `task_define` 与 `release_refresh_<id>`。
2. 在 `release/actions.sh` 增加 `release_action_<id>`。
3. 在 `release_tasks_refresh` 中按依赖顺序调用刷新函数。
4. 更新 `ARCHITECTURE.md`；如果改变 agent 约束，再更新 `AGENTS.md`。

不要在调度器里按任务 id 写业务分支。调度器只认识状态和动作函数名。

## 12. 验证矩阵

静态检查：

```bash
bash -n release.sh demo.sh release-simple.d/*/*.sh
/opt/homebrew/bin/bash -n release.sh demo.sh release-simple.d/*/*.sh
shellcheck -x release.sh demo.sh release-simple.d/*/*.sh
git diff --check HEAD
```

UI、语言与依赖图：

```bash
./release.sh --help
./release.sh --lang en --help
./demo.sh --yes
./demo.sh --lang en --yes
```

发布链建议使用临时仓库和假命令覆盖：

- 全新版本
- 已完成版本重入
- 统计 SVG 单独修改后的追加提交
- 本地/远端 Tag hash 不一致
- Draft Release
- 网络查询失败
- 跳过、失败重试、Ctrl-C

不要为了验证而向真实远端推送测试 Tag。
