# bash-kit 开发与维护指南

本文面向修改 `bash-kit` 库、TUI 组件和构建器的人。目标是保证 API 简单、
构建产物干净，并兼容 macOS Bash 3.2、Linux Bash 5、普通终端与 CI。

## 快速检查

修改后至少执行：

```bash
cd bash-kit

/bin/bash -n src/index.sh
/opt/homebrew/bin/bash -n src/index.sh
shellcheck -x build.sh scripts/*.sh scripts/mreport/*.sh scripts/mreport/core/*.sh \
  scripts/mreport/handlers/*.sh \
  src/index.sh src/core/*.sh src/git/*.sh src/system/*.sh \
  src/ui/*.sh src/ui/*/*.sh

./build.sh scripts/picker-demo.sh
./build.sh scripts/other-demo.sh
./build.sh scripts/tools-demo.sh
./build.sh scripts/mreport/machine_report.sh

git diff --check
```

如果修改了入口脚本、`src/index.sh` 或任一源模块，所有构建产物都要重新生成。

## 不可破坏的契约

### 公共 API

- 简单模块文件中的函数，以及复杂模块 `api.sh` 中的门面，属于对外 API；不要
  无提示地改名或改变参数含义。
- 需要改名时先保留旧函数作为薄别名，再在文档中标记弃用。
- 结果变量也属于 API，例如 `BASH_KIT_SELECTION`、`BASH_KIT_SELECTIONS`、
  `TUI_CONFIRM_KEY`。
- 新增全局变量使用命名空间前缀：`BASH_KIT_`、`TUI_`、`BKS_`。
- 函数入口应重置本次运行的状态，避免第二次调用继承上一次结果。
- 交互组件安装 trap 前必须保存调用方原有 trap，退出时恢复；不能直接
  `trap - EXIT INT TERM HUP` 把宿主脚本的清理逻辑删掉。

### 输出通道

- 库函数的人类可读提示写 stderr。
- 可被调用方消费的结果写 stdout，或写入明确的全局变量。
- TUI 的界面绘制全部写 stderr，不能在 stdout 混入边框、转圈或进度条。
- 失败信息必须包含“哪个操作失败”，不要只返回一个无说明的退出码。

### 退出码

当前约定：

- `0`：成功；
- `1`：用户取消，或普通执行失败；
- `2`：参数错误、环境不满足，例如交互组件没有 TTY；
- 被外部命令继承的退出码：原样返回，不要无故改写成 `1`。

新增交互组件时，在 README 和示例中明确取消与不可用分别返回什么。

## 模块与构建器

### 模块元数据

每个模块文件顶部必须声明：

```bash
# @module ui/example
# Depends: core/color
# shellcheck shell=bash
```

- `@module` 必须与相对 `src/` 的路径一致。
- `# Depends` 只记录直接依赖，方便单独阅读模块；构建器不解析，也不会加载模块。
- `source` 是依赖图的唯一来源，不再维护模块级依赖清单。

公开 API 由文件结构表达：

- 简单模块保持单文件，其中的函数就是公开 API；
- 复杂模块使用 `<component>/api.sh` 对外，`<component>/internal.sh` 对内；
- 入口脚本只 `source src/index.sh`，组件之间只依赖对方的 `api.sh`；
- 内部实现建议使用 `_` 前缀，由同组件的公开门面间接调用；
- 构建器不再维护函数级公开清单，仍按 `source` 调用图裁剪。

例如 `ui/select/api.sh` 只暴露 `list_select`，实际实现和其他内部函数位于
`ui/select/internal.sh`。`src/index.sh` 只加载 `api.sh`。

### 函数格式

构建器按文本边界提取函数，并使用以下格式：

```bash
# 输出示例文本。
# 用法: example_show <文本>
example_show() {
  ...
}
```

每个函数上方必须有一段紧邻定义的中文注释，说明功能和用法。Bash IDE 会收集
函数定义前的连续 `#` 行作为悬停提示；注释和函数之间的空行会中断收集，因此
不能写成：

```bash
# 输出示例文本。

example_show() {
  ...
}
```

结束的 `}` 必须在第 0 列。不要使用：

```bash
example_show()
{
  ...
}
```

也不要依赖动态定义函数，否则构建器无法分析。

### 顶层代码

模块顶层只允许：

- 注释和模块元数据；
- 常量；
- 数组初始化；
- 函数定义。

不要在顶层执行命令、读取文件、启动后台进程或修改终端状态。构建器会把模块
顶层内容复制到产物，副作用会直接泄漏到调用方。

### 函数裁剪

构建器从入口脚本出发，按函数调用关系收集依赖。以下动态调用无法可靠识别：

```bash
eval "$command_name"
"$function_name" "$@"
```

如果必须保留动态调用，可在入口脚本中保留一个明确的调用点，或改成直接调用。
不要用这种写法绕过构建器而后假设产物一定包含目标函数。

函数体内的 heredoc 会按终止符整体保留，其中的 `}` 不会被误判为函数结束。
需要内嵌 Perl、awk 等脚本时，优先使用 heredoc，不要在函数体顶层重复维护函数定义。

函数上方的注释必须紧邻定义。构建器只会把紧邻函数或顶层语句的注释带入产物；
被空行隔开的模块说明、分类标题，以及未选中函数的注释都会被裁掉。

### source 路径

入口和模块的 `source` 路径应使用构建器可解析的变量：

```bash
source "$BASH_KIT_ROOT/src/index.sh"
source "$BASH_KIT_SRC/core/utils.sh"
source "$SCRIPT_DIR/helper.sh"
```

不要使用运行时才计算出来、构建器无法展开的路径。

入口中只用于定位 `source` 的路径变量集中放在一个 `@source-only` 区块：

```bash
# @source-only-start
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BASH_KIT_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
source "$BASH_KIT_ROOT/src/index.sh"
# @source-only-end
```

区块只负责让构建器解析路径，不会复制到产物；不需要为每个 `source` 分别开区块。

## Bash 3.2 兼容性

macOS 自带 `/bin/bash` 是 3.2。以下能力不要使用：

- 关联数组 `declare -A`；
- `mapfile` / `readarray`；
- 大小写转换 `${var,,}`、`${var^^}`；
- nameref `local -n`；
- `${var@Q}` 等 Bash 4+ 参数转换；
- `wait -n`；
- `read -t 0.05` 之类的小数超时。

Bash 3.2 的 `read -t` 只接受整数秒。需要 ESC 键消歧时，使用
`read -n 1 -t 1`，或在可接受的延迟下做输入轮询。

数组可以使用：

```bash
items=()
items+=("one")
printf '%s\n' "${items[0]}"
```

### `read -n 1` 与 Enter

Bash 3.2 + 原始终端模式下，Enter 可能让 `read -n 1` 返回成功但变量为空，
不能把空值直接当作 EOF。当前 TUI 的处理方式是：

- 空字符表示 Enter；
- `read` 非零退出才表示读取失败或中断；
- 信号中断要用单独标志区分，不能误判成确认。

### 算术与 `set -e`

不要在可能返回非零的裸算术表达式上依赖默认行为：

```bash
((counter))
```

优先写成赋值或在条件中使用：

```bash
counter=$((counter + 1))
if ((enabled)); then
  ...
fi
```

## UTF-8、locale 与终端宽度

### 禁止用 `tr` 生成 Unicode 横线

不要这样写：

```bash
printf '%*s' "$width" '' | tr ' ' '─'
```

macOS 的 `tr` 可能正常，PVE 或 GNU `tr` 可能按字节替换，最终生成非法
UTF-8，终端显示为大量 `�`。

统一使用纯 Bash 替换：

```bash
printf -v output '%*s' "$width" ''
output="${output// /─}"
```

当前实现：

- 共享实现：`ui_text_rule`
- 兼容别名：`tui_rule`、`list_select_rule`

文本清洗、显示宽度、截断和补齐统一位于 `src/ui/text/`。公开函数在 `api.sh`，
Unicode/ANSI 引擎在 `width.sh`。`ui_text_*` 保留纯 Bash 快路径供 TUI 高频重绘，
`display_width`、`fit_display` 等使用精确引擎供表格和报告使用。不要在组件内
再复制字符宽度表。

ASCII 进度条可以使用 `tr ' ' '#'` / `tr ' ' '-'`，不要替换为多字节字符。

### locale

中文、emoji 和制表符的宽度计算依赖 UTF-8 locale。推荐运行环境使用：

```bash
export LANG=C.UTF-8
export LC_ALL=C.UTF-8
```

如果环境只有 `en_US.UTF-8`，使用对应可用值。`LC_ALL=C` 下横线字节已经安全，
但字符宽度和截断仍不保证正确。

### 终端宽度

- 不要假设 80 列；
- 中文通常占两列；
- ANSI 颜色不计入宽度；
- 日志输出必须先去除 `\r`、`\b`、ANSI CSI 和换行，再进入 TUI；
- 新增布局后至少测试 80×24 和 54×24 两种终端。

## TUI 开发规范

### 生命周期

`tui_init` 会：

1. 初始化颜色和日志临时文件；
2. 保存终端状态；
3. 进入交替屏幕并隐藏光标；
4. 安装 EXIT / INT / TERM / HUP 清理 trap。

任何新增的终端模式、后台进程或临时文件，都必须在 `tui_cleanup` 或
`tui_interrupt` 中恢复。

不要在 TUI 期间直接修改 `stty` 而忘记恢复。短时读取可以使用
`tui_read_key`，它负责保存和恢复终端状态。

### 渲染布局

- `TUI_LINES` 和 `TUI_COLS` 来自 `stty size`；
- 边框、日志和步骤表都按可视宽度计算；
- 新增固定行区域时，必须同步扣除 `log_height`；
- 当前确认提示占用 `prompt_rows=2`；
- 确认文案和底部快捷键提示都水平居中；
- 所有 Unicode 前的变量使用 `${VAR}`，不要写 `$VAR╭`。Bash 3.2 可能把
  Unicode 字节误并入变量名。

修改 `tui_render` 后，必须实际在 PTY 中检查：

- 左右边框是否对齐；
- 窄终端是否溢出；
- prompt、日志、底部提示的垂直顺序；
- 长中文和长命令是否安全截断。

日志高度不是固定值：

```bash
log_available=$((TUI_LINES - 9 - var_block - step_rows - prompt_rows))
log_height=min(log_available, log_count)
```

- 最少保留 2 行；
- 日志较少时收缩到实际行数，日志较多时填满终端剩余空间；
- 短屏步骤窗口为 6 行，普通屏 8 行，高屏最多 10 行；
- 日志循环和补空行必须使用两个计数，不能循环输出后再次用完整
  `log_height` 补空，否则日志框会变成两倍高度并挤出屏幕。
- `tui_step_row_to` 的前缀、状态和固定间隔合计占 31 列；详情裁剪宽度上限为
  `inner - 32`，间隔为 `inner - 31 - clipped_width`。修改列宽后必须验证每行
  显示宽度严格等于 `inner`。

### 日志查看与性能

TUI 内提供轻量滚动：方向键逐行、`PgUp` / `PgDn` 翻页、滚轮三行，
`Home` / `End` 跳到顶部或恢复跟随。完整日志、搜索和长时间阅读仍用 `v`
交给 `less`。

滚动逻辑本身是纯 Bash，不会新增子进程。性能关键是每帧只处理当前可见日志，
不能回退到全文件扫描，也不能在渲染热路径恢复 `$(...)` 格式化调用。

滚动状态：

- `TUI_LOG_FOLLOW=1`：始终显示最新日志；
- `TUI_LOG_FOLLOW=0`：固定当前视口；
- `TUI_LOG_SCROLL`：从末尾向上的偏移行数；
- `TUI_LOG_VIEW_HEIGHT`：最近一次渲染的日志可视高度；
- `TUI_LOG_LAST_COUNT`：上一次渲染的日志条数，用于暂停跟随后保持视图位置。

鼠标模式：

- 开启 `1000`（按键/滚轮）和 `1006`（SGR 坐标）；
- `ESC [ <64;...M` 映射滚轮上，`65` 映射滚轮下；
- 兼容旧式 `ESC [ M` 三字节鼠标编码；
- 进入 `less` 和 `tui_cleanup` 时必须关闭，退出 `less` 后重新开启。

按键分发由 `tui_handle_key` 处理。方向键、翻页键和滚轮只修改滚动状态，随后
进行一次渲染；`v` 进入完整日志。

`v` 在以下位置都有效：

- `tui_confirm` 等待确认时；
- `tui_run` 的命令执行期间；
- `tui_finish` 完成后等待退出时。

确认框也会先经过 `tui_handle_key`，因此方向键、翻页键和终端转义序列不会被
误当成 `y` / `n` 答案。

### 状态与 trap

- `tui_reset_state` 是每轮运行的唯一重置入口；新增跨函数状态时必须加入这里。
- `tui_save_traps` / `tui_restore_traps` 负责保留宿主脚本的 trap。
- `tui_exit_trap` 只在真正退出时链式执行旧 `EXIT` trap；手动调用
  `tui_cleanup` 时恢复旧 trap。
- `list_select` 使用同名的 `BKS_LIST_*` 实现，新增交互组件应遵循同样模式。

### 步骤确认

`tui_init ... --confirm-steps` 开启框架级逐步确认：

- `run` 执行前调用 `tui_step_confirm`；
- `Enter/y` 执行当前步骤；
- `a` 进入全量执行，后续不再询问；
- `n` 标记 skipped，不执行命令；
- `--yes` 自动确认。

手动任务需要显式调用 `tui_step_confirm <id> <label>`，避免 `task_begin`
在用户选择跳过时仍然执行后续业务代码。

### 增量日志缓存

`tui_render` 不能每次重新读取完整日志文件。当前实现：

- `tui_init` 用 fd 9 打开日志文件；
- `tui_log_cache_refresh` 只读取从未消费的位置开始的新内容；
- `TUI_LOG_CACHE` 保存已清洗的完整日志行；
- `TUI_LOG_PENDING` 保存命令输出最后一段尚无换行的内容；
- `tui_log` 在写入前清洗 ANSI 控制码，缓存行不会在每帧重复 sanitize；
- `tui_export_log` 直接从缓存生成 `less` 可读副本。

不要修改为在 `tui_render` 中再次 `while read <"$TUI_LOG_FILE"`。少量日志时
可能看不出问题，但日志达到数千行后，每次刷新都会变成线性扫描。

### 渲染热路径

`tui_render` 中禁止使用命令替换获取格式化结果，例如：

```bash
content=$(some_render_helper "$text" "$width")
```

每次 `$(...)` 都会创建 shell 子进程。高频刷新时，几十个这类调用会明显放大延迟。
当前约定使用无子进程的 `_to` 版本：

```bash
ui_text_fit_to content "$text" "$width"
ui_text_clip_to clipped "$text" "$width"
ui_text_width_to measured "$text"
ui_text_rule_to rule "$count"
```

这些函数通过 `printf -v` 写入调用方变量。新增渲染组件时应遵守同一模式，并用
`tui_sanitize_to` 代替 `$(tui_sanitize ...)`。
`*_to` 函数的内部局部变量统一使用 `__模块名_` 前缀，不能与调用方传入的
target 变量同名，否则 Bash 动态作用域会把结果写进错误变量。

终端尺寸查询也会启动 `stty` 进程，因此 `tui_term_size` 默认每 10 次渲染才查询
一次，并通过 `SIGWINCH` trap 在窗口尺寸变化时立即失效缓存。不要每次刷新都
无条件调用 `stty size`。

### 颜色初始化

`color_init` 是幂等的：首次调用探测颜色能力，之后只执行一次状态判断并返回。
日志和颜色函数每次调用 `color_init` 不会重复探测 TTY，也不会创建子进程。

macOS Bash 3.2 实测中，已初始化后的额外开销约为 `3µs/次`；普通脚本和 TUI
渲染可以忽略。只有百万级日志循环才值得考虑批量输出或直接复用颜色变量，不要
为了这点开销把 `color_init` 改到模块顶层执行，否则会引入加载副作用并破坏
非 TTY/`NO_COLOR` 行为。

### Bash 3.2 的轮询读键

`read -n 1` 配合 `stty min 0 time 1` 在 Bash 3.2 中不会按 0.1 秒返回，而是
持续阻塞；`read -t 0` 又不会等待随后到达的输入。因此 `tui_poll_byte` 使用
POSIX `dd bs=1 count=1` 直接做一次终端读取，由 termios 的 `VTIME=1` 提供
约 100ms 超时。这是基础系统命令，不引入 Python、Node、Perl 或 GNU 专属参数。

注意：

- `dd` 的输出要加一个非换行哨兵字符，否则 Bash 命令替换会吞掉 Enter 的换行，
  无法区分“按下 Enter”和“超时无输入”；
- 阻塞确认仍使用 `tui_read_key`，不要改成轮询；
- 轮询期间不能再用裸 `read`，否则会卡住命令执行循环；
- 如果未来提高轮询频率，必须同时检查 CPU、终端恢复和 Ctrl-C 行为。

### less 生命周期

进入 `less` 的顺序必须是：

1. 导出去掉 TUI 内部 `\001` 标记的可读日志；
2. 关闭鼠标上报；
3. 显示光标并退出 TUI 的交替屏幕；
4. 恢复进入 TUI 前保存的 `stty`；
5. 用 `less -R` 打开临时文件；
6. 退出后再次恢复 `stty`、进入交替屏幕、重新开启鼠标模式并重绘。

任何一个步骤失败都不能留下备用屏幕、隐藏光标、鼠标上报或原始终端模式。
临时日志文件同时登记到 `TUI_VIEW_FILE`，确保异常退出时由 `tui_cleanup` 删除。

### 状态与步骤

- `task` 只注册步骤；
- `run` 执行命令，并把 stdout/stderr 收进日志区；
- `task_begin` / `task_done` / `task_fail` / `task_skip` 用于手动任务；
- `task_progress` 更新当前行的进度；
- 已注册步骤的 label 和 description 不能在 `run` 时被 id 覆盖；
- dry-run 下不能真正执行命令，但要显示将执行的命令。
- `spinner` 活动期间 `progress_update` 只记录数值，不抢占 spinner 所在行；
  spinner 停止后由下一次进度更新恢复进度条，新增渲染逻辑不得直接切换光标位置。

### 交互确认

`tui_confirm` 的约定：

```bash
tui_confirm "提示文案" 默认键 允许键集合
```

例如：

```bash
tui_confirm "[Deploy]  [Enter/y] 执行  [n] 取消" y yn
case "$TUI_CONFIRM_KEY" in
  y) ... ;;
  n) ... ;;
esac
```

- TUI 模式读取单键，Enter 使用默认键；
- 非 TUI 模式读取一整行；
- 无效键必须在界面内提示，不能退出；
- 按钮文案统一使用 `[Key]`，例如 `[Enter/y]`、`[Ctrl-C]`；
- 确认文案在日志框下方居中，底部提示保持同一中心线。

### 命令执行的限制

`tui_run` 会把子进程 stdout/stderr 重定向到日志文件。因此被 `run` 执行的
函数不能假设 fd 1/2 仍是终端，也不要在函数内部用 `is_tty 2`
判断外层终端。

需要真实交互的命令不要放进 `run`。应先退出 TUI，或单独提供明确的全屏
交互组件。

## 列表选择器维护

`list_select` 是独立组件，不依赖 `ui/tui`；两者只共享无副作用的 `ui/text`：

- 界面写 stderr，结果写 stdout 和相应全局变量；
- stdin 或 stderr 不是 TTY 时返回 `2`，不能阻塞 CI；
- 进入和退出交替屏幕必须成对；
- `Space` / `Tab` 在多选模式下切换当前项并下移；
- 多选没有标记时按 Enter，选择当前项；
- 验证 `Ctrl-C`、`Esc`、模糊过滤、全选和清空；
- 终端信号可能让 `read` 返回空的成功结果，必须用中断标志避免误确认。

如果要把选择器嵌入另一个全屏界面，不要直接叠加第二个交替屏幕；需要先抽出
可复用的绘制层，验证屏幕栈和 trap 生命周期。

## 新增组件流程

### 1. 选择层级

- `core/`：无界面、可被所有模块依赖的基础能力；`boolean.sh` 只放布尔判断，
  临时目录、命令执行与提权工具放 `utils.sh`；
- `ui/`：终端交互、日志、进度、TUI，以及无副作用的文本/宽度工具；
- `system/`：跨平台系统数据抓取；按领域拆成 `os.sh`、`cpu.sh`、
  `runtime.sh`、`memory.sh`、`gpu.sh`、`disk.sh`、`platform.sh`、
  `network.sh`、`ntp.sh`。基础平台判断放在 `os.sh`，DMI 和平台会话信息
  放在 `platform.sh`；报告层只做聚合和展示；
- `git/`：Git 领域操作；
- `scripts/<工具名>/`：具体脚本的业务代码，例如 `scripts/mreport/` 中的配置、
  采集编排、mock 数据、布局、handler 和入口；不要把某个脚本的业务逻辑放进
  `src/`。

通用能力进入 `src/`，具体脚本只保留业务编排。机器报告的通用表格、宽度和
平台抓取可被其他脚本复用，报告字段和展示顺序则留在 `scripts/mreport/`。

不要为了一个脚本把业务逻辑放进 `core/`。

### 2. 建模块和元数据

```bash
# @module ui/example
# Depends: core/color
# shellcheck shell=bash
```

单文件模块的路径必须对应 `src/ui/example.sh`。如果需要区分公开层和内部实现，
改成目录结构：

```text
src/ui/example/
├── api.sh
└── internal.sh
```

此时公开入口放 `api.sh`，内部实现放 `internal.sh`。

### 3. 设计 API

写清楚：

- 参数和默认值；
- 成功、失败、取消的退出码；
- 结果是 stdout、全局变量还是两者都有；
- non-TTY 时的降级行为；
- dry-run 是否生效；
- 重复调用是否安全。

### 4. 命名全局状态

优先在函数内 `local`。必须跨函数共享时使用模块前缀：

```bash
EXAMPLE_ACTIVE=0
EXAMPLE_LAST_ERROR=""
```

不要把状态命名为 `ACTIVE`、`RESULT`、`DATA` 这类容易冲突的通用名称。

### 5. 加入开发入口

在 `src/index.sh` 中注册公开入口：

```bash
source "$BASH_KIT_SRC/ui/example/api.sh"
```

只有简单模块才直接加载 `ui/example.sh`。

开发阶段通过 `src/index.sh` 一次加载全部模块；构建器仍会按实际调用裁剪。

### 6. 添加示例

新增 `scripts/<name>-demo.sh`，至少覆盖：

- 正常路径；
- `--dry-run`（如适用）；
- `--no-tui` 或 non-TTY 路径（如适用）；
- 失败或取消路径；
- 所有公开 API 的最小用法。

### 7. 更新文档

- README 增加用户视角的用法；
- 本文增加维护者注意事项；
- 如果新增跨平台陷阱，写入“已知坑”；
- 不要只写函数名，要给出可运行示例。

### 8. 构建并检查产物

```bash
./build.sh scripts/<name>-demo.sh
./build.sh scripts/<name>-demo.sh /tmp/<name>-demo.sh
```

入口脚本用 `# @BuildOutput dist/<name>-demo.sh` 声明默认输出；省略输出参数时
以仓库根目录为基准解析，显式传入第二个参数时始终覆盖默认值。
构建器在 TTY 下使用 `src/ui/spinner.sh` 显示转圈，非 TTY 时自动跳过动画。

检查构建输出：

- 模块数是否合理；
- 函数数是否异常膨胀；
- 产物中是否还有 `source`；
- 是否误带入 `ui/tui` 等重量模块；
- 是否丢失动态依赖。

## 修改现有组件流程

1. 用 `rg -n '函数名|全局变量名' .` 找全部调用方。
2. 先确定是否属于公共 API。
3. 兼容性修改优先保留旧入口。
4. 公开入口放简单模块文件或复杂模块 `api.sh`；内部实现放 `internal.sh`。
5. 更新所有示例和 README。
6. 重新构建所有受影响产物。
7. 行内模式、TUI 模式、non-TTY、Bash 3.2 各测一遍。
8. 检查终端是否恢复、临时文件是否清理、trap 是否合法。

## 测试清单

### 静态检查

```bash
/bin/bash -n src/index.sh
/opt/homebrew/bin/bash -n src/index.sh
shellcheck -x build.sh scripts/*.sh src/index.sh src/core/*.sh src/ui/*.sh src/ui/*/*.sh src/git/*.sh
shellcheck -x dist/*.sh
git diff --check
```

### 行内与非 TTY

```bash
/bin/bash scripts/tools-demo.sh --dry-run --yes --no-tui
printf '\ny\nn\na\n' | /bin/bash scripts/tools-demo.sh --dry-run --no-tui
/bin/bash scripts/picker-demo.sh </dev/null
```

最后一个应明确报错并返回 `2`，不能挂起。

### PTY

必须在真实 PTY 中测试，不能只看重定向输出：

```bash
/bin/bash scripts/tools-demo.sh --dry-run
/bin/bash scripts/picker-demo.sh
```

逐项检查：

- 边框在 80 列和较窄终端下对齐；
- 转圈持续刷新；
- Enter、y、a、n 和无效键；
- TUI 确认居中和底部提示居中；
- 命令执行期间方向键、翻页键和鼠标滚轮能滚动日志；
- 上滚后新日志不会改变当前视口，`End` / `Esc` 能恢复跟随；
- 命令执行期间按 `v` 能进入/退出 `less` 并回到原 TUI；
- 方向键、翻页键不会改变确认答案；
- `--confirm-steps` 下 `a` 后续不再询问，`n` 不执行且步骤显示跳过；
- Tab / Space 多选；
- 模糊过滤、Esc、Ctrl-C；
- 结束后光标恢复、备用屏幕退出。

### UTF-8 / PVE

```bash
LC_ALL=C /bin/bash -c 'source src/index.sh; ui_text_rule 4' | xxd -g1
```

输出应连续为 `e2 94 80`，即完整的 `─`。连续出现 `e2 e2` 或 `ef bf bd`
说明又引入了字节级多字符替换。

## 已知坑

- Enter 在原始模式下可能表现为空字符，不是 EOF；
- `read -t 0.05` 在 Bash 3.2 不可用；
- `stty min 0 time 1` 后直接 `read -n 1` 仍会阻塞，短超时轮询要用
  `tui_poll_byte`；
- `$VAR╭` 可能被 Bash 3.2 解析成错误变量名，使用 `${VAR}`；
- `tr` 替换成多字节字符在 GNU/macOS 上行为不同；
- TUI 子进程的 fd 2 已不是终端，不能用于 TTY 检测；
- `tui_run` 会把命令输出写入日志，交互式命令不能直接放进去；
- 日志缓存不能退回为每帧全文件扫描，否则大日志下刷新会明显变慢；
- 渲染热路径中的 `$(...)` 会创建子进程，使用 `_to` 变量输出函数；
- 鼠标上报和交替屏幕必须成对关闭，否则 `less` 或退出后的 shell 会收到转义序列；
- 在 `TERM=dumb` 的 PTY 中 `less` 会提示 “terminal is not fully functional”，
  PTY 测试应显式设置 `TERM=xterm-256color`；
- 数组下标和 `${#array[@]}` 在空数组时要特别测试；
- `set -e` 下裸 `((n))` 可能意外退出；
- 终端异常退出后若未恢复 `stty`，下一次输入会表现为“不显示/不回车”；
- 构建器不能识别 `eval` 和变量函数名；
- 未重新构建的 `dist/*.sh` 会掩盖源码修复。

## 发布前检查

- 所有源文件和产物都通过 Bash 3.2 / Bash 5 语法检查；
- ShellCheck 无新增警告；
- 所有入口脚本的 `dist` 产物已重新构建；
- PTY 交互与 non-TTY 降级都验证；
- README 和本文示例可运行；
- `git diff --check` 通过；
- 没有遗留旧目录、旧名称或旧模块引用。
