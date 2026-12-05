# @module release/ui/screen
# shellcheck shell=bash
#
# 无边框控制台的渲染、按键确认、底部输入和命令执行。

UI_REPO_LINE=""
UI_CURRENT_STEP="准备发布"
UI_PROMPT_KIND="NEXT"
UI_PROMPT_TEXT=""
UI_INPUT=""
UI_AUTO=0
UI_SPIN_INDEX=0
UI_SPINNER=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
UI_RENDER_LINES=()

export UI_INPUT UI_REPO_LINE

# 启动控制台。plain 模式不接管屏幕。
# 用法: ui_start
ui_start() {
  if [[ "$UI_MODE" == "tui" ]]; then
    ui_log_open
    ui_enter
    ui_touch
  fi
}

# 向渲染缓冲追加一行。
# 用法: ui_append_line <文本>
ui_append_line() {
  UI_RENDER_LINES+=("$1")
}

# 生成无侧边框的分区标题。
# 用法: ui_section_line <标题> <宽度>
ui_section_line() {
  local title=" $1 " width="$2" title_width fill

  title_width=$(ui_text_width "$title")
  fill=$((width - title_width))
  ((fill >= 0)) || fill=0

  printf '%s%s%s%s' "$UI_C_DIM" "$title" "$(ui_repeat '─' "$fill")" "$UI_C_RESET"
}

# 生成一个任务行。
# 用法: ui_task_line <序号> <任务下标> <宽度>
ui_task_line() {
  local number="$1" index="$2" width="$3"
  local state="${TASK_STATES[index]}" label="${TASK_LABELS[index]}" detail="${TASK_DETAILS[index]}"
  local mark="·" color="$UI_C_DIM" state_text="WAIT" state_color="$UI_C_DIM"
  local prefix label_width=12 label_cell detail_width detail_cell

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

  ((width >= 52)) || label_width=7
  ((width >= 34)) || label_width=0

  printf -v prefix '%02d  ' "$number"
  label_cell=$(ui_text_fit "$label" "$label_width")
  detail_width=$((width - 4 - 2 - label_width - 5))
  ((detail_width >= 0)) || detail_width=0
  detail_cell=$(ui_text_fit "$detail" "$detail_width")

  printf '%s%s%s%s%s %s%s%s%s %s%s%s' \
    "$UI_C_DIM" "$prefix" "$UI_C_RESET" \
    "$color" "$mark" "$UI_C_RESET" \
    "$label_cell" "$UI_C_DIM" "$detail_cell" "$UI_C_RESET" \
    "$state_color" "$state_text$UI_C_RESET"
}

# 生成一个 Git 信息行。
# 用法: ui_git_line <名称> <值> <宽度>
ui_git_line() {
  local key="$1" value="$2" width="$3" label_width=9
  local label value_width value_cell

  ((width >= 44)) || label_width=7
  label=$(ui_text_fit "$key" "$label_width")
  value_width=$((width - label_width))
  ((value_width >= 0)) || value_width=0
  value_cell=$(ui_text_fit "$value" "$value_width")

  printf '%s%s%s%s' "$UI_C_DIM" "$label" "$UI_C_RESET" "$value_cell"
}

# 收集日志文件末尾若干行，清理控制字符并裁剪到窗格宽度。
# 用法: ui_load_log_tail <行数> <宽度>
ui_load_log_tail() {
  local height="$1" width="$2" line start
  local -a lines=()

  [[ -n "$UI_LOG_FILE" && -r "$UI_LOG_FILE" ]] || return 0

  while IFS= read -r line || [[ -n "$line" ]]; do
    lines+=("$(ui_text_clean "$line")")
  done < <(tail -n "$((height * 3 + 4))" "$UI_LOG_FILE" 2>/dev/null | tr '\r' '\n')

  start=$((${#lines[@]} - height))
  ((start >= 0)) || start=0

  for ((line = start; line < ${#lines[@]}; line += 1)); do
    UI_RENDER_LINES+=("$(ui_text_clip "  ${lines[line]}" "$width")")
  done
}

# 渲染完整控制台。
# 用法: ui_render
ui_render() {
  ((UI_TUI_ACTIVE)) || return 0

  local width height margin indent line index task_count git_count
  local show_git=1 show_log=1 log_height fixed bottom_lines log_before
  local footer_text footer keys_text filler
  local task_limit small_layout=0

  ui_term_size
  height=$UI_TERM_ROWS
  width=$((UI_TERM_COLS - 4))
  ((width > 110)) && width=110
  ((width >= 20)) || width=$UI_TERM_COLS
  ((width >= 20)) || width=20
  margin=$(((UI_TERM_COLS - width) / 2))
  ((margin >= 0)) || margin=0
  printf -v indent '%*s' "$margin" ''

  UI_RENDER_LINES=()
  task_count=${#TASK_IDS[@]}
  git_count=${#GIT_VIEW_KEYS[@]}

  if ((height < 14)); then
    small_layout=1
    show_git=0
    show_log=0
  else
    ((height >= 22)) || show_git=0
    ((height >= 16)) || show_log=0
  fi

  if ((! small_layout)); then
    line=$(ui_text_clip "$UI_REPO_LINE" "$width")
    UI_RENDER_LINES+=("$UI_C_DIM$line$UI_C_RESET")
  fi

  line="CURRENT  $UI_CURRENT_STEP"
  line=$(ui_text_clip "$line" "$width")
  UI_RENDER_LINES+=("$UI_C_CURRENT$line$UI_C_RESET")

  if ((! small_layout)); then
    UI_RENDER_LINES+=("$(ui_section_line 'TASKS' "$width")")
  fi

  task_limit=$task_count
  if ((small_layout && task_limit > 5)); then
    task_limit=5
  fi
  for ((index = 0; index < task_limit; index += 1)); do
    UI_RENDER_LINES+=("$(ui_task_line "$((index + 1))" "$index" "$width")")
  done

  if ((show_git)); then
    UI_RENDER_LINES+=("$(ui_section_line 'GIT' "$width")")
    for ((index = 0; index < git_count; index += 1)); do
      UI_RENDER_LINES+=("$(ui_git_line "${GIT_VIEW_KEYS[index]}" "${GIT_VIEW_VALUES[index]}" "$width")")
    done
  fi

  if ((show_log)); then
    UI_RENDER_LINES+=("$(ui_section_line 'LOG' "$width")")
  fi

  bottom_lines=2
  case "$UI_PROMPT_KIND" in
    ACTION | INPUT) bottom_lines=3 ;;
  esac
  fixed=$((${#UI_RENDER_LINES[@]} + bottom_lines))
  log_height=$((height - fixed))
  ((log_height >= 0)) || log_height=0

  if ((show_log && log_height > 0)); then
    log_before=${#UI_RENDER_LINES[@]}
    ui_load_log_tail "$log_height" "$width"
    while ((${#UI_RENDER_LINES[@]} - log_before < log_height)); do
      UI_RENDER_LINES+=("")
    done
  fi

  filler=$((height - bottom_lines - ${#UI_RENDER_LINES[@]}))
  while ((filler > 0)); do
    UI_RENDER_LINES+=("")
    filler=$((filler - 1))
  done

  UI_RENDER_LINES+=("$(ui_section_line 'NEXT' "$width")")

  keys_text="Enter 执行 · s 跳过 · a 全部 · q 退出"
  ((width >= 54)) || keys_text="Enter 执行 · s 跳过 · q 退出"
  ((width >= 38)) || keys_text="Enter 执行 · s 跳过"

  case "$UI_PROMPT_KIND" in
    ACTION)
      footer_text=$(ui_text_fit "ACTION  $UI_PROMPT_TEXT" "$width")
      UI_RENDER_LINES+=("$UI_C_CURRENT$footer_text$UI_C_RESET")
      footer=$(ui_text_fit "KEYS    $keys_text" "$width")
      UI_RENDER_LINES+=("$UI_C_DIM$footer$UI_C_RESET")
      ;;
    INPUT)
      footer_text=$(ui_text_fit "INPUT   $UI_PROMPT_TEXT" "$width")
      UI_RENDER_LINES+=("$UI_C_CURRENT$footer_text$UI_C_RESET")
      footer=$(ui_text_fit "KEYS    Enter 确认 · Backspace 删除" "$width")
      UI_RENDER_LINES+=("$UI_C_DIM$footer$UI_C_RESET")
      ;;
    DONE)
      footer_text=$(ui_text_fit "DONE    $UI_PROMPT_TEXT" "$width")
      UI_RENDER_LINES+=("$UI_C_DONE$footer_text$UI_C_RESET")
      ;;
    *)
      footer_text="${UI_PROMPT_TEXT:-$keys_text}"
      footer=$(ui_text_fit "NEXT    $footer_text" "$width")
      UI_RENDER_LINES+=("$UI_C_DIM$footer$UI_C_RESET")
      ;;
  esac

  printf '\033[H' >&2
  for line in "${UI_RENDER_LINES[@]}"; do
    printf '%s%s\033[K\n' "$indent" "$line" >&2
  done
  printf '\033[J\033[?25l' >&2
}

# 读取一个按键并恢复终端状态。
# 用法: ui_read_key
ui_read_key() {
  local saved status=0

  UI_KEY=""
  saved=$(stty -g <&2 2>/dev/null || true)
  stty -echo -icanon min 1 time 0 <&2 2>/dev/null || return 2
  IFS= read -r -s -n 1 UI_KEY || status=$?
  [[ -z "$saved" ]] || stty "$saved" <&2 2>/dev/null || true

  return "$status"
}

# 在底部输入窗格读取一行文本。
# 用法: ui_read_line <标签> [默认值]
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

    if ui_read_key; then
      key="$UI_KEY"
    else
      key=$'\r'
    fi

    case "$key" in
      "" | $'\r' | $'\n')
        break
        ;;
      $'\177' | $'\b')
        input="${input%?}"
        ;;
      *)
        input+="$key"
        ;;
    esac
  done

  UI_PROMPT_KIND="NEXT"
  UI_PROMPT_TEXT=""
  UI_INPUT="${input:-$default}"
  ui_touch
  return 0
}

# 询问当前步骤是否执行。返回 0=执行、1=跳过、3=退出。
# 用法: ui_confirm <动作说明>
ui_confirm() {
  local action="$1" key="" answer=""

  if ((UI_AUTO)); then
    return 0
  fi

  if ((UI_TUI_ACTIVE)); then
    while :; do
      UI_PROMPT_KIND="ACTION"
      UI_PROMPT_TEXT="$action"
      ui_render

      if ! ui_read_key; then
        return 3
      fi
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
        q | Q)
          return 3
          ;;
      esac
    done
  fi

  printf '%s%s%s  [Enter=执行 s=跳过 a=全部 q=退出] ' \
    "$UI_C_CURRENT" "$action" "$UI_C_RESET" >&2
  IFS= read -r answer || return 3
  case "$answer" in
    "") return 0 ;;
    s | S) return 1 ;;
    a | A)
      UI_AUTO=1
      return 0
      ;;
    q | Q) return 3 ;;
    *) return 1 ;;
  esac
}

# 执行一个命令并同步任务状态、日志和当前步骤。
# 用法: ui_run <任务 id> <步骤说明> [--] <命令...>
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

  printf '\n%s[%s]%s %s\n' \
    "$UI_C_CURRENT" "$task_id" "$UI_C_RESET" "$label" >&2
  if "$@" </dev/null 1>&2; then
    rc=0
    task_done "$task_id" "$label"
    printf '%s✓ %s%s\n' "$UI_C_DONE" "$label" "$UI_C_RESET" >&2
  else
    rc=$?
    task_fail "$task_id" "$label 失败（exit $rc）"
    printf '%s✗ %s（exit %s）%s\n' "$UI_C_ERROR" "$label" "$rc" "$UI_C_RESET" >&2
  fi

  return "$rc"
}

# 显示完成结果并退出备用屏幕。
# 用法: ui_finish <文本> [done|skip|stopped|error]
ui_finish() {
  local message="$1" kind="${2:-done}" key=""

  if ((UI_TUI_ACTIVE)); then
    UI_PROMPT_KIND="DONE"
    UI_PROMPT_TEXT="Enter 返回"
    UI_CURRENT_STEP="$message"
    ui_touch

    if ((! UI_AUTO)); then
      while :; do
        ui_read_key || break
        key="$UI_KEY"
        [[ "$key" == "" || "$key" == $'\r' || "$key" == $'\n' ]] && break
      done
    fi
    ui_leave
  fi

  ui_show_result "$kind" "$message"
}

# 以失败结束当前流程。
# 用法: ui_fail <文本>
ui_fail() {
  if ((UI_TUI_ACTIVE)); then
    UI_CURRENT_STEP="$1"
    UI_PROMPT_KIND="DONE"
    UI_PROMPT_TEXT="Enter 返回"
    ui_touch
    ui_leave
  fi

  ui_show_error "$1"
}
