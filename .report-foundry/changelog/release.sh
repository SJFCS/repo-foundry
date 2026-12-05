#!/usr/bin/env bash
# Resumable release console: Tag -> Changelog -> Commit -> Push -> GitHub Release.

set -euo pipefail

if [[ "$(uname -s)" == "Darwin" ]] && command -v brew >/dev/null 2>&1; then
  BREW_BASH="$(brew --prefix bash)/bin/bash"
  if [[ -x "$BREW_BASH" && "$BASH" != "$BREW_BASH" ]]; then
    exec "$BREW_BASH" "$0" "$@"
  fi
fi

START_TIME=$SECONDS
ROOT=""
BRANCH=""
HEAD_SHA=""
VERSION_ARG=""
VERSION=""
CURRENT_REF=""
CURRENT_VERSION=""
COMMITS_SINCE=0
TAG=""
LOCAL_REF=""
DIRTY_RESUME=0
REMOTE_STATE=2
CHANGELOG_STATE=0
RELEASE_STATE=2
PUSH_PENDING=1
REMOTE_CACHE_TAG=""
REMOTE_CACHE_STATE=""
RELEASE_CACHE_TAG=""
RELEASE_CACHE_STATE=""
FLOW_VERSION_RESULT=""

UI_MODE="plain"
UI_TUI_ACTIVE=0
UI_RENDER_SUSPENDED=0
UI_LOG_FILE=""
UI_TMP_FILES=()
UI_TEMP_FILE=""
UI_SAVED_STTY=""
UI_TERM_ROWS=24
UI_TERM_COLS=80
UI_CHILD_PID=""
UI_RUNNING_TASK=""
UI_AUTO=0
UI_SPIN_INDEX=0
UI_SPINNER=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
UI_RENDER_LINES=()
UI_PROMPT_KIND="NEXT"
UI_PROMPT_TEXT=""
UI_INPUT=""
UI_CURRENT_STEP="准备发布"
UI_KEY=""
UI_C_RESET=""
UI_C_DIM=""
UI_C_CURRENT=""
UI_C_DONE=""
UI_C_SKIP=""
UI_C_ERROR=""

TASK_IDS=()
TASK_LABELS=()
TASK_DETAILS=()
TASK_STATES=()
TASK_INDEX=-1
GIT_KEYS=()
GIT_VALUES=()

ui_color_init() {
  [[ -t 2 && -z "${NO_COLOR+x}" ]] || return 0
  UI_C_RESET=$'\033[0m'
  UI_C_DIM=$'\033[2m'
  UI_C_CURRENT=$'\033[36m'
  UI_C_DONE=$'\033[32m'
  UI_C_SKIP=$'\033[33m'
  UI_C_ERROR=$'\033[31m'
}

ui_repeat() {
  local char="$1" count="$2" output="" index
  for ((index = 0; index < count; index += 1)); do
    output+="$char"
  done
  printf '%s' "$output"
}

ui_char_width() {
  case "$1" in
    ✓ | ○ | · | ▶ | ■ | … | → | ← | ↑ | ↓ | ⠋ | ⠙ | ⠹ | ⠸ | ⠼ | ⠴ | ⠦ | ⠧ | ⠇ | ⠏ | ╭ | ╮ | ╰ | ╯ | │ | ─ | ┌ | ┐ | └ | ┘)
      UI_CHAR_WIDTH=1
      ;;
    [[:ascii:]]) UI_CHAR_WIDTH=1 ;;
    *) UI_CHAR_WIDTH=2 ;;
  esac
}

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

ui_text_clip() {
  local rest="$1" max="$2" output="" char width=0
  ((max > 0)) || return 0
  while [[ -n "$rest" ]]; do
    char="${rest:0:1}"
    rest="${rest:1}"
    ui_char_width "$char"
    if ((width + UI_CHAR_WIDTH > max)); then
      ((width + 1 <= max)) && output+='…'
      break
    fi
    output+="$char"
    width=$((width + UI_CHAR_WIDTH))
  done
  printf '%s' "$output"
}

ui_text_fit() {
  local text="$1" width="$2" clipped clipped_width padding
  clipped=$(ui_text_clip "$text" "$width")
  clipped_width=$(ui_text_width "$clipped")
  padding=$((width - clipped_width))
  ((padding >= 0)) || padding=0
  printf '%s%*s' "$clipped" "$padding" ''
}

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

ui_term_size() {
  local size
  if [[ -t 2 ]]; then
    size=$(stty size <&2 2>/dev/null || true)
    if [[ "$size" =~ ^([0-9]+)[[:space:]]+([0-9]+)$ ]]; then
      UI_TERM_ROWS="${BASH_REMATCH[1]}"
      UI_TERM_COLS="${BASH_REMATCH[2]}"
    fi
  fi
  ((UI_TERM_ROWS >= 10)) || UI_TERM_ROWS=24
  ((UI_TERM_COLS >= 20)) || UI_TERM_COLS=80
}

ui_make_temp() {
  UI_TEMP_FILE=$(mktemp "${TMPDIR:-/tmp}/release-$1.XXXXXX")
  UI_TMP_FILES+=("$UI_TEMP_FILE")
}

ui_log_open() {
  [[ -n "$UI_LOG_FILE" ]] && return 0
  ui_make_temp log
  UI_LOG_FILE="$UI_TEMP_FILE"
}

ui_touch() {
  ((UI_TUI_ACTIVE)) || return 0
  ((UI_RENDER_SUSPENDED)) && return 0
  [[ "$(type -t ui_render 2>/dev/null)" == "function" ]] || return 0
  ui_render
}

ui_suspend_render() {
  UI_RENDER_SUSPENDED=1
}

ui_resume_render() {
  UI_RENDER_SUSPENDED=0
  ui_touch
}

ui_enter() {
  ((UI_TUI_ACTIVE)) && return 0
  UI_SAVED_STTY=$(stty -g <&2 2>/dev/null || true)
  printf '\033[?1049h\033[?25l\033[?7l\033[H\033[2J' >&2
  UI_TUI_ACTIVE=1
}

ui_leave() {
  ((UI_TUI_ACTIVE)) || return 0
  UI_TUI_ACTIVE=0
  [[ -z "$UI_SAVED_STTY" ]] || stty "$UI_SAVED_STTY" <&2 2>/dev/null || true
  printf '\033[?25h\033[?7h\033[?1049l' >&2
}

ui_cleanup() {
  local file
  ui_leave
  for file in ${UI_TMP_FILES[@]+"${UI_TMP_FILES[@]}"}; do
    [[ ! -e "$file" ]] || rm -f -- "$file"
  done
  UI_TMP_FILES=()
}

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

task_find() {
  local needle="$1" index
  for ((index = 0; index < ${#TASK_IDS[@]}; index += 1)); do
    if [[ "${TASK_IDS[index]}" == "$needle" ]]; then
      TASK_INDEX=$index
      return 0
    fi
  done
  TASK_INDEX=-1
  return 1
}

task_define() {
  local id="$1" label="$2" detail="${3:-}"
  if task_find "$id"; then
    TASK_LABELS[TASK_INDEX]="$label"
    [[ -z "$detail" ]] || TASK_DETAILS[TASK_INDEX]="$detail"
    return 0
  fi
  TASK_IDS+=("$id")
  TASK_LABELS+=("$label")
  TASK_DETAILS+=("$detail")
  TASK_STATES+=("pending")
}

task_set() {
  local id="$1" state="$2" detail="${3:-}" index
  task_find "$id" || {
    task_define "$id" "$id" "$detail"
    task_find "$id" || return 1
  }
  index=$TASK_INDEX
  TASK_STATES[index]="$state"
  [[ -z "$detail" ]] || TASK_DETAILS[index]="$detail"
  case "$state" in
    running)
      UI_RUNNING_TASK="$id"
      UI_CURRENT_STEP="${TASK_LABELS[index]} · ${TASK_DETAILS[index]}"
      ;;
    done)
      [[ "$UI_RUNNING_TASK" == "$id" ]] && UI_RUNNING_TASK=""
      UI_CURRENT_STEP="${TASK_LABELS[index]} · 完成"
      ;;
    stopped | skipped | failed)
      [[ "$UI_RUNNING_TASK" == "$id" ]] && UI_RUNNING_TASK=""
      UI_CURRENT_STEP="${TASK_LABELS[index]} · ${TASK_DETAILS[index]}"
      ;;
  esac
  ui_touch
}

task_start() {
  task_set "$1" running "${2:-}"
}

task_progress() {
  local id="$1" detail="$2"
  task_find "$id" || return 1
  TASK_DETAILS[TASK_INDEX]="$detail"
  [[ "$id" == "$UI_RUNNING_TASK" ]] && UI_CURRENT_STEP="${TASK_LABELS[TASK_INDEX]} · $detail"
  ui_touch
}

task_done() {
  task_set "$1" 'done' "${2:-}"
}

task_stop() {
  task_set "$1" stopped "${2:-操作已停止}"
}

task_skip() {
  task_set "$1" skipped "${2:-用户跳过}"
}

task_fail() {
  task_set "$1" failed "${2:-执行失败}"
}

task_reset() {
  TASK_IDS=()
  TASK_LABELS=()
  TASK_DETAILS=()
  TASK_STATES=()
  TASK_INDEX=-1
  UI_RUNNING_TASK=""
  UI_CURRENT_STEP="准备发布"
  git_view_reset
}

task_prepare_release_tasks() {
  task_reset
  task_define tag "Tag" "等待检查"
  task_define changelog "Changelog" "等待检查"
  task_define commit "Commit" "等待检查"
  task_define push "Push" "等待检查"
  task_define release "Release" "等待检查"
}

git_view_reset() {
  GIT_KEYS=(repo branch upstream worktree)
  GIT_VALUES=("" "" "" "")
}

git_view_set() {
  local key="$1" value="$2" index
  for ((index = 0; index < ${#GIT_KEYS[@]}; index += 1)); do
    if [[ "${GIT_KEYS[index]}" == "$key" ]]; then
      GIT_VALUES[index]="$value"
      return 0
    fi
  done
  GIT_KEYS+=("$key")
  GIT_VALUES+=("$value")
}

ui_section_line() {
  local title=" $1 " width="$2" title_width fill
  title_width=$(ui_text_width "$title")
  fill=$((width - title_width))
  ((fill >= 0)) || fill=0
  printf '%s%s%s%s' "$UI_C_DIM" "$title" "$(ui_repeat '─' "$fill")" "$UI_C_RESET"
}

ui_task_line() {
  local number="$1" index="$2" width="$3"
  local state="${TASK_STATES[index]}" label="${TASK_LABELS[index]}" detail="${TASK_DETAILS[index]}"
  local mark="·" color="$UI_C_DIM" state_text="WAIT" state_color="$UI_C_DIM"
  local label_width label_cell detail_width detail_cell prefix
  case "$state" in
    running)
      mark="${UI_SPINNER[$((UI_SPIN_INDEX % ${#UI_SPINNER[@]}))]}"
      color="$UI_C_CURRENT"
      state_text="RUN"
      state_color="$UI_C_CURRENT"
      ;;
    done)
      mark="✓"
      color="$UI_C_DONE"
      state_text="DONE"
      state_color="$UI_C_DONE"
      ;;
    skipped)
      mark="-"
      color="$UI_C_SKIP"
      state_text="SKIP"
      state_color="$UI_C_SKIP"
      ;;
    stopped)
      mark="!"
      color="$UI_C_SKIP"
      state_text="STOP"
      state_color="$UI_C_SKIP"
      ;;
    failed)
      mark="✗"
      color="$UI_C_ERROR"
      state_text="FAIL"
      state_color="$UI_C_ERROR"
      ;;
  esac
  if ((width >= 54)); then
    label_width=12
  elif ((width >= 38)); then
    label_width=8
  else
    label_width=0
  fi
  printf -v prefix '%02d  ' "$number"
  if ((label_width > 0)); then
    detail_width=$((width - 12 - label_width))
    label_cell=$(ui_text_fit "$label" "$label_width")
  else
    detail_width=$((width - 11))
  fi
  ((detail_width >= 1)) || detail_width=1
  detail_cell=$(ui_text_fit "$detail" "$detail_width")
  printf '%s%s%s' "$UI_C_DIM" "$prefix" "$UI_C_RESET"
  printf '%s%s%s ' "$color" "$mark" "$UI_C_RESET"
  if ((label_width > 0)); then
    printf '%s ' "$label_cell"
  fi
  printf '%s%s%s ' "$UI_C_DIM" "$detail_cell" "$UI_C_RESET"
  printf '%s%s%s' "$state_color" "$state_text" "$UI_C_RESET"
}

ui_git_line() {
  local key="$1" value="$2" width="$3" label_width=8 value_width label_cell value_cell
  value_width=$((width - 9))
  ((value_width >= 1)) || value_width=1
  label_cell=$(ui_text_fit "$key" "$label_width")
  value_cell=$(ui_text_fit "$value" "$value_width")
  printf '%s%s%s %s' "$UI_C_DIM" "$label_cell" "$UI_C_RESET" "$value_cell"
}

ui_load_log_tail() {
  local height="$1" width="$2" start index line
  local -a lines=()
  [[ -n "$UI_LOG_FILE" && -r "$UI_LOG_FILE" ]] || return 0
  while IFS= read -r line || [[ -n "$line" ]]; do
    lines+=("$(ui_text_clean "$line")")
  done < <(tail -n "$((height * 3 + 4))" "$UI_LOG_FILE" 2>/dev/null | tr '\r' '\n')
  start=$((${#lines[@]} - height))
  ((start >= 0)) || start=0
  for ((index = start; index < ${#lines[@]}; index += 1)); do
    UI_RENDER_LINES+=("$(ui_text_fit "  ${lines[index]}" "$width")")
  done
}

ui_render() {
  ((UI_TUI_ACTIVE)) || return 0

  local width height margin indent index line count bottom_lines log_height filler
  local show_git=1 show_log=1 keys action

  ui_term_size
  height=$UI_TERM_ROWS
  width=$((UI_TERM_COLS - 4))
  ((width > 110)) && width=110
  ((width >= 20)) || width=20
  margin=$(((UI_TERM_COLS - width) / 2))
  ((margin >= 0)) || margin=0
  printf -v indent '%*s' "$margin" ''

  ((height < 14)) && show_git=0
  ((height < 20)) && show_log=0

  UI_RENDER_LINES=()
  line=$(ui_text_fit "CURRENT  $UI_CURRENT_STEP" "$width")
  UI_RENDER_LINES+=("$UI_C_CURRENT$line$UI_C_RESET")
  UI_RENDER_LINES+=("$(ui_section_line TASKS "$width")")

  for ((index = 0; index < ${#TASK_IDS[@]}; index += 1)); do
    UI_RENDER_LINES+=("$(ui_task_line "$((index + 1))" "$index" "$width")")
  done

  if ((show_git)); then
    UI_RENDER_LINES+=("$(ui_section_line GIT "$width")")
    for ((index = 0; index < ${#GIT_KEYS[@]}; index += 1)); do
      UI_RENDER_LINES+=("$(ui_git_line "${GIT_KEYS[index]}" "${GIT_VALUES[index]}" "$width")")
    done
  fi

  case "$UI_PROMPT_KIND" in
    ACTION | INPUT) bottom_lines=3 ;;
    *) bottom_lines=2 ;;
  esac
  ((height < 20 && UI_PROMPT_KIND != "NEXT")) && bottom_lines=2

  if ((show_log)); then
    UI_RENDER_LINES+=("$(ui_section_line LOG "$width")")
    log_height=$((height - ${#UI_RENDER_LINES[@]} - bottom_lines))
    ((log_height > 10)) && log_height=10
    ((log_height >= 0)) || log_height=0
    if ((log_height > 0)); then
      ui_load_log_tail "$log_height" "$width"
    fi
  fi

  filler=$((height - ${#UI_RENDER_LINES[@]} - bottom_lines))
  while ((filler > 0)); do
    UI_RENDER_LINES+=("")
    filler=$((filler - 1))
  done

  UI_RENDER_LINES+=("$(ui_section_line NEXT "$width")")
  if ((width >= 58)); then
    keys="Enter 执行 · s 跳过 · a 全部 · q 退出"
  elif ((width >= 40)); then
    keys="Enter 执行 · s 跳过 · q 退出"
  else
    keys="Enter 执行 · s 跳过"
  fi

  case "$UI_PROMPT_KIND" in
    ACTION)
      action=$(ui_text_fit "ACTION  $UI_PROMPT_TEXT" "$width")
      UI_RENDER_LINES+=("$UI_C_CURRENT$action$UI_C_RESET")
      if ((bottom_lines == 3)); then
        UI_RENDER_LINES+=("$UI_C_DIM$(ui_text_fit "KEYS    $keys" "$width")$UI_C_RESET")
      fi
      ;;
    INPUT)
      action=$(ui_text_fit "INPUT   $UI_PROMPT_TEXT" "$width")
      UI_RENDER_LINES+=("$UI_C_CURRENT$action$UI_C_RESET")
      if ((bottom_lines == 3)); then
        UI_RENDER_LINES+=("$UI_C_DIM$(ui_text_fit "KEYS    Enter 确认 · Backspace 删除" "$width")$UI_C_RESET")
      fi
      ;;
    DONE)
      UI_RENDER_LINES+=("$UI_C_DONE$(ui_text_fit "DONE    $UI_PROMPT_TEXT" "$width")$UI_C_RESET")
      ;;
    *)
      if ((UI_AUTO)); then
        UI_RENDER_LINES+=("$UI_C_DIM$(ui_text_fit "NEXT    自动执行中 · Ctrl-C 中断" "$width")$UI_C_RESET")
      else
        UI_RENDER_LINES+=("$UI_C_DIM$(ui_text_fit "NEXT    $keys" "$width")$UI_C_RESET")
      fi
      ;;
  esac

  printf '\033[H' >&2
  for line in ${UI_RENDER_LINES[@]+"${UI_RENDER_LINES[@]}"}; do
    printf '%s%s\033[K\n' "$indent" "$line" >&2
  done
  printf '\033[J\033[?25l' >&2
}

ui_read_key() {
  local saved extra status=0
  UI_KEY=""
  saved=$(stty -g <&2 2>/dev/null || true)
  stty -echo -icanon min 1 time 0 <&2 2>/dev/null || return 2
  IFS= read -r -s -n 1 UI_KEY || status=$?
  if [[ "$UI_KEY" == $'\033' ]]; then
    while IFS= read -r -s -n 1 -t 0.01 extra; do
      UI_KEY+="$extra"
    done
  fi
  [[ -z "$saved" ]] || stty "$saved" <&2 2>/dev/null || true
  return "$status"
}

ui_read_line() {
  local label="$1" default="${2:-}" input="" key=""
  UI_INPUT=""
  if ((! UI_TUI_ACTIVE)); then
    printf '%s%s [%s]: %s' "$UI_C_CURRENT" "$label" "$default" "$UI_C_RESET" >&2
    IFS= read -r input || return 1
    UI_INPUT="${input:-$default}"
    return 0
  fi
  while :; do
    UI_PROMPT_KIND="INPUT"
    UI_PROMPT_TEXT="$label [${default}] $input"
    ui_render
    printf '\033[?25h' >&2
    ui_read_key || key=$'\r'
    key="$UI_KEY"
    case "$key" in
      "" | $'\r' | $'\n') break ;;
      $'\177' | $'\b') input="${input%?}" ;;
      $'\033'*) ;;
      *) input+="$key" ;;
    esac
  done
  UI_PROMPT_KIND="NEXT"
  UI_PROMPT_TEXT=""
  UI_INPUT="${input:-$default}"
  ui_touch
  return 0
}

ui_confirm() {
  local action="$1" key="" answer=""
  ((UI_AUTO)) && return 0

  if ((UI_TUI_ACTIVE)); then
    while :; do
      UI_PROMPT_KIND="ACTION"
      UI_PROMPT_TEXT="$action"
      ui_render
      ui_read_key || return 3
      key="$UI_KEY"
      case "$key" in
        "" | $'\r' | $'\n')
          UI_PROMPT_KIND="NEXT"
          UI_PROMPT_TEXT=""
          return 0
          ;;
        s | S)
          UI_PROMPT_KIND="NEXT"
          UI_PROMPT_TEXT=""
          return 1
          ;;
        a | A)
          UI_AUTO=1
          UI_PROMPT_KIND="NEXT"
          UI_PROMPT_TEXT=""
          return 0
          ;;
        q | Q) return 3 ;;
      esac
    done
  fi

  while :; do
    printf '%s%s%s\n%s[Enter=执行 s=跳过 a=全部 q=退出]%s ' \
      "$UI_C_CURRENT" "$action" "$UI_C_RESET" "$UI_C_DIM" "$UI_C_RESET" >&2
    IFS= read -r answer || return 3
    case "$answer" in
      "") return 0 ;;
      s | S) return 1 ;;
      a | A)
        UI_AUTO=1
        return 0
        ;;
      q | Q) return 3 ;;
    esac
  done
}

ui_start() {
  if [[ "$UI_MODE" == "tui" ]]; then
    ui_log_open
    ui_enter
    ui_touch
  fi
}

ui_run() {
  local task_id="$1" label="$2" start rc=0
  shift 2
  [[ "${1:-}" == "--" ]] && shift

  start=$SECONDS
  task_start "$task_id" "$label"
  if ((UI_TUI_ACTIVE)); then
    UI_CURRENT_STEP="$label"
    ui_touch
    "$@" </dev/null >>"$UI_LOG_FILE" 2>&1 &
    UI_CHILD_PID=$!
    while kill -0 "$UI_CHILD_PID" 2>/dev/null; do
      UI_SPIN_INDEX=$((UI_SPIN_INDEX + 1))
      UI_CURRENT_STEP="$label · $((SECONDS - start))s"
      ui_touch
      sleep 0.1
    done
    if wait "$UI_CHILD_PID"; then
      rc=0
    else
      rc=$?
    fi
    UI_CHILD_PID=""
    UI_SPIN_INDEX=0
    if ((rc == 0)); then
      task_done "$task_id" "$label"
    else
      task_fail "$task_id" "$label 失败（exit $rc）"
    fi
    return "$rc"
  fi

  printf '\n%s[%s]%s %s\n' "$UI_C_CURRENT" "$task_id" "$UI_C_RESET" "$label" >&2
  if "$@" </dev/null 1>&2; then
    task_done "$task_id" "$label"
  else
    rc=$?
    task_fail "$task_id" "$label 失败（exit $rc）"
  fi
  return "$rc"
}

ui_finish() {
  local message="$1" kind="${2:-done}"
  if ((UI_TUI_ACTIVE)); then
    UI_PROMPT_KIND="DONE"
    UI_PROMPT_TEXT="$message · Enter 返回"
    UI_CURRENT_STEP="$message"
    ui_touch
    if ((! UI_AUTO)); then
      while :; do
        ui_read_key || break
        [[ -z "$UI_KEY" || "$UI_KEY" == $'\r' || "$UI_KEY" == $'\n' ]] && break
      done
    fi
    UI_PROMPT_KIND="NEXT"
    UI_PROMPT_TEXT=""
    ui_leave
  fi
  ui_show_result "$kind" "$message"
}

ui_fail() {
  if ((UI_TUI_ACTIVE)); then
    UI_PROMPT_KIND="DONE"
    UI_PROMPT_TEXT="$1 · Enter 返回"
    UI_CURRENT_STEP="$1"
    ui_touch
    ui_read_key || true
    UI_PROMPT_KIND="NEXT"
    UI_PROMPT_TEXT=""
    ui_leave
  fi
  ui_show_result error "$1"
}

flow_require_command() {
  local name missing=()
  for name in "$@"; do
    command -v "$name" >/dev/null 2>&1 || missing+=("$name")
  done
  ((${#missing[@]} == 0)) || flow_die "缺少命令: ${missing[*]}"
}

flow_die() {
  ui_fail "$1"
  exit 1
}

flow_notes_rel() {
  printf 'CHANGELOG/CHANGELOG-%s.md' "$1"
}

flow_stats_rel() {
  printf 'CHANGELOG/assets/stats/CHANGELOG-%s.svg' "$1"
}

flow_has_origin() {
  git remote get-url origin >/dev/null 2>&1
}

flow_repo_name() {
  local url
  url=$(git remote get-url origin 2>/dev/null || true)
  if [[ -z "$url" ]]; then
    basename "$ROOT"
    return
  fi
  url="${url%.git}"
  url="${url%/}"
  case "$url" in
    *://*)
      url="${url#*://}"
      url="${url#*/}"
      ;;
    *:*) url="${url#*:}" ;;
    *) url=$(basename "$url") ;;
  esac
  printf '%s\n' "${url:-local}"
}

flow_latest_release_ref() {
  local tag version
  while IFS= read -r tag; do
    version="${tag#v}"
    if [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]; then
      printf '%s\n' "$tag"
      return 0
    fi
  done < <(git tag --merged HEAD --list --sort=-version:refname)
  return 1
}

flow_tag_ref() {
  local version="$1"
  if git show-ref --verify --quiet "refs/tags/v$version"; then
    printf 'v%s\n' "$version"
    return 0
  fi
  if git show-ref --verify --quiet "refs/tags/$version"; then
    printf '%s\n' "$version"
    return 0
  fi
  return 1
}

flow_remote_tag_state() {
  local tag="$1" status=0
  if [[ "$REMOTE_CACHE_TAG" == "$tag" && -n "$REMOTE_CACHE_STATE" ]]; then
    return "$REMOTE_CACHE_STATE"
  fi
  if ! flow_has_origin; then
    REMOTE_CACHE_TAG="$tag"
    REMOTE_CACHE_STATE=2
    return 2
  fi
  GIT_TERMINAL_PROMPT=0 git -c http.lowSpeedLimit=1 -c http.lowSpeedTime=5 \
    ls-remote --exit-code --tags origin "refs/tags/$tag" >/dev/null 2>&1 || status=$?
  case "$status" in
    0) REMOTE_CACHE_STATE=0 ;;
    2) REMOTE_CACHE_STATE=1 ;;
    *) REMOTE_CACHE_STATE=2 ;;
  esac
  REMOTE_CACHE_TAG="$tag"
  return "$REMOTE_CACHE_STATE"
}

flow_changelog_state() {
  local version="$1" rel path
  rel=$(flow_notes_rel "$version")
  path="$ROOT/$rel"
  [[ -e "$path" ]] || return 0
  if git cat-file -e "HEAD:$rel" 2>/dev/null \
    && git diff --quiet HEAD -- "$rel" 2>/dev/null \
    && [[ -z "$(git status --porcelain=v1 -- "$rel")" ]]; then
    return 2
  fi
  return 1
}

flow_release_state() {
  local tag="$1" status=0
  if [[ "$RELEASE_CACHE_TAG" == "$tag" && -n "$RELEASE_CACHE_STATE" ]]; then
    return "$RELEASE_CACHE_STATE"
  fi
  if ! command -v gh >/dev/null 2>&1; then
    RELEASE_CACHE_TAG="$tag"
    RELEASE_CACHE_STATE=2
    return 2
  fi
  GH_PROMPT_DISABLED=1 gh release view "$tag" >/dev/null 2>&1 || status=$?
  ((status == 0)) && RELEASE_CACHE_STATE=0 || RELEASE_CACHE_STATE=1
  RELEASE_CACHE_TAG="$tag"
  return "$RELEASE_CACHE_STATE"
}

flow_release_complete() {
  local tag state=0
  tag=$(flow_tag_ref "$1") || return 1
  flow_remote_tag_state "$tag" || return 1
  flow_changelog_state "$1" || state=$?
  ((state == 2)) || return 1
  flow_release_state "$tag" || return 1
  return 0
}

flow_branch_push_pending() {
  local ahead
  [[ -n "$BRANCH" ]] || return 0
  git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1 || return 0
  ahead=$(git rev-list --count '@{u}..HEAD' 2>/dev/null) || return 0
  ((ahead > 0))
}

flow_github_token() {
  local token
  if [[ -n "${GITHUB_TOKEN:-}" ]]; then
    printf '%s\n' "$GITHUB_TOKEN"
    return 0
  fi
  flow_require_command gh
  if ! token=$(gh auth token 2>/dev/null) || [[ -z "$token" ]]; then
    flow_die '无法通过 gh 获取 GITHUB_TOKEN，请先执行 gh auth login，或直接设置 GITHUB_TOKEN。'
  fi
  printf '%s\n' "$token"
}

flow_infer_version() {
  local config="$ROOT/.cliff.toml" output err_file token bumped
  flow_require_command git-cliff
  [[ -f "$config" ]] || flow_die "找不到 .cliff.toml 配置: $config"
  token=$(flow_github_token)
  UI_CURRENT_STEP="根据提交推断下一个版本"
  ui_touch
  ui_make_temp cliff
  err_file="$UI_TEMP_FILE"
  if ! output=$(GITHUB_TOKEN="$token" git cliff \
    --config "$config" --bumped-version --use-branch-tags 2>"$err_file"); then
    flow_die "git-cliff 推断版本失败: $(tail -n 1 "$err_file")"
  fi
  output=$(ui_text_clean "$output")
  bumped="${output##*$'\n'}"
  bumped="${bumped%$'\r'}"
  bumped="${bumped#v}"
  [[ "$bumped" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]] \
    || flow_die "git-cliff 返回无效版本: $output"
  FLOW_VERSION_RESULT="$bumped"
}

flow_load_context() {
  BRANCH=$(git symbolic-ref --quiet --short HEAD || true)
  HEAD_SHA=$(git rev-parse --short HEAD)
  CURRENT_REF=$(flow_latest_release_ref) || CURRENT_REF=""
  CURRENT_VERSION="${CURRENT_REF#v}"
  COMMITS_SINCE=0
  [[ -z "$CURRENT_REF" ]] || COMMITS_SINCE=$(git rev-list --count "$CURRENT_REF..HEAD")
  task_prepare_release_tasks
  flow_update_git_view
}

flow_update_git_view() {
  local repo branch_text upstream_text worktree_text ahead behind
  repo=$(flow_repo_name)
  if [[ -n "$BRANCH" ]]; then
    branch_text="$BRANCH · HEAD $HEAD_SHA"
  else
    branch_text="detached HEAD · $HEAD_SHA"
  fi
  if [[ -z "$BRANCH" ]]; then
    upstream_text="不可用（detached HEAD）"
  elif git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
    ahead=$(git rev-list --count '@{u}..HEAD' 2>/dev/null || printf '0')
    behind=$(git rev-list --count 'HEAD..@{u}' 2>/dev/null || printf '0')
    upstream_text="origin/$BRANCH · ahead $ahead · behind $behind"
  else
    upstream_text="未配置 upstream"
  fi
  if ((DIRTY_RESUME)); then
    worktree_text="存在未完成的 changelog"
  elif [[ -n "$(git status --porcelain=v1 --untracked-files=all)" ]]; then
    worktree_text="dirty"
  else
    worktree_text="clean"
  fi
  git_view_set repo "$repo"
  git_view_set branch "$branch_text"
  git_view_set upstream "$upstream_text"
  git_view_set worktree "$worktree_text"
}

flow_check_worktree() {
  local dirty_output line path pending_notes pending_stats only_pending=1
  DIRTY_RESUME=0
  dirty_output=$(git status --porcelain=v1 --untracked-files=all)
  [[ -n "$dirty_output" ]] || return 0
  pending_notes=$(flow_notes_rel "$CURRENT_VERSION")
  pending_stats=$(flow_stats_rel "$CURRENT_VERSION")
  while IFS= read -r line; do
    path="${line:3}"
    path="${path#\"}"
    path="${path%\"}"
    [[ "$path" == "$pending_notes" || "$path" == "$pending_stats" ]] || only_pending=0
  done <<<"$dirty_output"
  if ((! FLOW_INTERACTIVE)) || [[ -z "$CURRENT_REF" ]] || ((only_pending == 0)); then
    flow_die '工作区不干净，请先提交或暂存现有改动。'
  fi
  DIRTY_RESUME=1
  flow_update_git_view
}

flow_validate_version() {
  [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]
}

flow_resolve_version() {
  local suggested="" default_tag="" prompt_label="Release version" input
  VERSION="${VERSION_ARG#v}"
  if [[ -n "$VERSION" ]]; then
    flow_validate_version "$VERSION" || flow_die "版本格式无效: $VERSION"
  elif ((FLOW_INTERACTIVE)) && [[ -n "$CURRENT_REF" ]] \
    && ! flow_release_complete "$CURRENT_VERSION"; then
    VERSION="$CURRENT_VERSION"
  elif [[ -n "$CURRENT_REF" && "$COMMITS_SINCE" == "0" ]]; then
    if flow_release_complete "$CURRENT_VERSION"; then
      ui_finish "当前 HEAD 已与 $CURRENT_REF 一致，没有新提交。" 'done'
      exit 0
    fi
    VERSION="$CURRENT_VERSION"
  else
    if [[ -z "$CURRENT_REF" || "$COMMITS_SINCE" != "0" ]]; then
      flow_infer_version
      suggested="$FLOW_VERSION_RESULT"
    fi
    if [[ -n "$CURRENT_VERSION" && "$suggested" == "$CURRENT_VERSION" ]]; then
      if flow_release_complete "$CURRENT_VERSION"; then
        ui_finish "没有可发布的新提交，当前版本仍是 $CURRENT_REF。" 'done'
        exit 0
      fi
      VERSION="$CURRENT_VERSION"
    elif ((! FLOW_INTERACTIVE)); then
      VERSION="$suggested"
    else
      default_tag="v${suggested:-$CURRENT_VERSION}"
      while :; do
        if ! ui_read_line "$prompt_label (vX.Y.Z)" "$default_tag"; then
          ui_finish "已取消版本选择。" skip
          exit 0
        fi
        input="${UI_INPUT#v}"
        if flow_validate_version "$input"; then
          VERSION="$input"
          break
        fi
        prompt_label="版本格式无效，重新输入"
      done
    fi
  fi
  flow_validate_version "$VERSION" || flow_die "版本格式无效: $VERSION"
  if ((DIRTY_RESUME)) && [[ "$VERSION" != "$CURRENT_VERSION" ]]; then
    flow_die "工作区只允许恢复 $CURRENT_REF 的 changelog，不能创建其他版本。"
  fi
  LOCAL_REF=$(flow_tag_ref "$VERSION") || LOCAL_REF=""
  TAG="${LOCAL_REF:-v$VERSION}"
  git check-ref-format "refs/tags/$TAG" >/dev/null || flow_die "非法 Tag 名称: $TAG"
  flow_update_git_view
}

flow_refresh_tasks() {
  BRANCH=$(git symbolic-ref --quiet --short HEAD || true)
  HEAD_SHA=$(git rev-parse --short HEAD)
  LOCAL_REF=$(flow_tag_ref "$VERSION") || LOCAL_REF=""
  if [[ -n "$LOCAL_REF" ]]; then
    TAG="$LOCAL_REF"
    REMOTE_STATE=0
    flow_remote_tag_state "$TAG" || REMOTE_STATE=$?
    case "$REMOTE_STATE" in
      0) task_set tag 'done' "已同步 $TAG" ;;
      1) task_set tag pending "本地已有，等待推送 $TAG" ;;
      *) task_set tag pending "无法确认远端 $TAG" ;;
    esac
  else
    TAG="v$VERSION"
    REMOTE_STATE=1
    task_set tag pending "创建并推送 $TAG"
  fi

  CHANGELOG_STATE=0
  flow_changelog_state "$VERSION" || CHANGELOG_STATE=$?
  case "$CHANGELOG_STATE" in
    0)
      task_set changelog pending "待生成 $(flow_notes_rel "$VERSION")"
      task_set commit pending "等待 Changelog"
      ;;
    1)
      task_set changelog 'done' "已生成，等待提交"
      task_set commit pending "提交版本文件"
      ;;
    *)
      task_set changelog 'done' "已提交 $(flow_notes_rel "$VERSION")"
      task_set commit 'done' "已提交"
      ;;
  esac

  if [[ -z "$BRANCH" ]]; then
    PUSH_PENDING=1
    task_set push pending "detached HEAD 无法推送"
  elif ! git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
    PUSH_PENDING=1
    task_set push pending "首次推送并设置 upstream"
  elif flow_branch_push_pending; then
    PUSH_PENDING=1
    task_set push pending "推送 $BRANCH"
  else
    PUSH_PENDING=0
    task_set push 'done' "origin/$BRANCH 已同步"
  fi

  if ((REMOTE_STATE != 0)); then
    RELEASE_STATE=1
    task_set release pending "等待远端 Tag"
  else
    RELEASE_STATE=0
    flow_release_state "$TAG" || RELEASE_STATE=$?
    case "$RELEASE_STATE" in
      0) task_set release 'done' "GitHub Release $TAG 已创建" ;;
      1) task_set release pending "创建 GitHub Release $TAG" ;;
      *) task_set release pending "无法确认 GitHub Release $TAG" ;;
    esac
  fi
  flow_update_git_view
}

flow_next_task() {
  if [[ -z "$LOCAL_REF" ]] || ((REMOTE_STATE != 0)); then
    printf 'tag\n'
    return
  fi
  if [[ "$CHANGELOG_STATE" == "0" ]]; then
    printf 'changelog\n'
    return
  fi
  if [[ "$CHANGELOG_STATE" == "1" ]]; then
    printf 'commit\n'
    return
  fi
  if ((PUSH_PENDING)); then
    printf 'push\n'
    return
  fi
  if ((RELEASE_STATE != 0)); then
    printf 'release\n'
    return
  fi
  printf 'done\n'
}

flow_action_label() {
  case "$1" in
    tag)
      if [[ -z "$LOCAL_REF" ]]; then
        printf '创建并推送 annotated Tag %s\n' "$TAG"
      else
        printf '推送已有 Tag %s\n' "$TAG"
      fi
      ;;
    changelog) printf '生成 %s 和统计 SVG\n' "$(flow_notes_rel "$VERSION")" ;;
    commit) printf '提交版本文件并准备推送\n' ;;
    push) printf '推送分支 %s\n' "$BRANCH" ;;
    release) printf '创建 GitHub Release %s\n' "$TAG" ;;
  esac
}

flow_generate_notes() {
  GITHUB_TOKEN="$FLOW_GITHUB_TOKEN" git cliff \
    --config "$ROOT/.cliff.toml" \
    --latest \
    --prepend "$FLOW_NOTES_TMP"
  grep -q '^### ' "$FLOW_NOTES_TMP"
}

flow_install_notes() {
  local notes_file
  notes_file="$ROOT/$(flow_notes_rel "$VERSION")"
  mkdir -p -- "$(dirname -- "$notes_file")"
  chmod 644 "$FLOW_NOTES_TMP"
  mv -- "$FLOW_NOTES_TMP" "$notes_file"
}

flow_action_tag() {
  flow_has_origin || flow_die '未配置 origin remote，无法推送 Tag。'
  if [[ -z "$LOCAL_REF" ]]; then
    ui_run tag "创建 annotated Tag $TAG" -- \
      git tag -a "$TAG" -m "Release $TAG" \
      || flow_die "Tag 创建失败: $TAG"
    LOCAL_REF="$TAG"
  fi
  ui_run tag "推送 Tag $TAG 到 origin" -- \
    git push origin "$TAG" \
    || flow_die "Tag 推送失败: $TAG（可重跑补推）"
  REMOTE_CACHE_TAG="$TAG"
  REMOTE_CACHE_STATE=0
  RELEASE_CACHE_TAG=""
}

flow_action_changelog() {
  local config="$ROOT/.cliff.toml" stats_file
  stats_file="$ROOT/$(flow_stats_rel "$VERSION")"
  flow_require_command git-cliff node
  [[ -n "$BRANCH" ]] || flow_die 'detached HEAD 无法提交 changelog。'
  flow_has_origin || flow_die '未配置 origin remote，无法推送 changelog。'
  [[ -f "$config" ]] || flow_die "找不到 .cliff.toml 配置: $config"

  FLOW_GITHUB_TOKEN=$(flow_github_token)
  ui_make_temp changelog
  FLOW_NOTES_TMP="$UI_TEMP_FILE"
  ui_run changelog "生成 $(flow_notes_rel "$VERSION")" -- \
    flow_generate_notes \
    || flow_die '生成 changelog 失败，或没有可发布的变更。'
  mkdir -p -- "$(dirname -- "$stats_file")"
  ui_run changelog "生成统计 SVG $(flow_stats_rel "$VERSION")" -- \
    node "$ROOT/.report-foundry/changelog/changelog-stats.mjs" \
    --config "$config" --latest --output "$stats_file" \
    || flow_die '生成统计 SVG 失败。'
  ui_run changelog "安装 changelog 文件" -- flow_install_notes \
    || flow_die '写入 changelog 文件失败。'
  FLOW_GITHUB_TOKEN=""
}

flow_action_commit() {
  local notes_rel stats_rel notes_file stats_file
  local -a changed=()
  [[ -n "$BRANCH" ]] || flow_die 'detached HEAD 无法提交版本文件。'
  notes_rel=$(flow_notes_rel "$VERSION")
  stats_rel=$(flow_stats_rel "$VERSION")
  notes_file="$ROOT/$notes_rel"
  stats_file="$ROOT/$stats_rel"
  [[ -f "$notes_file" ]] || flow_die "找不到 changelog 文件: $notes_rel"
  changed=("$notes_rel")
  [[ ! -f "$stats_file" ]] || changed+=("$stats_rel")
  git add -- "${changed[@]}" || flow_die "暂存版本文件失败: $notes_rel"
  if git diff --cached --quiet -- "${changed[@]}"; then
    flow_die "changelog 没有可提交的改动: $notes_rel"
  fi
  ui_run commit "提交 $notes_rel" -- \
    git commit -m "chore(version): 🎉 bump to $TAG" \
    || flow_die '版本提交失败（文件已暂存，可重跑）'
}

flow_action_push() {
  [[ -n "$BRANCH" ]] || flow_die 'detached HEAD 无法推送分支。'
  flow_has_origin || flow_die '未配置 origin remote，无法推送分支。'
  if ! git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
    ui_run push "首次推送 $BRANCH 并设置 upstream" -- \
      git push --set-upstream origin "$BRANCH" \
      || flow_die "分支推送失败: $BRANCH"
  else
    ui_run push "推送分支 $BRANCH" -- \
      git push origin "$BRANCH" \
      || flow_die "分支推送失败: $BRANCH"
  fi
}

flow_action_release() {
  local notes_file
  local -a release_args=()
  notes_file="$ROOT/$(flow_notes_rel "$VERSION")"
  flow_require_command gh
  flow_has_origin || flow_die '未配置 origin remote，无法创建 GitHub Release。'
  gh auth status >/dev/null 2>&1 || flow_die 'gh 尚未登录，请先执行 gh auth login。'
  release_args=(release create "$TAG" --verify-tag --title "$TAG")
  if [[ -f "$notes_file" ]]; then
    release_args+=(--notes-file "$notes_file")
  else
    release_args+=(--generate-notes)
  fi
  ui_run release "创建 GitHub Release $TAG" -- \
    gh "${release_args[@]}" \
    || flow_die "GitHub Release 创建失败: $TAG（可重跑）"
  RELEASE_CACHE_TAG="$TAG"
  RELEASE_CACHE_STATE=0
}

flow_run_action() {
  case "$1" in
    tag) flow_action_tag ;;
    changelog) flow_action_changelog ;;
    commit) flow_action_commit ;;
    push) flow_action_push ;;
    release) flow_action_release ;;
  esac
}

flow_run_noninteractive() {
  if [[ -n "$LOCAL_REF" ]]; then
    ui_finish "Tag 已存在: $TAG；非交互环境不继续。" 'done'
    return
  fi
  TAG="v$VERSION"
  ui_run tag "创建本地 Tag $TAG" -- \
    git tag -a "$TAG" -m "Release $TAG" \
    || flow_die "Tag 创建失败: $TAG"
  ui_finish "已创建本地 Tag: $TAG；跳过推送、changelog 与 Release。" 'done'
}

flow_run() {
  local attempt=0 next_task confirm_rc action
  flow_resolve_version
  if ((FLOW_NONINTERACTIVE)); then
    flow_run_noninteractive
    return
  fi
  while :; do
    attempt=$((attempt + 1))
    ((attempt <= 20)) \
      || flow_die '补全步骤重复执行仍未完成，请检查 Tag、changelog 和 Release 状态。'
    ui_suspend_render
    flow_refresh_tasks
    ui_resume_render
    next_task=$(flow_next_task)
    [[ "$next_task" == "done" ]] && break
    action=$(flow_action_label "$next_task")
    UI_CURRENT_STEP="等待执行 · $action"
    ui_touch
    confirm_rc=0
    ui_confirm "$action" || confirm_rc=$?
    case "$confirm_rc" in
      0) ;;
      1)
        task_skip "$next_task" "用户跳过"
        ui_finish "已暂停：$action；下次运行会继续检测。" skip
        return
        ;;
      *)
        task_stop "$next_task" "用户退出"
        ui_finish "已退出发布流程；已完成步骤会保留。" skip
        return
        ;;
    esac
    flow_run_action "$next_task"
  done
  flow_refresh_tasks
  ui_finish "Release $TAG 完成 · 用时 $((SECONDS - START_TIME))s" 'done'
}

main_error() {
  printf '✗ %s\n' "$*" >&2
  exit 2
}

main_usage() {
  cat <<'EOF'
用法:
  ./.report-foundry/changelog/release.sh [界面选项] [交互选项] [自动化选项] [版本]
  ./.report-foundry/changelog/release.sh --help

界面:
  --tui               尝试全屏控制台；不可交互时回退到行内输出
  --force-tui         强制全屏控制台；没有可用终端时失败
  --no-tui            使用简洁的逐行交互输出

交互:
  --interactive       尝试从 /dev/tty 接管输入；不可用时回退
  --force-interactive 强制接管控制终端；不可用时失败
  --non-interactive   不提问，只创建安全的本地 annotated Tag

自动化:
  -y, --yes, --auto   跳过逐步确认，连续执行剩余步骤

控制台按键:
  Enter  执行当前步骤
  s      跳过当前步骤并暂停
  a      连续执行当前及后续步骤
  q      退出并保留已完成步骤
  Ctrl-C 中断，下次运行继续补全

环境变量:
  NO_COLOR        禁用颜色
  NO_TUI          默认使用行内输出
  GITHUB_TOKEN    优先使用该 Token；未设置时从 gh auth token 读取
EOF
}

main_set_ui_request() {
  if [[ "$MAIN_UI_REQUEST" != "auto" && "$MAIN_UI_REQUEST" != "$1" ]]; then
    main_error "界面参数冲突: --$MAIN_UI_REQUEST 与 --$1"
  fi
  MAIN_UI_REQUEST="$1"
}

main_set_interactive_request() {
  if [[ "$MAIN_INTERACTIVE_REQUEST" != "auto" && "$MAIN_INTERACTIVE_REQUEST" != "$1" ]]; then
    main_error "交互参数冲突: --$MAIN_INTERACTIVE_REQUEST 与 --$1"
  fi
  MAIN_INTERACTIVE_REQUEST="$1"
}

main_parse_args() {
  local version_count=0
  MAIN_UI_REQUEST="auto"
  MAIN_INTERACTIVE_REQUEST="auto"
  MAIN_AUTO=0
  MAIN_VERSION_ARG=""
  while (($# > 0)); do
    case "$1" in
      -h | --help)
        main_usage
        exit 0
        ;;
      --tui) main_set_ui_request tui ;;
      --force-tui) main_set_ui_request force-tui ;;
      --no-tui) main_set_ui_request no-tui ;;
      -i | --interactive) main_set_interactive_request interactive ;;
      --force-interactive) main_set_interactive_request force-interactive ;;
      --non-interactive) main_set_interactive_request non-interactive ;;
      -y | --yes | --auto) MAIN_AUTO=1 ;;
      --)
        shift
        while (($# > 0)); do
          ((version_count == 0)) || main_error '只能指定一个版本。'
          MAIN_VERSION_ARG="$1"
          version_count=1
          shift
        done
        break
        ;;
      -*) main_error "未知选项: $1；使用 --help 查看帮助。" ;;
      *)
        ((version_count == 0)) || main_error '只能指定一个版本。'
        MAIN_VERSION_ARG="$1"
        version_count=1
        ;;
    esac
    shift
  done
}

main_can_use_tui() {
  [[ -t 0 && -t 2 ]] && [[ "${TERM:-}" != "dumb" ]]
}

main_open_tty() {
  { exec 0</dev/tty; } 2>/dev/null
}

main_resolve_modes() {
  local interactive=0 tui=0
  case "$MAIN_INTERACTIVE_REQUEST" in
    non-interactive) interactive=0 ;;
    force-interactive)
      [[ -t 0 ]] || main_open_tty || main_error '--force-interactive 需要可用的控制终端（/dev/tty）。'
      interactive=1
      ;;
    interactive)
      if [[ -t 0 ]]; then
        interactive=1
      elif main_open_tty; then
        interactive=1
      else
        printf '! --interactive 找不到控制终端，回退到非交互模式。\n' >&2
        interactive=0
      fi
      ;;
    *)
      [[ ! -t 0 ]] || interactive=1
      ;;
  esac

  case "$MAIN_UI_REQUEST" in
    no-tui) tui=0 ;;
    tui)
      if ((interactive)) && main_can_use_tui; then
        tui=1
      else
        printf '! --tui 需要可交互的 stdin 和 stderr，已回退到行内输出。\n' >&2
      fi
      ;;
    force-tui)
      [[ "$MAIN_INTERACTIVE_REQUEST" != "non-interactive" ]] \
        || main_error '--force-tui 与 --non-interactive 不能同时使用。'
      if ((! interactive)); then
        main_open_tty || main_error '--force-tui 需要可用的控制终端（/dev/tty）。'
        interactive=1
      fi
      main_can_use_tui || main_error '--force-tui 需要交互式 stdin 和 stderr，当前环境无法满足。'
      tui=1
      ;;
    *)
      if ((interactive)) && main_can_use_tui && [[ -z "${NO_TUI+x}" ]]; then
        tui=1
      fi
      ;;
  esac
  if ((tui)); then
    UI_MODE="tui"
  else
    UI_MODE="plain"
  fi
  FLOW_INTERACTIVE=$interactive
  if ((interactive)); then
    FLOW_NONINTERACTIVE=0
  else
    FLOW_NONINTERACTIVE=1
  fi
  UI_AUTO=$MAIN_AUTO
}

release_cleanup() {
  local status=$?
  ui_cleanup
  return "$status"
}

release_interrupt() {
  trap - INT TERM
  if [[ -n "$UI_CHILD_PID" ]]; then
    kill "$UI_CHILD_PID" 2>/dev/null || true
    wait "$UI_CHILD_PID" 2>/dev/null || true
    UI_CHILD_PID=""
  fi
  if [[ -n "$UI_RUNNING_TASK" ]]; then
    task_stop "$UI_RUNNING_TASK" "操作已中断"
  fi
  ui_cleanup
  printf '\n! 操作已中断；下次运行会继续检测未完成的任务。\n' >&2
  exit 130
}

flow_preflight() {
  flow_load_context
  if [[ -n "$VERSION_ARG" ]]; then
    flow_validate_version "${VERSION_ARG#v}" \
      || flow_die "版本格式无效: $VERSION_ARG"
  fi
  flow_check_worktree
}

main() {
  local root
  main_parse_args "$@"
  ui_color_init
  export GH_PROMPT_DISABLED=1 GIT_TERMINAL_PROMPT=0 GIT_PAGER=cat PAGER=cat NO_COLOR=1
  main_resolve_modes
  trap release_cleanup EXIT
  trap release_interrupt INT TERM
  flow_require_command git
  root=$(git rev-parse --show-toplevel 2>/dev/null) \
    || main_error '当前目录不是 Git 仓库。'
  cd "$root" || main_error "无法进入仓库根目录: $root"
  git rev-parse --verify --quiet HEAD >/dev/null \
    || main_error '仓库还没有任何提交，无法创建 Tag。'
  ROOT="$root"
  VERSION_ARG="$MAIN_VERSION_ARG"
  flow_preflight
  ui_start
  flow_run
}

main "$@"
