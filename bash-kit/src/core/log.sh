# @module core/log
# Depends: core/color
# shellcheck shell=bash

# 输出 INFO 级别日志到 stderr。
# 用法: log_info <消息...>
log_info() {
  color_init
  printf '%s[INFO]%s %s\n' "$BASH_KIT_C_CYAN" "$BASH_KIT_C_RESET" "$*" >&2
}

# 输出 SUCCESS 级别日志到 stderr。
# 用法: log_success <消息...>
log_success() {
  color_init
  printf '%s[SUCCESS]%s %s\n' "$BASH_KIT_C_GREEN" "$BASH_KIT_C_RESET" "$*" >&2
}

# 输出 WARN 级别日志到 stderr。
# 用法: log_warn <消息...>
log_warn() {
  color_init
  printf '%s[WARN]%s %s\n' "$BASH_KIT_C_YELLOW" "$BASH_KIT_C_RESET" "$*" >&2
}

# 输出 ERROR 级别日志到 stderr。
# 用法: log_error <消息...>
log_error() {
  color_init
  printf '%s[ERROR]%s %s\n' "$BASH_KIT_C_RED" "$BASH_KIT_C_RESET" "$*" >&2
}

# 输出带步骤图标的日志到 stderr。
# 用法: log_step <消息...>
log_step() {
  color_init
  printf '%s▶ %s%s\n' "$BASH_KIT_C_CYAN" "$*" "$BASH_KIT_C_RESET" >&2
}

# 在 BASH_KIT_LOG_LEVEL 为 debug/trace 时输出 DEBUG 日志。
# 用法: log_debug <消息...>
log_debug() {
  case "${BASH_KIT_LOG_LEVEL:-info}" in
    debug|trace) ;;
    *) return 0 ;;
  esac

  color_init
  printf '%s[DEBUG]%s %s\n' "$BASH_KIT_C_DIM" "$BASH_KIT_C_RESET" "$*" >&2
}

# 输出错误并以指定退出码结束脚本。
# 用法: die [退出码] [消息...]
die() {
  local code=1
  # 第一个参数是纯数字 → 当作退出码
  if [[ "${1:-}" =~ ^[0-9]+$ ]]; then
    code=$1
    shift
  fi
  (($#)) && log_error "$@"
  exit "$code"
}
