# bash-kit

一个面向“无压力接入”的纯 Bash 函数库和构建器。

开发时直接 `source`，保留 IDE、ShellCheck 和 Bash Language Server 的分析能力；
构建时递归解析 `source` 和函数调用关系，把入口脚本编译成独立的 `.sh` 文件，
未使用的库函数不会进入产物。

兼容 macOS 自带 Bash 3.2。

## 为什么自建

现成工具大多解决的是另一类问题：

- `shc`：把脚本编译为二进制，不做函数级裁剪；
- `bashly`：从 YAML 生成 CLI，偏框架和命令定义；
- `shellpack` 等：偏向打包，通常不会根据调用图删除未使用函数；
- `shellcheck` / `shfmt`：分析和格式化，不是构建器。

`bash-kit` 保留原生 Bash 写法，只增加模块元数据和函数级 tree-shaking。

## 目录

```text
bash-kit/
├── src/
│   ├── core/
│   │   ├── boolean.sh
│   │   ├── color.sh
│   │   ├── format.sh
│   │   ├── log.sh
│   │   ├── number.sh
│   │   └── utils.sh
│   ├── git/
│   │   ├── branch.sh
│   │   └── tag.sh
│   ├── system/
│   │   ├── cpu.sh
│   │   ├── disk.sh
│   │   ├── gpu.sh
│   │   ├── memory.sh
│   │   ├── network.sh
│   │   ├── ntp.sh
│   │   ├── os.sh
│   │   ├── platform.sh
│   │   └── runtime.sh
│   ├── ui/
│   │   ├── confirm.sh
│   │   ├── progress.sh
│   │   ├── spinner.sh
│   │   ├── table.sh
│   │   ├── text/
│   │   │   ├── api.sh
│   │   │   ├── internal.sh
│   │   │   └── width.sh
│   │   ├── select/
│   │   │   ├── api.sh
│   │   │   └── internal.sh
│   │   └── tui/
│   │       ├── api.sh
│   │       └── internal.sh
│   └── index.sh
├── scripts/
│   ├── picker-demo.sh
│   ├── other-demo.sh
│   ├── tools-demo.sh
│   └── mreport/
│       ├── machine_report.sh
│       ├── core/
│       └── handlers/
├── dist/
├── DEVELOPMENT.md
└── build.sh
```

## 开发时直接 source

```bash
#!/usr/bin/env bash
set -euo pipefail

BASH_KIT_ROOT=/path/to/bash-kit
source "$BASH_KIT_ROOT/src/index.sh"

log_info "hello"
spinner_run "等待..." sleep 1
```

仓库内的入口脚本通常这样写：

```bash
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BASH_KIT_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
source "$BASH_KIT_ROOT/src/index.sh"
```

开发阶段会加载全部模块；Bash IDE 只索引公开层，复杂组件的内部实现可以从
对应的 `api.sh` 跳转。

### VSCode 补全

安装 **Bash IDE**（`mads-hartmann.bash-ide-vscode`）。仓库根目录的
`.vscode/settings.json` 已启用 `bashIde.includeAllWorkspaceSymbols`，并把
`bashIde.globPattern` 限制到简单模块和复杂组件的 `api.sh`。Bash IDE 只能按
文件过滤符号，因此公开层和内部实现必须分文件。

```bash
code --install-extension mads-hartmann.bash-ide-vscode
```

安装后重新加载窗口，并打开仓库根目录。ShellCheck 负责诊断，Bash IDE 负责
补全、跳转和符号索引；Shellman 只提供片段，不提供函数级语义补全。
入口脚本补全只包含公开层函数；内部实现文件不会进入后台符号索引。详细限制见
[导出机制.md](导出机制.md)。

函数定义上方连续放置的 `#` 注释会被 Bash IDE 作为悬停说明读取。每个函数都应
写明用途和用法；注释与函数定义之间不能有空行。

## 编译成单文件

```bash
cd bash-kit
./build.sh scripts/tools-demo.sh
./build.sh scripts/tools-demo.sh /tmp/custom-tools-demo.sh
```

交互式终端会在 stderr 显示构建转圈动画；非 TTY、CI 或重定向时保持安静。

输出示例：

```text
built .../bash-kit/dist/tools-demo.sh
  modules:   10/22
  functions: 88/235
  size:      57586 bytes
```

产物不包含 `source`，可以直接复制到别的机器运行：

```bash
./dist/tools-demo.sh --dry-run --yes --no-tui
```

维护库、构建器或 TUI 组件前，请先阅读
[DEVELOPMENT.md](DEVELOPMENT.md)。

## 模块元数据

```bash
# @module git/tag
# Depends: core/log core/utils git/branch

# 入口脚本：
# @BuildOutput dist/tools-demo.sh
```

- `@module`：逻辑模块名，用于显示和路径校验；
- `# Depends`：直接依赖的阅读提示，不参与构建，也不会自动加载模块。
- `@BuildOutput`：入口脚本的默认输出路径；相对路径以仓库根目录为基准，第二个
  命令行参数可以覆盖它。

`source` 是依赖图的唯一来源，不再维护额外的模块依赖清单。

### 公开层规则

- 简单模块保持单文件，文件中的函数就是公开 API。
- 复杂模块使用 `api.sh` 暴露稳定入口，`internal.sh` 放内部实现。
- `src/index.sh` 只加载简单模块或复杂模块的 `api.sh`。
- 入口脚本和其他组件不得直接依赖复杂模块的 `internal.sh`。
- 公开函数间接调用的内部函数仍会沿调用图自动打包。
- 内部实现函数建议使用 `_` 前缀；文件名本身才是补全隔离的边界。

例如 `tui/api.sh` 暴露 `tui_run`、`run` 等入口，实际实现位于
`tui/internal.sh`；`ui/text` 是简单模块，其中的共享文本函数可直接调用。

## 函数级裁剪

构建器会：

1. 解析入口脚本中的 `source`；
2. 扫描入口脚本实际调用的函数名；
3. 扫描被包含函数体，继续收集传递调用；
4. 只输出被调用到的库函数和对应模块的顶层变量。

例如 `tools-demo.sh` 使用 TUI、confirm、log，但没有使用 `list_select` 和
`git_create_tag`，最终产物中不会出现它们。

为了让函数边界可可靠提取，库函数请采用以下格式：

```bash
# 输出示例文本。
# 用法: foo <文本>
foo() {
  ...
}
```

函数起始行以 `foo() {` 或 `function foo {` 开头，结束的 `}` 放在第 0 列。
函数上方的注释必须紧邻函数定义，中间不能有空行；第一行说明功能，第二行以
`# 用法: 函数名 <参数...>` 说明调用方式。

## 常用模块

### 日志与颜色

```bash
color_init
log_info "info"
log_success "done"
log_warn "warning"
log_error "failed"
die "fatal"

color_cyan "cyan"
color_green "green"
color_yellow "yellow"
color_red "red"
```

颜色会自动遵守 `NO_COLOR`，也可以设置 `BASH_KIT_FORCE_COLOR=1`。

TUI 横线由 Bash 直接生成，不经过 `tr`。因此在 PVE、最小化 Linux 或
`LC_ALL=C` 环境下也不会把 `─` 拆成非法 UTF-8 字节。

### 命令检查与 dry-run

```bash
if is_available_command git; then
  log_info "git found"
fi

require_command git
run_command rm -f cache.tmp
run_command --dry-run rm -f cache.tmp
```

`run_command --dry-run` 只打印命令，不执行；不传 flag 时正常执行。
`is_truthy` 统一处理 `1/true/yes/on`，`command_text` 负责安全展示命令。
展示信息写 stderr，不污染 stdout 结果。

### Spinner

```bash
spinner_run "下载依赖" sleep 1
spinner_run --dry-run "下载依赖" sleep 1

spinner_start "处理中"
long_task
spinner_stop $?
```

非 TTY 环境会降级为普通文本。

### Progress

```bash
progress_start 10 "Build"
for i in 1 2 3 4 5 6 7 8 9 10; do
  do_work "$i"
  progress_update "$i"
done
progress_finish
```

非 TTY 环境不输出进度条，避免污染 CI 日志。

进度条显示期间可以启动 spinner：spinner 会另起一行，动画期间进度值仍会记录但
暂不重绘；spinner 停止后，下一次 `progress_update` 或 `progress_finish` 会用
最新进度恢复进度条。不要手工打印 `\r` 或光标移动序列来同时刷新两者。

### 列表选择器

纯 Bash 实现的交互式选择器，不依赖 `fzf`：

```bash
list_select --title "选择部署环境" -- \
  "Production 生产环境" \
  "Staging 预发布环境" \
  "Development 开发环境"

printf '选中: %s\n' "$BASH_KIT_SELECTION"
```

多选模式：

```bash
list_select --multi --title "选择发布组件" -- \
  "api 接口服务" \
  "worker 后台任务" \
  "web 前端站点"

for item in "${BASH_KIT_SELECTIONS[@]}"; do
  printf '选中: %s\n' "$item"
done
```

- 输入字符会实时进行模糊匹配，支持多字符子序列匹配；
- `↑` / `↓` 或 `Ctrl-P` / `Ctrl-N` 移动；
- `Enter` 确认，`Esc` / `Ctrl-C` 取消；
- 多选时 `Space` / `Tab` 切换并下移，`Ctrl-A` 全选当前结果，
  `Ctrl-D` 清空选择；
- 单选结果写入 `BASH_KIT_SELECTION`，多选结果写入数组
  `BASH_KIT_SELECTIONS`；
- 同时把结果按行输出到 stdout，界面绘制全部走 stderr。

选择器会自动进入并退出交替屏幕。stdin 或 stderr 不是 TTY 时返回 `2`，
不会阻塞 CI。

### 确认

```bash
confirm "继续部署?" N || exit 0
confirm "覆盖文件?" N
```

### 平台判断与系统工具

```bash
# 布尔判断
is_root
is_macos
is_linux
is_available_command git

# 系统信息与提权
platform_os
platform_bash_version
platform_cpu_count
temp_dir
as_sudo install -m 755 app /usr/local/bin/app
as_root "$@"
```

`core/boolean.sh` 只包含无副作用的布尔判断；系统信息查询位于
`src/system/os.sh`；临时目录、命令执行与提权等通用工具位于 `core/utils.sh`。

### TUI

```bash
tui_init "Deploy Console" --confirm-steps
tui_context "demo · $(pwd)"
tui_var "ENV" "staging"

tui_step build "Build" "编译项目"
tui_step deploy "Deploy" "发布产物"

tui_run build make build
tui_run deploy -- ./deploy.sh --env staging

tui_finish "全部完成"
```

`--confirm-steps` 让每个 `run` 在执行前统一询问：`Enter/y` 执行当前步骤，
`a` 执行全部剩余步骤，`n` 跳过。也可以设置
`BASH_KIT_TUI_CONFIRM_STEPS=1`。`--yes` 自动确认。

也可以使用更短的 `task` / `run` 别名，并混合手动任务：

```bash
task install "Install" "安装依赖"
task test "Test" "运行测试"
task publish "Publish" "发布产物"

run install -- npm install
run test -- npm test

task_begin publish "上传 10 个文件"
for current in 1 2 3 4 5 6 7 8 9 10; do
  upload_file "$current"
  task_progress "$current" 10 "上传产物"
done
task_done publish

tui_finish "全部完成"
```

`task` 注册步骤，`run` 执行步骤并显示转圈；手动逻辑可用 `task_begin`、
`task_progress`、`task_done`、`task_fail` 和 `task_skip`。
`task` / `run` 是方便入口；如果宿主脚本已有同名函数，可改用 `tui_step` /
`tui_run`，其他公开 TUI API 都带 `tui_` 前缀。
`task_progress` 在 TUI 中会更新当前步骤与百分比，不会破坏边框；非 TUI 模式
会降级成同一行的进度文本。
`tui_run` 会记录执行命令，并把命令输出收进日志区。
`tui_init --dry-run` 时只展示 `run` 的命令，不执行。

日志区支持实时浏览，命令执行期间也可以操作：

- 日志框高度按终端剩余空间和实际日志行数自适应，不再固定最多 8 行；
- `↑` / `↓` 逐行滚动，`PgUp` / `PgDn` 翻页，鼠标滚轮一次滚动 3 行；
- `Home` 跳到最早日志，`End` 或 `Esc` 恢复跟随末尾；
- 上滚后自动暂停跟随，新日志不会把视图强行拉回底部；
- `v` 打开 `less -R` 查看完整日志，按 `q` 退出后回到原 TUI；
- 没有 `less` 时退回 `more`，两者都没有时仍可使用内置滚动；
- 日志框标题会显示“跟随末尾”或当前可视区行号；
- 日志采用增量缓存，滚动时不会重新扫描完整历史文件。

TUI 内确认提示显示在日志框下方并水平居中，支持单键交互：

```bash
tui_confirm "部署到生产环境?  y 确认  n 取消" y yn
case "$TUI_CONFIRM_KEY" in
  y) deploy ;;
  n) log_warn "已取消" ;;
esac
```

TUI 模式下直接按键，无需回车；按 Enter 使用第二个参数作为默认键。
非 TUI 模式自动降级为普通行输入。第三个参数声明允许的按键集合。
自动逐步确认可只写 `tui_init "Console" --confirm-steps`；手动任务需要自行
调用 `tui_step_confirm <id> <label>`，它同样遵守 `a` / `n` 和全局确认状态。

### Git

```bash
git_current_branch
git_default_branch
git_require_clean
git_latest_tag
git_create_tag v1.2.3 "Release v1.2.3"
git_push_tag v1.2.3
git_create_tag --dry-run v1.2.3 "Release v1.2.3"
```

`git_create_tag`、`git_push_tag`、`git_push_branch` 支持 `--dry-run`
作为第一个参数，只展示将要执行的 Git 命令。

### 机器报告

机器报告采用“通用能力 + 报告业务”分层：

- UI、显示宽度、表格、数值格式和平台抓取位于 `src/`；
- 配置、采集编排、mock 数据、布局、handler 和入口位于 `scripts/mreport/`。

```bash
./scripts/mreport/machine_report.sh
REPORT_MOCK_ENABLED=1 ./scripts/mreport/machine_report.sh
./build.sh scripts/mreport/machine_report.sh
./build.sh scripts/mreport/machine_report.sh /tmp/machine_report.sh
./dist/machine_report.sh
```

OS、CPU、运行时间、内存、GPU、磁盘、DMI、网络和 NTP 等采集能力位于
`src/system/`。`scripts/mreport/core/collect.sh` 只负责把通用采集结果聚合成
报告字段；`core/mock.sh` 提供稳定演示数据；`handlers/` 负责展示行，
`core/` 其余模块负责配置、布局和渲染。
新增 handler 后，在 `scripts/mreport/machine_report.sh` 的
`machine_report_run` 中按顺序显式调用。
`REPORT_PROFILE=1` 会把各阶段耗时写入 stderr，`NO_COLOR=1` 可关闭颜色。

## 组合约定

- 完整库入口是 `src/index.sh`；构建器仍会裁掉未调用的函数。
- TUI 和 `list_select` 会保存并恢复调用方原有的 `EXIT` / `INT` / `TERM` /
  `HUP` trap；TUI 还会恢复 `WINCH`。
- `tui_init` 每次都会清空上一轮的步骤、变量和日志状态，不会继承旧运行结果。
- 不要把 TUI 与 `list_select` 直接嵌套；两者都会接管交替屏幕和原始终端。
- 结果变量、确认按键和选择结果都属于公开契约，调用前不要依赖旧值。

## 示例

```bash
./scripts/picker-demo.sh
./scripts/tools-demo.sh
./scripts/tools-demo.sh --dry-run
./scripts/tools-demo.sh --yes --no-tui
REPORT_MOCK_ENABLED=1 ./scripts/mreport/machine_report.sh
```

`tools-demo.sh` 是完整的 TUI 进度示例，覆盖变量区、步骤表、执行日志、
命令转圈、手动进度、dry-run、颜色、依赖检测、平台信息和 root/sudo。
每个步骤执行前会询问：`Enter` / `y` 只执行当前步骤，`a` 全部执行且不再询问，
`n` 跳过当前步骤；`--yes` 等价于一开始就选择全部执行。

构建四个入口：

```bash
./build.sh scripts/picker-demo.sh
./build.sh scripts/other-demo.sh
./build.sh scripts/tools-demo.sh
./build.sh scripts/mreport/machine_report.sh
```

## 构建限制

- 入口脚本会完整保留；裁剪主要针对被 `source` 的模块函数；
- 动态调用（`eval`、`"$func"`、字符串拼命令）无法静态识别；
- 有动态调用的函数，建议在入口脚本中保留一个明确的调用点，或改为直接调用；
- 函数体内的 heredoc 会被完整保留，其中的 `}` 不会被误判为函数结束；
- 注释只跟随紧邻的函数或顶层语句；被空行隔开的分类标题和未选中函数的说明
  不会进入产物；
- `source` 路径建议使用 `$BASH_KIT_ROOT`、`$BASH_KIT_SRC`、`$SCRIPT_DIR` 等
  可解析变量；
- 仅用于源码入口定位的变量可放入 `# @source-only-start` /
  `# @source-only-end` 区块；一个入口集中放一段即可，构建时不会复制到产物；
- 模块顶层应只放常量、数组和函数定义，避免在执行时产生副作用。
