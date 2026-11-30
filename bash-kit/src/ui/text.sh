# @module ui/text
# Depends: none
# shellcheck shell=bash

# 清洗终端控制序列，并将结果写入目标变量。
# 用法: ui_text_sanitize_to <目标变量> <文本>
ui_text_sanitize_to() {
  local __ui_text_target="$1" __ui_text_value="${2:-}" __ui_text_before="" __ui_text_rest=""
  local __ui_text_csi_re='^\[[0-9;:?]*[ -/]*[@-~]'

  __ui_text_value="${__ui_text_value//$'\r'/}"
  __ui_text_value="${__ui_text_value//$'\t'/  }"
  __ui_text_value="${__ui_text_value//$'\b'/}"
  __ui_text_value="${__ui_text_value//$'\n'/ }"

  while [[ "$__ui_text_value" == *$'\033'* ]]; do
    __ui_text_before="${__ui_text_value%%$'\033'*}"
    __ui_text_rest="${__ui_text_value#*$'\033'}"

    if [[ "$__ui_text_rest" == "["* ]]; then
      if [[ "$__ui_text_rest" =~ $__ui_text_csi_re ]]; then
        __ui_text_rest="${__ui_text_rest:${#BASH_REMATCH[0]}}"
      else
        __ui_text_rest="${__ui_text_rest:1}"
      fi
    elif [[ "$__ui_text_rest" == "]"* ]]; then
      if [[ "$__ui_text_rest" == *$'\a'* ]]; then
        __ui_text_rest="${__ui_text_rest#*$'\a'}"
      elif [[ "$__ui_text_rest" == *$'\033\\'* ]]; then
        __ui_text_rest="${__ui_text_rest#*$'\033\\'}"
      else
        __ui_text_rest=""
      fi
    elif [[ -n "$__ui_text_rest" ]]; then
      __ui_text_rest="${__ui_text_rest:1}"
    fi

    __ui_text_value="$__ui_text_before$__ui_text_rest"
  done

  printf -v "$__ui_text_target" '%s' "$__ui_text_value"
}

# 清洗终端控制序列并输出结果。
# 用法: ui_text_sanitize <文本>
ui_text_sanitize() {
  local result=""

  ui_text_sanitize_to result "${1:-}"
  printf '%s' "$result"
}

# 计算文本的终端显示宽度，并写入目标变量。
# 用法: ui_text_width_to <目标变量> <文本>
ui_text_width_to() {
  local __ui_text_target="$1" __ui_text_rest="$2" __ui_text_char __ui_text_width=0 __ui_text_char_width

  while [[ -n "$__ui_text_rest" ]]; do
    __ui_text_char="${__ui_text_rest:0:1}"
    __ui_text_rest="${__ui_text_rest:1}"
    case "$__ui_text_char" in
      [[:ascii:]])
        __ui_text_char_width=1
        ;;
      ✓|✗|○|●|·|▶|…|→|←|↑|↓|⌫|│|─|⠋|⠙|⠹|⠸|⠼|⠴|⠦|⠧|⠇|⠏)
        __ui_text_char_width=1
        ;;
      *)
        __ui_text_char_width=2
        ;;
    esac
    __ui_text_width=$((__ui_text_width + __ui_text_char_width))
  done

  printf -v "$__ui_text_target" '%s' "$__ui_text_width"
}

# 按终端显示宽度截断文本，并将结果写入目标变量。
# 用法: ui_text_clip_to <目标变量> <文本> <最大宽度>
ui_text_clip_to() {
  local __ui_text_target="$1" __ui_text_rest="$2" __ui_text_max="$3"
  local __ui_text_output="" __ui_text_char __ui_text_char_width __ui_text_width=0

  ((__ui_text_max > 0)) || {
    printf -v "$__ui_text_target" ''
    return 0
  }

  while [[ -n "$__ui_text_rest" ]]; do
    __ui_text_char="${__ui_text_rest:0:1}"
    __ui_text_rest="${__ui_text_rest:1}"
    case "$__ui_text_char" in
      [[:ascii:]])
        __ui_text_char_width=1
        ;;
      ✓|✗|○|●|·|▶|…|→|←|↑|↓|⌫|│|─|⠋|⠙|⠹|⠸|⠼|⠴|⠦|⠧|⠇|⠏)
        __ui_text_char_width=1
        ;;
      *)
        __ui_text_char_width=2
        ;;
    esac

    if ((__ui_text_width + __ui_text_char_width > __ui_text_max)); then
      if ((__ui_text_width < __ui_text_max)); then
        __ui_text_output+='…'
      else
        __ui_text_output="${__ui_text_output%?}"
        __ui_text_output+='…'
      fi
      break
    fi

    __ui_text_output+="$__ui_text_char"
    __ui_text_width=$((__ui_text_width + __ui_text_char_width))
  done

  printf -v "$__ui_text_target" '%s' "$__ui_text_output"
}

# 截断或补空格使文本恰好占据指定显示宽度。
# 用法: ui_text_fit_to <目标变量> <文本> <宽度>
ui_text_fit_to() {
  local __ui_text_target="$1" __ui_text_text="$2" __ui_text_width="$3"
  local __ui_text_clip="" __ui_text_clip_width __ui_text_padding

  ui_text_clip_to __ui_text_clip "$__ui_text_text" "$__ui_text_width"
  ui_text_width_to __ui_text_clip_width "$__ui_text_clip"
  __ui_text_padding=$((__ui_text_width - __ui_text_clip_width))
  ((__ui_text_padding >= 0)) || __ui_text_padding=0
  printf -v "$__ui_text_target" '%s%*s' "$__ui_text_clip" "$__ui_text_padding" ''
}

# 生成指定长度的水平分隔线，并写入目标变量。
# 用法: ui_text_rule_to <目标变量> <数量>
ui_text_rule_to() {
  local __ui_text_target="$1" __ui_text_count="${2:-0}" __ui_text_output

  [[ "$__ui_text_count" =~ ^[0-9]+$ ]] || __ui_text_count=0
  printf -v __ui_text_output '%*s' "$__ui_text_count" ''
  __ui_text_output="${__ui_text_output// /─}"
  printf -v "$__ui_text_target" '%s' "$__ui_text_output"
}

# 生成指定长度的水平分隔线并输出。
# 用法: ui_text_rule <数量>
ui_text_rule() {
  local result=""

  ui_text_rule_to result "${1:-0}"
  printf '%s' "$result"
}
