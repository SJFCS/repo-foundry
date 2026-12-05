# @module release/ui/core
# shellcheck shell=bash
#
# 发布控制台的基础设施：颜色、显示宽度、文本裁剪、临时文件、全屏生命周期。
# 这里不包含发布业务，也不直接渲染任务或 Git 信息。

UI_MODE="plain"
UI_TUI_ACTIVE=0
UI_RENDER_SUSPENDED=0
UI_LOG_FILE=""
UI_TMP_FILES=()
UI_SAVED_STTY=""
UI_TERM_ROWS=24
UI_TERM_COLS=80
UI_CHILD_PID=""

UI_C_RESET=""
UI_C_DIM=""
UI_C_CURRENT=""
UI_C_DONE=""
UI_C_SKIP=""
UI_C_ERROR=""

export UI_MODE UI_CHILD_PID
export UI_C_RESET UI_C_DIM UI_C_CURRENT UI_C_DONE UI_C_SKIP UI_C_ERROR

# 初始化颜色。只在 stderr 是终端且未设置 NO_COLOR 时启用。
# 用法: ui_color_init
ui_color_init() {
  UI_C_RESET="" UI_C_DIM="" UI_C_CURRENT="" UI_C_DONE="" UI_C_SKIP="" UI_C_ERROR=""

  [[ -t 2 && -z "${NO_COLOR+x}" ]] || return 0

  UI_C_RESET=$'\033[0m'
  UI_C_DIM=$'\033[2m'
  UI_C_CURRENT=$'\033[36m'
  UI_C_DONE=$'\033[32m'
  UI_C_SKIP=$'\033[33m'
  UI_C_ERROR=$'\033[31m'
}

# 重复输出单个字符。
# 用法: ui_repeat <字符> <次数>
ui_repeat() {
  local char="$1" count="$2" output="" index

  for ((index = 0; index < count; index += 1)); do
    output+="$char"
  done

  printf '%s' "$output"
}

# 计算单个字符的显示宽度，结果写入 UI_CHAR_WIDTH。
# 用法: ui_char_width <字符>
ui_char_width() {
  case "$1" in
    ✓ | ○ | · | ▶ | ■ | … | → | ← | ↑ | ↓ | ⠋ | ⠙ | ⠹ | ⠸ | ⠼ | ⠴ | ⠦ | ⠧ | ⠇ | ⠏ | ╭ | ╮ | ╰ | ╯ | │ | ─ | ┌ | ┐ | └ | ┘)
      UI_CHAR_WIDTH=1
      ;;
    [[:ascii:]]) UI_CHAR_WIDTH=1 ;;
    *) UI_CHAR_WIDTH=2 ;;
  esac
}

# 计算文本在常见等宽终端中的显示宽度。
# 用法: ui_text_width <文本>
ui_text_width() {
  local rest="$1" char width=0

  while [[ -n "$rest" ]]; do
    char="${rest:0:1}"
    rest="${rest:1}"
    ui_char_width "$char"
    width=$((width + UI_CHAR_WIDTH))
  done

  printf '%s' "$width"
}

# 按显示宽度裁剪文本，超出时添加省略号。
# 用法: ui_text_clip <文本> <最大宽度>
ui_text_clip() {
  local rest="$1" max="$2" output="" char char_width width=0

  ((max > 0)) || return 0

  while [[ -n "$rest" ]]; do
    char="${rest:0:1}"
    rest="${rest:1}"
    ui_char_width "$char"
    char_width=$UI_CHAR_WIDTH

    if ((width + char_width > max)); then
      if ((width + 1 <= max)); then
        output+='…'
      fi
      break
    fi

    output+="$char"
    width=$((width + char_width))
  done

  printf '%s' "$output"
}

# 将文本裁剪或补齐到固定显示宽度。
# 用法: ui_text_fit <文本> <宽度>
ui_text_fit() {
  local text="$1" width="$2" clipped clipped_width padding

  clipped=$(ui_text_clip "$text" "$width")
  clipped_width=$(ui_text_width "$clipped")
  padding=$((width - clipped_width))
  ((padding >= 0)) || padding=0

  printf '%s' "$clipped"
  printf '%*s' "$padding" ''
}

# 清除 ANSI 控制码和会破坏单行布局的字符。
# 用法: ui_text_clean <文本>
ui_text_clean() {
  local text="$1" before rest csi_re='^\[[0-9;:?]*[ -/]*[@-~]'

  text="${text//$'\r'/}"
  text="${text//$'\t'/  }"
  text="${text//$'\b'/}"
  text="${text//$'\v'/ }"
  text="${text//$'\f'/ }"

  while [[ "$text" == *$'\033'* ]]; do
    before="${text%%$'\033'*}"
    rest="${text#*$'\033'}"

    if [[ "$rest" == "["* ]]; then
      if [[ "$rest" =~ $csi_re ]]; then
        rest="${rest:${#BASH_REMATCH[0]}}"
      else
        rest="${rest:1}"
      fi
    elif [[ "$rest" == "]"* ]]; then
      if [[ "$rest" == *$'\a'* ]]; then
        rest="${rest#*$'\a'}"
      elif [[ "$rest" == *$'\033\\'* ]]; then
        rest="${rest#*$'\033\\'}"
      else
        rest=""
      fi
    elif [[ "$rest" == "("* || "$rest" == ")"* || "$rest" == "*"* || "$rest" == "+"* ]]; then
      rest="${rest:2}"
    else
      rest="${rest:1}"
    fi

    text="$before$rest"
  done

  printf '%s' "$text"
}

# 读取当前终端尺寸，失败时使用 80×24。
# 用法: ui_term_size
ui_term_size() {
  local size

  size=""
  if [[ -t 2 ]]; then
    size=$(stty size <&2 2>/dev/null || true)
  fi

  if [[ "$size" =~ ^([0-9]+)[[:space:]]+([0-9]+)$ ]]; then
    UI_TERM_ROWS="${BASH_REMATCH[1]}"
    UI_TERM_COLS="${BASH_REMATCH[2]}"
  fi

  ((UI_TERM_ROWS >= 10)) || UI_TERM_ROWS=24
  ((UI_TERM_COLS >= 20)) || UI_TERM_COLS=80
}

# 在状态变化后请求一次重绘。模块可先暂停渲染以批量更新。
# 用法: ui_touch
ui_touch() {
  ((UI_TUI_ACTIVE)) || return 0
  ((UI_RENDER_SUSPENDED)) && return 0
  [[ "$(type -t ui_render 2>/dev/null)" == "function" ]] || return 0
  ui_render
}

# 暂停自动重绘。
# 用法: ui_suspend_render
ui_suspend_render() {
  UI_RENDER_SUSPENDED=1
}

# 恢复自动重绘并立即刷新。
# 用法: ui_resume_render
ui_resume_render() {
  UI_RENDER_SUSPENDED=0
  ui_touch
}

# 创建临时文件并登记到清理列表。
# 用法: ui_make_temp <前缀>
ui_make_temp() {
  local file

  file=$(mktemp "${TMPDIR:-/tmp}/$1.XXXXXX")
  UI_TMP_FILES+=("$file")
  printf '%s\n' "$file"
}

# 打开 TUI 日志文件。命令输出写这里，提示和状态不写这里。
# 用法: ui_log_open
ui_log_open() {
  [[ -n "$UI_LOG_FILE" ]] && return 0
  UI_LOG_FILE=$(ui_make_temp release-console)
}

# 追加原始日志文本。
# 用法: ui_log_append <文本>
ui_log_append() {
  [[ -n "$UI_LOG_FILE" ]] || return 0
  printf '%s\n' "$*" >>"$UI_LOG_FILE"
}

# 进入备用屏幕。
# 用法: ui_enter
ui_enter() {
  ((UI_TUI_ACTIVE)) && return 0

  UI_SAVED_STTY=$(stty -g <&2 2>/dev/null || true)
  printf '\033[?1049h\033[?25l\033[?7l\033[H\033[2J' >&2
  UI_TUI_ACTIVE=1
}

# 退出备用屏幕并恢复终端状态。
# 用法: ui_leave
ui_leave() {
  ((UI_TUI_ACTIVE)) || return 0

  UI_TUI_ACTIVE=0
  if [[ -n "$UI_SAVED_STTY" ]]; then
    stty "$UI_SAVED_STTY" <&2 2>/dev/null || true
  fi
  printf '\033[?25h\033[?7h\033[?1049l' >&2
}

# 清理终端和临时文件，可重复调用。
# 用法: ui_cleanup
ui_cleanup() {
  local file

  ui_leave
  for file in ${UI_TMP_FILES[@]+"${UI_TMP_FILES[@]}"}; do
    [[ ! -e "$file" ]] || rm -f -- "$file"
  done
  UI_TMP_FILES=()
}

# 向终端输出错误信息。TUI 场景应先退出备用屏幕。
# 用法: ui_show_error <文本>
ui_show_error() {
  ui_leave
  printf '%s✗ %s%s\n' "$UI_C_ERROR" "$*" "$UI_C_RESET" >&2
}

# 输出最终结果。TUI 已退出后调用。
# 用法: ui_show_result <类型> <文本>
ui_show_result() {
  local kind="$1" text="$2" color="$UI_C_CURRENT" mark="·"

  case "$kind" in
    done)
      color="$UI_C_DONE"
      mark="✓"
      ;;
    skip | stopped)
      color="$UI_C_SKIP"
      mark="!"
      ;;
    error)
      color="$UI_C_ERROR"
      mark="✗"
      ;;
  esac

  printf '%s%s %s%s\n' "$color" "$mark" "$text" "$UI_C_RESET" >&2
}
