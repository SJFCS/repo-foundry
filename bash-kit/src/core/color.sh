# @module core/color
# Depends: core/boolean
# shellcheck shell=bash

BASH_KIT_COLOR_READY=0
BASH_KIT_C_RESET=""
BASH_KIT_C_CYAN=""
BASH_KIT_C_GREEN=""
BASH_KIT_C_YELLOW=""
BASH_KIT_C_RED=""
BASH_KIT_C_BLUE=""
BASH_KIT_C_MAGENTA=""
BASH_KIT_C_BOLD=""
BASH_KIT_C_DIM=""

# 初始化颜色变量，遵循 NO_COLOR、BASH_KIT_FORCE_COLOR 和 TTY 检测。
# 用法: color_init
color_init() {
  ((BASH_KIT_COLOR_READY)) && return 0
  BASH_KIT_COLOR_READY=1

  if [[ -n "${NO_COLOR+x}" ]]; then
    return 0
  fi

  if [[ "${BASH_KIT_FORCE_COLOR:-0}" != "1" ]]; then
    if ! is_tty 1 && ! is_tty 2; then
      return 0
    fi
  fi

  BASH_KIT_C_RESET=$'\033[0m'
  BASH_KIT_C_CYAN=$'\033[36m'
  BASH_KIT_C_GREEN=$'\033[32m'
  BASH_KIT_C_YELLOW=$'\033[33m'
  BASH_KIT_C_RED=$'\033[31m'
  BASH_KIT_C_BLUE=$'\033[34m'
  BASH_KIT_C_MAGENTA=$'\033[35m'
  BASH_KIT_C_BOLD=$'\033[1m'
  BASH_KIT_C_DIM=$'\033[2m'
}

# 用青色输出文本。
# 用法: color_cyan <文本...>
color_cyan() {
  color_init
  printf '%s%s%s' "$BASH_KIT_C_CYAN" "$*" "$BASH_KIT_C_RESET"
}

# 用绿色输出文本。
# 用法: color_green <文本...>
color_green() {
  color_init
  printf '%s%s%s' "$BASH_KIT_C_GREEN" "$*" "$BASH_KIT_C_RESET"
}

# 用黄色输出文本。
# 用法: color_yellow <文本...>
color_yellow() {
  color_init
  printf '%s%s%s' "$BASH_KIT_C_YELLOW" "$*" "$BASH_KIT_C_RESET"
}

# 用红色输出文本。
# 用法: color_red <文本...>
color_red() {
  color_init
  printf '%s%s%s' "$BASH_KIT_C_RED" "$*" "$BASH_KIT_C_RESET"
}

# 用蓝色输出文本。
# 用法: color_blue <文本...>
color_blue() {
  color_init
  printf '%s%s%s' "$BASH_KIT_C_BLUE" "$*" "$BASH_KIT_C_RESET"
}

# 用洋红色输出文本。
# 用法: color_magenta <文本...>
color_magenta() {
  color_init
  printf '%s%s%s' "$BASH_KIT_C_MAGENTA" "$*" "$BASH_KIT_C_RESET"
}

# 用粗体输出文本。
# 用法: color_bold <文本...>
color_bold() {
  color_init
  printf '%s%s%s' "$BASH_KIT_C_BOLD" "$*" "$BASH_KIT_C_RESET"
}

# 用暗色输出文本。
# 用法: color_dim <文本...>
color_dim() {
  color_init
  printf '%s%s%s' "$BASH_KIT_C_DIM" "$*" "$BASH_KIT_C_RESET"
}
