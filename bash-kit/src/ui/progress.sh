# @module ui/progress
# Depends: core/boolean core/color
# shellcheck shell=bash

BASH_KIT_PROGRESS_ACTIVE=0
BASH_KIT_PROGRESS_TOTAL=0
BASH_KIT_PROGRESS_CURRENT=0
BASH_KIT_PROGRESS_LABEL=""

# 初始化并显示进度条，非 TTY 时自动禁用。
# 用法: progress_start <总数> [标签]
progress_start() {
  BASH_KIT_PROGRESS_TOTAL="${1:-0}"
  BASH_KIT_PROGRESS_LABEL="${2:-Progress}"
  BASH_KIT_PROGRESS_CURRENT=0
  BASH_KIT_PROGRESS_ACTIVE=1

  if ! is_tty 2; then
    BASH_KIT_PROGRESS_ACTIVE=0
    return 0
  fi

  progress_update 0
}

# 将进度条更新到指定当前值。
# 用法: progress_update [当前值]
progress_update() {
  local current="${1:-0}" total percent filled empty width=24 bar="" filled_text="" empty_text=""

  ((BASH_KIT_PROGRESS_ACTIVE)) || return 0

  total="$BASH_KIT_PROGRESS_TOTAL"
  ((total > 0)) || total=1
  ((current > total)) && current="$total"

  percent=$((current * 100 / total))
  filled=$((percent * width / 100))
  empty=$((width - filled))
  BASH_KIT_PROGRESS_CURRENT="$current"

  if ((${BASH_KIT_SPINNER_ACTIVE:-0})); then
    return 0
  fi

  printf -v filled_text '%*s' "$filled" ''
  printf -v empty_text '%*s' "$empty" ''
  filled_text="${filled_text// /#}"
  empty_text="${empty_text// /-}"
  color_init
  bar="${BASH_KIT_C_GREEN}${filled_text}${BASH_KIT_C_RESET}"
  bar+="${BASH_KIT_C_DIM}${empty_text}${BASH_KIT_C_RESET}"

  printf '\r%s %s %3d%% (%d/%d)' \
    "$BASH_KIT_PROGRESS_LABEL" "$bar" "$percent" "$current" "$total" >&2
}

# 将进度条前进一格。
# 用法: progress_increment
progress_increment() {
  ((BASH_KIT_PROGRESS_ACTIVE)) || return 0
  BASH_KIT_PROGRESS_CURRENT=$((BASH_KIT_PROGRESS_CURRENT + 1))
  progress_update "$BASH_KIT_PROGRESS_CURRENT"
}

# 将进度条填满并结束当前进度显示。
# 用法: progress_finish
progress_finish() {
  ((BASH_KIT_PROGRESS_ACTIVE)) || return 0
  progress_update "$BASH_KIT_PROGRESS_TOTAL"
  printf '\n' >&2
  BASH_KIT_PROGRESS_ACTIVE=0
}
