# @module ui/spinner
# Depends: core/boolean core/color core/utils
# shellcheck shell=bash

BASH_KIT_SPINNER_FRAMES=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
BASH_KIT_SPINNER_PID=""
BASH_KIT_SPINNER_ACTIVE=0
BASH_KIT_SPINNER_STACKED=0

# 启动后台转圈动画，非 TTY 时退化为单行提示。
# 用法: spinner_start [消息]
spinner_start() {
  local message="${1:-处理中...}"

  BASH_KIT_SPINNER_ACTIVE=1
  BASH_KIT_SPINNER_STACKED=0

  if ! is_tty 2; then
    printf '%s...\n' "$message" >&2
    return 0
  fi

  color_init
  if ((${BASH_KIT_PROGRESS_ACTIVE:-0})); then
    printf '\n' >&2
    BASH_KIT_SPINNER_STACKED=1
  fi

  (
    trap 'exit 0' TERM INT
    index=0
    while :; do
      printf '\r%s%s%s %s' \
        "$BASH_KIT_C_CYAN" "${BASH_KIT_SPINNER_FRAMES[$((index % ${#BASH_KIT_SPINNER_FRAMES[@]}))]}" \
        "$BASH_KIT_C_RESET" "$message" >&2
      sleep 0.1
      index=$((index + 1))
    done
  ) &
  BASH_KIT_SPINNER_PID=$!
}

# 停止转圈动画并返回指定退出码。
# 用法: spinner_stop [退出码]
spinner_stop() {
  local status="${1:-0}"

  if ((BASH_KIT_SPINNER_ACTIVE)) && [[ -n "$BASH_KIT_SPINNER_PID" ]]; then
    kill "$BASH_KIT_SPINNER_PID" 2>/dev/null || true
    wait "$BASH_KIT_SPINNER_PID" 2>/dev/null || true
    BASH_KIT_SPINNER_PID=""
    printf '\r\033[K' >&2
    if ((BASH_KIT_SPINNER_STACKED)) && ((${BASH_KIT_PROGRESS_ACTIVE:-0})); then
      printf '\033[1A\r' >&2
    fi
  fi

  BASH_KIT_SPINNER_STACKED=0
  BASH_KIT_SPINNER_ACTIVE=0
  return "$status"
}

# 在执行命令期间显示转圈动画，并透传命令退出码。
# 用法: spinner_run [--dry-run] "<消息>" <命令...>
spinner_run() {
  local message="" status=0 command_text="" dry_run=0

  if [[ "${1:-}" == "--dry-run" ]]; then
    dry_run=1
    shift
  fi

  message="${1:-处理中...}"
  shift || true

  if (($# == 0)); then
    printf 'spinner_run 缺少命令\n' >&2
    return 2
  fi

  command_text_to command_text "$@"
  if ((dry_run)); then
    color_init
    printf '%s[dry-run]%s %s: %s\n' \
      "$BASH_KIT_C_DIM" "$BASH_KIT_C_RESET" "$message" "$command_text" >&2
    return 0
  fi

  spinner_start "$message"
  if "$@"; then
    status=0
  else
    status=$?
  fi
  spinner_stop "$status"
  return "$status"
}
