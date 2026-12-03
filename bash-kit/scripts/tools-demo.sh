#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# bash-kit 完整 TUI 示例
#
# 用法:
#   ./scripts/tools-demo.sh
#   ./scripts/tools-demo.sh --dry-run
#   ./scripts/tools-demo.sh --yes --no-tui
#
# 构建:
#   ./build.sh scripts/tools-demo.sh
#
# @BuildOutput dist/tools-demo.sh
# ---------------------------------------------------------------------------

set -euo pipefail

DEMO_DRY_RUN=0
DEMO_ASSUME_YES=0

# @source-only-start
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BASH_KIT_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
# shellcheck disable=SC1091
source "$BASH_KIT_ROOT/src/index.sh"
# @source-only-end

usage() {
  cat <<'EOF'
用法: tools-demo.sh [选项]

  --dry-run    只展示步骤与命令，不执行
  --yes        跳过每步确认，全部执行
  --no-tui     使用普通行内输出
  -h, --help   显示帮助

每步确认:
  Enter / y    只执行当前步骤
  a            全部剩余步骤不再询问
  n            跳过当前步骤
EOF
}

while (($# > 0)); do
  case "$1" in
    --dry-run) DEMO_DRY_RUN=1 ;;
    --yes) DEMO_ASSUME_YES=1 ;;
    --no-tui) export BASH_KIT_NO_TUI=1 ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf '未知参数: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
  shift
done

demo_inspect() {
  log_info "操作系统: $(platform_os)"
  log_info "Bash 版本: $(platform_bash_version)"
  log_info "CPU 数量: $(platform_cpu_count)"
  log_info "临时目录: $(temp_dir)"
  log_success "TUI 负责终端输出；非 TTY 环境会自动降级"
}

demo_dependencies() {
  local name

  for name in git bash awk sed; do
    if is_available_command "$name"; then
      log_success "is_available_command: $name → $(command -v "$name")"
    else
      log_warn "缺少命令: $name"
    fi
  done

  require_command git >/dev/null
}

demo_wait() {
  local index

  for index in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24; do
    log_info "流式日志 $index/24 · ↑↓/PgUp/PgDn/滚轮浏览，v 查看完整日志"
    sleep 0.04
  done
  sleep 0.4
  log_info "短任务已结束；按 v 可用 less 查看完整日志"
}

demo_root() {
  if is_root; then
    log_success "当前以 root 运行"
  else
    log_info "当前不是 root"
    log_info "需要提权时可调用: as_sudo <command>"
    log_info "需要整个脚本提权时可调用: as_root \"\$@\""
  fi

  if is_available_command sudo; then
    log_success "检测到 sudo"
  else
    log_warn "未检测到 sudo；as_sudo 会给出明确错误"
  fi
}

demo_progress() {
  local current total=5

  task_begin progress "生成 5 个示例条目"
  for current in 1 2 3 4 5; do
    if ((DEMO_DRY_RUN == 0)); then
      sleep 0.5
    fi
    task_progress "$current" "$total" "生成示例条目"
  done
  task_done progress "5/5 已完成"
}

DEMO_TUI_FLAGS=(--confirm-steps)
((DEMO_DRY_RUN)) && DEMO_TUI_FLAGS+=(--dry-run)
((DEMO_ASSUME_YES)) && DEMO_TUI_FLAGS+=(--yes)

tui_init "bash-kit Console" "${DEMO_TUI_FLAGS[@]}"
tui_context "完整工具集示例 · $(basename "$PWD")"
tui_var "MODE" "$(if ((DEMO_DRY_RUN)); then printf 'dry-run'; else printf 'execute'; fi)"
tui_var "BASH" "$(platform_bash_version)"
tui_var "OS" "$(platform_os)"
tui_var "TUI" "$(is_truthy "${BASH_KIT_NO_TUI:-0}" && printf 'off' || printf 'auto')"
tui_var "FLOW" "$(if ((DEMO_ASSUME_YES)); then printf '自动确认'; else printf '逐步确认'; fi)"

task inspect "Inspect" "平台、Bash 与环境信息"
task deps "Dependencies" "is_available_command 与 require_command"
task wait "Logs" "命令转圈、日志滚动与 less 全屏查看"
task progress "Progress" "手动任务与 task_progress"
task root "Root" "root、sudo 与重新执行"
task summary "Summary" "变量与执行结果"

if ! run inspect -- demo_inspect; then
  tui_finish "环境检查失败" 1
  exit 1
fi

if ! run deps -- demo_dependencies; then
  tui_finish "依赖检查失败" 1
  exit 1
fi

if ! run wait -- demo_wait; then
  tui_finish "等待任务失败" 1
  exit 1
fi

if tui_step_confirm progress "Progress"; then
  demo_progress
else
  task_skip progress "用户跳过"
fi

if ! run root -- demo_root; then
  tui_finish "权限检查失败" 1
  exit 1
fi

if tui_step_confirm summary "Summary"; then
  task_begin summary "输出本次示例的变量"
  tui_log i "MODE = $(if ((DEMO_DRY_RUN)); then printf 'dry-run'; else printf 'execute'; fi)"
  tui_log i "OS   = $(platform_os)"
  tui_log i "BASH = $(platform_bash_version)"
  tui_log s "颜色、日志、命令、TUI、spinner、progress、root API 已覆盖"
  task_done summary
else
  task_skip summary "用户跳过"
fi

tui_finish "bash-kit 演示完成"
