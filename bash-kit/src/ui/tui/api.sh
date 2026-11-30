# @module ui/tui/api
# Depends: ui/tui/internal
# shellcheck shell=bash

# shellcheck source-path=SCRIPTDIR
# shellcheck source=internal.sh
source "${BASH_KIT_SRC}/ui/tui/internal.sh"

# 初始化 TUI，重置状态并安装终端清理 trap。
# 用法: tui_init [标题] [--dry-run|--yes|--no-tui|--tui|--confirm-steps]
tui_init() {
  _tui_init "$@"
}

# 设置并显示当前任务上下文。
# 用法: tui_context <上下文...>
tui_context() {
  _tui_context "$@"
}

# 设置或更新 TUI 中展示的变量。
# 用法: tui_var <名称> <值...>
tui_var() {
  _tui_var "$@"
}

# 注册或更新一个步骤。
# 用法: tui_step <id> [标签] [说明]
tui_step() {
  _tui_step "$@"
}

# 执行命令并记录为指定步骤。
# 用法: tui_run <id> [--] <命令...>
tui_run() {
  _tui_run "$@"
}

# 将步骤标记为执行中。
# 用法: tui_step_begin <id> [消息]
tui_step_begin() {
  _tui_step_begin "$@"
}

# 将步骤标记为完成。
# 用法: tui_step_done <id> [消息]
tui_step_done() {
  _tui_step_done "$@"
}

# 将步骤标记为失败。
# 用法: tui_step_fail <id> [消息]
tui_step_fail() {
  _tui_step_fail "$@"
}

# 将步骤标记为跳过。
# 用法: tui_skip <id> [原因]
tui_skip() {
  _tui_skip "$@"
}

# 在 TUI 或普通终端中询问单个按键确认。
# 用法: tui_confirm <提示> [默认键] [允许键]
tui_confirm() {
  _tui_confirm "$@"
}

# 在启用逐步确认时询问是否执行指定步骤。
# 用法: tui_step_confirm <id> [标签]
tui_step_confirm() {
  _tui_step_confirm "$@"
}

# 更新当前步骤的进度和百分比。
# 用法: tui_progress <当前值> <总数> [标签]
tui_progress() {
  _tui_progress "$@"
}

# 以指定类型向 TUI 日志或 stderr 写入消息。
# 用法: tui_log <类型> <消息...>（类型: i/s/w/e/h/c）
tui_log() {
  _tui_log "$@"
}

# 向 TUI 日志写入普通消息。
# 用法: tui_note <消息...>
tui_note() {
  _tui_note "$@"
}

# 向 TUI 日志写入成功消息。
# 用法: tui_success <消息...>
tui_success() {
  _tui_success "$@"
}

# 向 TUI 日志写入警告消息。
# 用法: tui_warn <消息...>
tui_warn() {
  _tui_warn "$@"
}

# 向 TUI 日志写入错误消息。
# 用法: tui_error <消息...>
tui_error() {
  _tui_error "$@"
}

# 结束 TUI 运行，显示耗时并等待退出。
# 用法: tui_finish [消息] [退出码]
tui_finish() {
  _tui_finish "$@"
}

# tui_step 的短别名，用于注册或更新步骤。
# 用法: task <id> [标签] [说明]
task() {
  _task "$@"
}

# tui_run 的短别名，用于执行命令并记录步骤。
# 用法: run <id> [--] <命令...>
run() {
  _run "$@"
}

# tui_step_begin 的短别名。
# 用法: task_begin <id> [消息]
task_begin() {
  _task_begin "$@"
}

# tui_step_done 的短别名。
# 用法: task_done <id> [消息]
task_done() {
  _task_done "$@"
}

# tui_step_fail 的短别名。
# 用法: task_fail <id> [消息]
task_fail() {
  _task_fail "$@"
}

# tui_skip 的短别名。
# 用法: task_skip <id> [原因]
task_skip() {
  _task_skip "$@"
}

# tui_progress 的短别名。
# 用法: task_progress <当前值> <总数> [标签]
task_progress() {
  _task_progress "$@"
}
