# @module ui/tui/internal
# Depends: core/boolean core/color core/utils ui/text
# shellcheck shell=bash

TUI_ENABLED=0
TUI_TTY_INIT=0
TUI_CLEANED=0
TUI_DONE=0
TUI_TITLE="Task Console"
TUI_CONTEXT=""
TUI_CURRENT_STEP="准备执行"
TUI_ACTIVE_INDEX=-1
TUI_SPIN_INDEX=0
TUI_START_TIME=$SECONDS
TUI_LOG_FILE=""
TUI_PROMPT_ACTIVE=0
TUI_PROMPT_TEXT=""
TUI_CONFIRM_KEY=""
TUI_CHILD_PID=""
TUI_SAVED_STTY=""
TUI_KEY=""
TUI_BYTE=""
TUI_MOUSE_ON=0
TUI_LOG_SCROLL=0
TUI_LOG_FOLLOW=1
TUI_LOG_VIEW_HEIGHT=4
TUI_LOG_LAST_COUNT=0
TUI_LOG_CACHE=()
TUI_LOG_CACHE_COUNT=0
TUI_LOG_PENDING=""
TUI_LOG_PENDING_CLEAN=""
TUI_LOG_FD_OPEN=0
TUI_VIEW_FILE=""
TUI_SIZE_TICK=0
TUI_STEP_CONFIRM=0
TUI_STEP_CONFIRM_ALL=0
TUI_DRY_RUN=0
TUI_ASSUME_YES=0
TUI_TRAPS_SAVED=0
TUI_EXITING=0
TUI_OLD_EXIT_TRAP=""
TUI_OLD_INT_TRAP=""
TUI_OLD_TERM_TRAP=""
TUI_OLD_HUP_TRAP=""
TUI_OLD_WINCH_TRAP=""
TUI_COLS=80
TUI_LINES=24
TUI_EXECUTED_COUNT=0
TUI_DRY_COUNT=0
TUI_FAILED_COUNT=0
TUI_FOUND_INDEX=-1
TUI_STEP_IDS=()
TUI_STEP_LABELS=()
TUI_STEP_DESCS=()
TUI_STEP_STATUSES=()
TUI_STEP_COMMANDS=()
TUI_VAR_NAMES=()
TUI_VAR_VALUES=()
TUI_FRAMES=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)

# 判断 TUI 配置值是否表示真值。
# 用法: tui_truthy <值>
tui_truthy() {
  is_truthy "${1:-0}"
}

# 生成 TUI 边框使用的水平分隔线。
# 用法: tui_rule <数量>
tui_rule() {
  local result=""

  ui_text_rule_to result "${1:-0}"
  printf '%s' "$result"
}

# 将全部 TUI 跨函数状态重置为初始值。
# 用法: tui_reset_state
tui_reset_state() {
  TUI_ENABLED=0
  TUI_TTY_INIT=0
  TUI_CLEANED=0
  TUI_DONE=0
  TUI_CONTEXT=""
  TUI_CURRENT_STEP="准备执行"
  TUI_ACTIVE_INDEX=-1
  TUI_SPIN_INDEX=0
  TUI_START_TIME=$SECONDS
  TUI_LOG_FILE=""
  TUI_PROMPT_ACTIVE=0
  TUI_PROMPT_TEXT=""
  TUI_CONFIRM_KEY=""
  TUI_CHILD_PID=""
  TUI_SAVED_STTY=""
  TUI_KEY=""
  TUI_BYTE=""
  TUI_MOUSE_ON=0
  TUI_LOG_SCROLL=0
  TUI_LOG_FOLLOW=1
  TUI_LOG_VIEW_HEIGHT=4
  TUI_LOG_LAST_COUNT=0
  TUI_LOG_CACHE=()
  TUI_LOG_CACHE_COUNT=0
  TUI_LOG_PENDING=""
  TUI_LOG_PENDING_CLEAN=""
  TUI_LOG_FD_OPEN=0
  TUI_VIEW_FILE=""
  TUI_SIZE_TICK=0
  TUI_STEP_CONFIRM=0
  TUI_STEP_CONFIRM_ALL=0
  TUI_DRY_RUN=0
  TUI_ASSUME_YES=0
  TUI_COLS=80
  TUI_LINES=24
  TUI_EXECUTED_COUNT=0
  TUI_DRY_COUNT=0
  TUI_FAILED_COUNT=0
  TUI_FOUND_INDEX=-1
  TUI_STEP_IDS=()
  TUI_STEP_LABELS=()
  TUI_STEP_DESCS=()
  TUI_STEP_STATUSES=()
  TUI_STEP_COMMANDS=()
  TUI_VAR_NAMES=()
  TUI_VAR_VALUES=()
}

# 保存调用方原有的 EXIT/INT/TERM/HUP/WINCH trap。
# 用法: tui_save_traps
tui_save_traps() {
  TUI_OLD_EXIT_TRAP=$(trap -p EXIT)
  TUI_OLD_INT_TRAP=$(trap -p INT)
  TUI_OLD_TERM_TRAP=$(trap -p TERM)
  TUI_OLD_HUP_TRAP=$(trap -p HUP)
  TUI_OLD_WINCH_TRAP=$(trap -p WINCH)
  TUI_TRAPS_SAVED=1
}

# 从 trap -p 输出中提取并执行原 trap 动作。
# 用法: tui_run_trap_action <trap 定义>
tui_run_trap_action() {
  local spec="${1:-}" action=""

  [[ -n "$spec" ]] || return 0
  action="${spec#trap -- }"
  eval "set -- $action"
  (($# >= 2)) || return 0
  [[ "$1" == "-" ]] || eval "$1"
}

# 恢复调用方原有的 EXIT/INT/TERM/HUP/WINCH trap。
# 用法: tui_restore_traps
tui_restore_traps() {
  ((TUI_TRAPS_SAVED)) || return 0
  TUI_TRAPS_SAVED=0
  trap - EXIT INT TERM HUP WINCH

  [[ -n "$TUI_OLD_INT_TRAP" ]] && eval "$TUI_OLD_INT_TRAP"
  [[ -n "$TUI_OLD_TERM_TRAP" ]] && eval "$TUI_OLD_TERM_TRAP"
  [[ -n "$TUI_OLD_HUP_TRAP" ]] && eval "$TUI_OLD_HUP_TRAP"
  [[ -n "$TUI_OLD_WINCH_TRAP" ]] && eval "$TUI_OLD_WINCH_TRAP"

  if ((TUI_EXITING)); then
    tui_run_trap_action "$TUI_OLD_EXIT_TRAP"
  elif [[ -n "$TUI_OLD_EXIT_TRAP" ]]; then
    eval "$TUI_OLD_EXIT_TRAP"
  fi

  TUI_OLD_EXIT_TRAP=""
  TUI_OLD_INT_TRAP=""
  TUI_OLD_TERM_TRAP=""
  TUI_OLD_HUP_TRAP=""
  TUI_OLD_WINCH_TRAP=""
}

# 按需刷新 TUI 使用的终端行数和列数。
# 用法: tui_term_size
tui_term_size() {
  local size rows cols

  TUI_SIZE_TICK=$((TUI_SIZE_TICK + 1))
  if [[ -t 2 ]] && ((TUI_SIZE_TICK == 1 || TUI_SIZE_TICK % 10 == 0)); then
    size=$(stty size <&2 2>/dev/null || true)
    if [[ "$size" =~ ^([0-9]+)[[:space:]]+([0-9]+)$ ]]; then
      rows="${BASH_REMATCH[1]}"
      cols="${BASH_REMATCH[2]}"
      [[ "$rows" =~ ^[0-9]+$ ]] && TUI_LINES="$rows"
      [[ "$cols" =~ ^[0-9]+$ ]] && TUI_COLS="$cols"
    fi
  fi

  ((TUI_LINES >= 10)) || TUI_LINES=24
  ((TUI_COLS >= 20)) || TUI_COLS=80
}

# 增量读取命令日志并刷新清洗后的日志缓存。
# 用法: tui_log_cache_refresh
tui_log_cache_refresh() {
  local line="" status=0 clean=""

  if ! ((TUI_LOG_FD_OPEN)); then
    [[ -r "$TUI_LOG_FILE" ]] || return 0
    if exec 9<"$TUI_LOG_FILE"; then
      TUI_LOG_FD_OPEN=1
    else
      return 0
    fi
  fi
  while :; do
    line=""
    status=0
    IFS= read -r line <&9 || status=$?
    if ((status == 0)); then
      if [[ -n "$TUI_LOG_PENDING" ]]; then
        line="$TUI_LOG_PENDING$line"
        TUI_LOG_PENDING=""
        TUI_LOG_PENDING_CLEAN=""
      fi
      ui_text_sanitize_to clean "$line"
      TUI_LOG_CACHE+=("$clean")
      continue
    fi

    if [[ -n "$line" ]]; then
      TUI_LOG_PENDING+="$line"
      ui_text_sanitize_to TUI_LOG_PENDING_CLEAN "$TUI_LOG_PENDING"
    fi
    break
  done
  TUI_LOG_CACHE_COUNT=${#TUI_LOG_CACHE[@]}
}

# 查找步骤 id，并将下标写入 TUI_FOUND_INDEX。
# 用法: tui_find_step <id>
tui_find_step() {
  local needle="$1" index

  for ((index = 0; index < ${#TUI_STEP_IDS[@]}; index += 1)); do
    if [[ "${TUI_STEP_IDS[index]}" == "$needle" ]]; then
      TUI_FOUND_INDEX=$index
      return 0
    fi
  done

  TUI_FOUND_INDEX=-1
  return 1
}

# 将步骤状态转换为显示图标、颜色和文字。
# 用法: tui_view <状态>
tui_view() {
  case "$1" in
    running)
      TUI_VIEW_MARK="${TUI_FRAMES[$((TUI_SPIN_INDEX % ${#TUI_FRAMES[@]}))]}"
      TUI_VIEW_COLOR="$BASH_KIT_C_CYAN"
      TUI_VIEW_TEXT="执行中"
      ;;
    done)
      TUI_VIEW_MARK='✓'
      TUI_VIEW_COLOR="$BASH_KIT_C_GREEN"
      TUI_VIEW_TEXT="完成"
      ;;
    failed)
      TUI_VIEW_MARK='✗'
      TUI_VIEW_COLOR="$BASH_KIT_C_RED"
      TUI_VIEW_TEXT="失败"
      ;;
    dry)
      TUI_VIEW_MARK='-'
      TUI_VIEW_COLOR="$BASH_KIT_C_YELLOW"
      TUI_VIEW_TEXT="dry-run"
      ;;
    skipped)
      TUI_VIEW_MARK='·'
      TUI_VIEW_COLOR="$BASH_KIT_C_DIM"
      TUI_VIEW_TEXT="跳过"
      ;;
    *)
      TUI_VIEW_MARK='○'
      TUI_VIEW_COLOR="$BASH_KIT_C_YELLOW"
      TUI_VIEW_TEXT="待执行"
      ;;
  esac
}

# 生成一行对齐的步骤表格文本，并写入目标变量。
# 用法: tui_step_row_to <目标变量> <内宽> <序号> <状态> <标签> <详情>
tui_step_row_to() {
  local target="$1" inner="$2" number="$3" status="$4" label="$5" detail="$6"
  local prefix label_cell state_cell detail_width clipped clipped_width gap number_cell

  tui_view "$status"
  printf -v number_cell '%2d' "$number"
  prefix="  $number_cell  "
  ui_text_fit_to label_cell "$label" 12
  ui_text_fit_to state_cell "$TUI_VIEW_TEXT" 8
  detail_width=$((inner - 32))
  ((detail_width >= 1)) || detail_width=1
  ui_text_clip_to clipped "$detail" "$detail_width"
  ui_text_width_to clipped_width "$clipped"
  gap=$((inner - 31 - clipped_width))
  ((gap >= 1)) || gap=1

  printf -v "$target" '%s%s%s %s%s%s %s%s%s %s%*s%s%s%s ' \
    "$BASH_KIT_C_DIM" "$prefix" "$BASH_KIT_C_RESET" \
    "$TUI_VIEW_COLOR" "$TUI_VIEW_MARK" "$BASH_KIT_C_RESET" \
    "$BASH_KIT_C_DIM" "$label_cell" "$BASH_KIT_C_RESET" \
    "$clipped" "$gap" '' \
    "$TUI_VIEW_COLOR" "$state_cell" "$BASH_KIT_C_RESET"
}

# 按当前终端尺寸、变量、步骤和日志重绘整个 TUI。
# 用法: tui_render
tui_render() {
  ((TUI_ENABLED)) || return 0

  local margin="" output="" plain="" content="" text="" color="" kind=""
  local frame inner cell left fill footer status detail
  local head_width title_rule bottom_rule blank_cell
  local var_count var_limit visible_vars var_omit var_block index name value
  local name_cell value_clip value_width value_padding value_padding_text
  local step_count step_start step_end before_omit after_omit step_rows step_index
  local step_row
  local step_limit step_window log_available log_height log_count
  local log_start log_end log_index log_rows log_max_scroll log_title
  local prompt_rows prompt_content prompt_padding prompt_indent
  local footer_padding footer_indent

  tui_term_size
  frame=$((TUI_COLS - 2))
  ((frame > 104)) && frame=104
  ((frame >= 40)) || frame=40
  inner=$((frame - 2))
  cell=$((inner - 1))
  left=$(((TUI_COLS - frame) / 2))
  ((left >= 0)) || left=0
  printf -v margin '%*s' "$left" ''

  var_count=${#TUI_VAR_NAMES[@]}
  var_limit=5
  visible_vars=$var_count
  var_omit=0
  if ((visible_vars > var_limit)); then
    visible_vars=$((var_limit - 1))
    var_omit=$((var_count - visible_vars))
  fi
  var_block=0
  if ((var_count > 0)); then
    var_block=$((visible_vars + 1))
    ((var_omit > 0)) && var_block=$((var_block + 1))
  fi

  tui_log_cache_refresh
  log_count=$TUI_LOG_CACHE_COUNT
  [[ -n "$TUI_LOG_PENDING" ]] && log_count=$((log_count + 1))

  step_count=${#TUI_STEP_IDS[@]}
  step_start=0
  step_end=$step_count
  before_omit=0
  after_omit=0
  step_limit=8
  if ((TUI_LINES < 32)); then
    step_limit=6
  elif ((TUI_LINES >= 44)); then
    step_limit=10
  fi
  if ((step_count > step_limit)); then
    step_window=$((step_limit - 2))
    ((step_window >= 3)) || step_window=3
    if ((TUI_ACTIVE_INDEX >= 0)); then
      step_start=$((TUI_ACTIVE_INDEX - step_window / 2))
    else
      step_start=$((step_count - step_window))
    fi
    ((step_start < 0)) && step_start=0
    step_end=$((step_start + step_window))
    if ((step_end > step_count)); then
      step_end=$step_count
      step_start=$((step_end - step_window))
    fi
    ((step_start >= 0)) || step_start=0
    ((step_start > 0)) && before_omit=1
    ((step_end < step_count)) && after_omit=1
  fi
  step_rows=$((step_end - step_start + before_omit + after_omit))
  prompt_rows=0
  ((TUI_PROMPT_ACTIVE)) && prompt_rows=2
  log_available=$((TUI_LINES - 9 - var_block - step_rows - prompt_rows))
  ((log_available >= 2)) || log_available=2
  log_height=$log_available
  if ((log_count >= 2 && log_count < log_height)); then
    log_height=$log_count
  elif ((log_count < 2)); then
    log_height=2
  fi

  ui_text_fit_to blank_cell '' "$cell"
  ui_text_width_to head_width "─ ${TUI_TITLE} "
  fill=$((inner - head_width))
  ((fill >= 0)) || fill=0
  ui_text_rule_to title_rule "$fill"
  output+="$margin${BASH_KIT_C_DIM}╭─ $BASH_KIT_C_RESET$BASH_KIT_C_BOLD$TUI_TITLE$BASH_KIT_C_RESET${BASH_KIT_C_DIM} ${title_rule}╮$BASH_KIT_C_RESET"$'\n'

  plain="  $TUI_CONTEXT"
  ui_text_fit_to content "$plain" "$cell"
  output+="$margin${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET$BASH_KIT_C_DIM$content $BASH_KIT_C_RESET${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET"$'\n'

  output+="$margin${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET$blank_cell ${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET"$'\n'

  for ((index = 0; index < visible_vars; index += 1)); do
    ui_text_sanitize_to name "${TUI_VAR_NAMES[index]}"
    ui_text_sanitize_to value "${TUI_VAR_VALUES[index]}"
    ui_text_fit_to name_cell "$name" 12
    value_width=$((cell - 15))
    ((value_width >= 1)) || value_width=1
    ui_text_clip_to value_clip "$value" "$value_width"
    ui_text_width_to value_width "$value_clip"
    value_padding=$((cell - 15 - value_width))
    ((value_padding >= 0)) || value_padding=0
    printf -v value_padding_text '%*s' "$value_padding" ''
    output+="$margin${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET  $BASH_KIT_C_DIM$name_cell$BASH_KIT_C_RESET $BASH_KIT_C_BOLD$value_clip$BASH_KIT_C_RESET$value_padding_text ${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET"$'\n'
  done

  if ((var_omit > 0)); then
    plain="  … 另有 $var_omit 个变量"
    ui_text_fit_to content "$plain" "$cell"
    output+="$margin${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET$BASH_KIT_C_DIM$content $BASH_KIT_C_RESET${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET"$'\n'
  fi

  if ((var_count > 0)); then
    output+="$margin${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET$blank_cell ${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET"$'\n'
  fi

  if ((before_omit)); then
    plain="  … 以上省略 $step_start 步"
    ui_text_fit_to content "$plain" "$cell"
    output+="$margin${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET$BASH_KIT_C_DIM$content $BASH_KIT_C_RESET${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET"$'\n'
  fi

  for ((step_index = step_start; step_index < step_end; step_index += 1)); do
    status="${TUI_STEP_STATUSES[step_index]}"
    detail="${TUI_STEP_COMMANDS[step_index]}"
    if [[ -z "$detail" || "$status" == "pending" ]]; then
      detail="${TUI_STEP_DESCS[step_index]}"
    fi
    [[ -n "$detail" ]] || detail="${TUI_STEP_LABELS[step_index]}"
    ui_text_sanitize_to detail "$detail"
    tui_step_row_to step_row "$inner" "$((step_index + 1))" "$status" \
      "${TUI_STEP_LABELS[step_index]}" "$detail"
    output+="$margin${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET$step_row${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET"$'\n'
  done

  if ((after_omit)); then
    plain="  … 还有 $((step_count - step_end)) 步"
    ui_text_fit_to content "$plain" "$cell"
    output+="$margin${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET$BASH_KIT_C_DIM$content $BASH_KIT_C_RESET${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET"$'\n'
  fi

  ui_text_rule_to bottom_rule "$inner"
  output+="$margin${BASH_KIT_C_DIM}╰${bottom_rule}╯$BASH_KIT_C_RESET"$'\n\n'

  plain="▶ 当前步骤：$TUI_CURRENT_STEP"
  ui_text_clip_to content "$plain" "$frame"
  output+="$margin$BASH_KIT_C_CYAN$content$BASH_KIT_C_RESET"$'\n'

  TUI_LOG_VIEW_HEIGHT=$log_height
  log_max_scroll=$((log_count - log_height))
  ((log_max_scroll >= 0)) || log_max_scroll=0
  if ((TUI_LOG_FOLLOW)); then
    TUI_LOG_SCROLL=0
  elif ((TUI_LOG_LAST_COUNT > 0 && log_count > TUI_LOG_LAST_COUNT)); then
    TUI_LOG_SCROLL=$((TUI_LOG_SCROLL + log_count - TUI_LOG_LAST_COUNT))
  fi
  ((TUI_LOG_SCROLL < 0)) && TUI_LOG_SCROLL=0
  ((TUI_LOG_SCROLL > log_max_scroll)) && TUI_LOG_SCROLL=$log_max_scroll
  if ((TUI_LOG_SCROLL == 0)); then
    TUI_LOG_FOLLOW=1
  fi
  log_start=$((log_count - log_height - TUI_LOG_SCROLL))
  ((log_start >= 0)) || log_start=0
  log_end=$((log_start + log_height))
  ((log_end > log_count)) && log_end=$log_count
  TUI_LOG_LAST_COUNT=$log_count
  log_rows=0

  if ((TUI_LOG_FOLLOW)); then
    log_title="执行日志 · 跟随末尾"
  else
    log_title="执行日志 · $((log_start + 1))-$log_end/$log_count"
  fi
  ui_text_width_to head_width "─ ${log_title} "
  fill=$((inner - head_width))
  ((fill >= 0)) || fill=0
  ui_text_rule_to title_rule "$fill"
  output+="$margin${BASH_KIT_C_DIM}┌─ ${log_title} ${title_rule}┐$BASH_KIT_C_RESET"$'\n'

  for ((log_index = log_start; log_index < log_end; log_index += 1)); do
    if ((log_index < TUI_LOG_CACHE_COUNT)); then
      text="${TUI_LOG_CACHE[log_index]}"
    else
      text="$TUI_LOG_PENDING_CLEAN"
    fi
    color="$BASH_KIT_C_DIM"
    if [[ "$text" == $'\001'* ]]; then
      kind="${text:1:1}"
      text="${text:2}"
      case "$kind" in
        h) color="$BASH_KIT_C_CYAN" ;;
        s) color="$BASH_KIT_C_GREEN" ;;
        w) color="$BASH_KIT_C_YELLOW" ;;
        e) color="$BASH_KIT_C_RED" ;;
        c)
          color="$BASH_KIT_C_CYAN"
          text="\$ $text"
          ;;
      esac
    fi
    ui_text_fit_to content "  $text" "$cell"
    output+="$margin${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET$color$content $BASH_KIT_C_RESET${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET"$'\n'
    log_rows=$((log_rows + 1))
  done

  while ((log_rows < log_height)); do
    output+="$margin${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET$blank_cell ${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET"$'\n'
    log_rows=$((log_rows + 1))
  done

  output+="$margin${BASH_KIT_C_DIM}└${bottom_rule}┘$BASH_KIT_C_RESET"$'\n'

  if ((TUI_PROMPT_ACTIVE)); then
    output+="$margin"$'\n'
    ui_text_clip_to prompt_content "$TUI_PROMPT_TEXT" "$frame"
    ui_text_width_to prompt_padding "$prompt_content"
    prompt_padding=$(((frame - prompt_padding) / 2))
    ((prompt_padding >= 0)) || prompt_padding=0
    printf -v prompt_indent '%*s' "$prompt_padding" ''
    output+="$margin$prompt_indent${BASH_KIT_C_BOLD}${BASH_KIT_C_CYAN}${prompt_content}${BASH_KIT_C_RESET}"$'\n'
  fi

  if ((TUI_LOG_FOLLOW)); then
    if ((TUI_COLS < 68)); then
      footer='[↑↓ Pg] 历史  [v] 全部'
    else
      footer='[↑↓/PgUp/PgDn] 历史  [v] 全部'
    fi
  else
    if ((TUI_COLS < 68)); then
      footer='[↑↓ Pg] 滚动  [End] 跟随  [v] 全部'
    else
      footer='[↑↓/PgUp/PgDn] 滚动  [End] 跟随  [v] 全部'
    fi
  fi
  if ((TUI_DONE)); then
    footer+="  [Enter] 退出"
  else
    footer+="  [Ctrl-C] 中断"
  fi
  ui_text_clip_to content "$footer" "$frame"
  ui_text_width_to footer_padding "$content"
  footer_padding=$(((frame - footer_padding) / 2))
  ((footer_padding >= 0)) || footer_padding=0
  printf -v footer_indent '%*s' "$footer_padding" ''
  output+="$margin$footer_indent$BASH_KIT_C_DIM$content$BASH_KIT_C_RESET"

  printf '\033[H\033[2J%s' "$output" >&2
}

# TUI 日志的底层写入函数，支持类型标记和非 TUI 降级输出。
# 用法: _tui_log <类型> <消息...>
_tui_log() {
  local kind="${1:-i}" text
  shift || true
  ui_text_sanitize_to text "$*"

  if ((TUI_ENABLED)); then
    [[ -n "$TUI_LOG_FILE" ]] || return 0
    printf '\001%s%s\n' "$kind" "$text" >>"$TUI_LOG_FILE"
    return 0
  fi

  case "$kind" in
    c) printf '%s$ %s%s\n' "$BASH_KIT_C_CYAN" "$text" "$BASH_KIT_C_RESET" >&2 ;;
    s) printf '%s✓ %s%s\n' "$BASH_KIT_C_GREEN" "$text" "$BASH_KIT_C_RESET" >&2 ;;
    w) printf '%s! %s%s\n' "$BASH_KIT_C_YELLOW" "$text" "$BASH_KIT_C_RESET" >&2 ;;
    e) printf '%s✗ %s%s\n' "$BASH_KIT_C_RED" "$text" "$BASH_KIT_C_RESET" >&2 ;;
    h) printf '%s▶ %s%s\n' "$BASH_KIT_C_CYAN" "$text" "$BASH_KIT_C_RESET" >&2 ;;
    *) printf '%s\n' "$text" >&2 ;;
  esac
}

# 写入普通 TUI 日志。
# 用法: _tui_note <消息...>
_tui_note() {
  _tui_log i "$*"
}

# 写入成功 TUI 日志。
# 用法: _tui_success <消息...>
_tui_success() {
  _tui_log s "$*"
}

# 写入警告 TUI 日志。
# 用法: _tui_warn <消息...>
_tui_warn() {
  _tui_log w "$*"
}

# 写入错误 TUI 日志。
# 用法: _tui_error <消息...>
_tui_error() {
  _tui_log e "$*"
}

# 更新并显示 TUI 任务上下文。
# 用法: _tui_context <上下文...>
_tui_context() {
  TUI_CONTEXT=$(ui_text_sanitize "$*")
  if ((TUI_ENABLED)); then
    tui_render
  elif [[ -n "$TUI_CONTEXT" ]]; then
    printf '%s  %s%s\n' "$BASH_KIT_C_DIM" "$TUI_CONTEXT" "$BASH_KIT_C_RESET" >&2
  fi
}

# 添加或更新 TUI 变量展示项。
# 用法: _tui_var <名称> <值...>
_tui_var() {
  local name="${1:-}" value="" index found=-1
  shift || true
  value=$(ui_text_sanitize "$*")
  [[ -n "$name" ]] || return 1

  for ((index = 0; index < ${#TUI_VAR_NAMES[@]}; index += 1)); do
    if [[ "${TUI_VAR_NAMES[index]}" == "$name" ]]; then
      found=$index
      break
    fi
  done

  if ((found >= 0)); then
    TUI_VAR_VALUES[found]="$value"
  else
    TUI_VAR_NAMES+=("$name")
    TUI_VAR_VALUES+=("$value")
  fi

  if ((TUI_ENABLED)); then
    tui_render
  else
    printf '  %s%-12s%s %s\n' "$BASH_KIT_C_DIM" "$name" "$BASH_KIT_C_RESET" "$value" >&2
  fi
}

# 注册或更新一个 TUI 步骤。
# 用法: _tui_step <id> [标签] [说明]
_tui_step() {
  local id="${1:-}" label="${2:-}" detail="${3:-}"
  [[ -n "$id" ]] || return 1
  [[ -n "$label" ]] || label="$id"

  if tui_find_step "$id"; then
    TUI_STEP_LABELS[TUI_FOUND_INDEX]="$label"
    TUI_STEP_DESCS[TUI_FOUND_INDEX]="$detail"
  else
    TUI_STEP_IDS+=("$id")
    TUI_STEP_LABELS+=("$label")
    TUI_STEP_DESCS+=("$detail")
    TUI_STEP_STATUSES+=("pending")
    TUI_STEP_COMMANDS+=("")
  fi
  ((TUI_ENABLED)) && tui_render
  return 0
}

# 将 TUI 步骤标记为执行中。
# 用法: _tui_step_begin <id> [消息]
_tui_step_begin() {
  local id="${1:-}" message="${2:-}"

  if ! tui_find_step "$id"; then
    _tui_step "$id" "$id" "$message"
  fi
  tui_find_step "$id" || return 1
  TUI_STEP_STATUSES[TUI_FOUND_INDEX]="running"
  TUI_ACTIVE_INDEX=$TUI_FOUND_INDEX
  TUI_CURRENT_STEP="${TUI_STEP_LABELS[TUI_FOUND_INDEX]}"
  [[ -n "$message" ]] && TUI_CURRENT_STEP+=" · $message"

  if ((TUI_ENABLED)); then
    _tui_log h "$TUI_CURRENT_STEP"
    tui_render
  else
    printf '%s▶ %s%s\n' "$BASH_KIT_C_CYAN" "$TUI_CURRENT_STEP" "$BASH_KIT_C_RESET" >&2
  fi
}

# 将 TUI 步骤标记为完成。
# 用法: _tui_step_done <id> [消息]
_tui_step_done() {
  local id="${1:-}" message="${2:-}"

  tui_find_step "$id" || return 1
  TUI_STEP_STATUSES[TUI_FOUND_INDEX]="done"
  TUI_ACTIVE_INDEX=-1
  TUI_EXECUTED_COUNT=$((TUI_EXECUTED_COUNT + 1))
  TUI_CURRENT_STEP="${TUI_STEP_LABELS[TUI_FOUND_INDEX]} 完成"
  [[ -n "$message" ]] && TUI_CURRENT_STEP+=" · $message"

  if ((TUI_ENABLED)); then
    _tui_log s "✓ $TUI_CURRENT_STEP"
    tui_render
  else
    printf '%s✓ %s%s\n' "$BASH_KIT_C_GREEN" "$TUI_CURRENT_STEP" "$BASH_KIT_C_RESET" >&2
  fi
}

# 将 TUI 步骤标记为失败。
# 用法: _tui_step_fail <id> [消息]
_tui_step_fail() {
  local id="${1:-}" message="${2:-}"

  tui_find_step "$id" || return 1
  TUI_STEP_STATUSES[TUI_FOUND_INDEX]="failed"
  TUI_ACTIVE_INDEX=-1
  TUI_FAILED_COUNT=$((TUI_FAILED_COUNT + 1))
  TUI_CURRENT_STEP="${TUI_STEP_LABELS[TUI_FOUND_INDEX]} 失败"
  [[ -n "$message" ]] && TUI_CURRENT_STEP+=" · $message"

  if ((TUI_ENABLED)); then
    _tui_log e "✗ $TUI_CURRENT_STEP"
    tui_render
  else
    printf '%s✗ %s%s\n' "$BASH_KIT_C_RED" "$TUI_CURRENT_STEP" "$BASH_KIT_C_RESET" >&2
  fi
}

# 将 TUI 步骤标记为跳过。
# 用法: _tui_skip <id> [原因]
_tui_skip() {
  local id="${1:-}" reason="${2:-}"

  if ! tui_find_step "$id"; then
    _tui_step "$id" "$id" "$reason"
  fi
  tui_find_step "$id" || return 1
  TUI_STEP_STATUSES[TUI_FOUND_INDEX]="skipped"
  TUI_CURRENT_STEP="${TUI_STEP_LABELS[TUI_FOUND_INDEX]} 跳过"
  [[ -n "$reason" ]] && TUI_CURRENT_STEP+=" · $reason"
  if ((TUI_ENABLED)); then
    _tui_log w "$TUI_CURRENT_STEP"
    tui_render
  else
    printf '%s! %s%s\n' "$BASH_KIT_C_YELLOW" "$TUI_CURRENT_STEP" "$BASH_KIT_C_RESET" >&2
  fi
}

# 更新当前 TUI 步骤的进度和百分比。
# 用法: _tui_progress <当前值> <总数> [标签]
_tui_progress() {
  local current="${1:-0}" total="${2:-1}" label="${3:-处理中}" percent detail active_label=""

  [[ "$current" =~ ^[0-9]+$ ]] || current=0
  [[ "$total" =~ ^[0-9]+$ ]] || total=1
  ((total > 0)) || total=1
  ((current > total)) && current="$total"
  percent=$((current * 100 / total))
  detail="$label · $current/$total · ${percent}%"

  if ((TUI_ENABLED)); then
    TUI_SPIN_INDEX=$((TUI_SPIN_INDEX + 1))
    if ((TUI_ACTIVE_INDEX >= 0)); then
      TUI_STEP_COMMANDS[TUI_ACTIVE_INDEX]="$detail"
      active_label="${TUI_STEP_LABELS[TUI_ACTIVE_INDEX]} · "
    fi
    TUI_CURRENT_STEP="${active_label}${detail}"
    tui_render
    return 0
  fi

  color_init
  printf '\r%s↻ %s%s' "$BASH_KIT_C_CYAN" "$detail" "$BASH_KIT_C_RESET" >&2
}

# 开启 TUI 的鼠标按键和滚轮上报。
# 用法: tui_mouse_enable
tui_mouse_enable() {
  ((TUI_ENABLED)) || return 0
  ((TUI_MOUSE_ON)) && return 0
  printf '\033[?1000h\033[?1006h' >&2
  TUI_MOUSE_ON=1
}

# 关闭 TUI 的鼠标按键和滚轮上报。
# 用法: tui_mouse_disable
tui_mouse_disable() {
  ((TUI_MOUSE_ON)) || return 0
  printf '\033[?1006l\033[?1000l' >&2
  TUI_MOUSE_ON=0
}

# 非阻塞读取一个终端字节并写入 TUI_BYTE。
# 用法: tui_poll_byte
tui_poll_byte() {
  local raw="" marker=$'\037'

  raw=$( { dd bs=1 count=1 <&2 2>/dev/null || true; printf '%s' "$marker"; } )
  raw="${raw%"$marker"}"
  TUI_BYTE="$raw"
  [[ -n "$TUI_BYTE" ]]
}

# 解析终端转义序列并将按键名写入 TUI_KEY。
# 用法: tui_decode_escape
tui_decode_escape() {
  local seq="" count=0 first="" button=0 code=0 tail_index=0
  local mouse_re='^\[<([0-9]+);([0-9]+);([0-9]+)([Mm])$'

  while ((count < 32)); do
    TUI_BYTE=""
    tui_poll_byte || break
    [[ -n "$TUI_BYTE" ]] || break
    seq+="$TUI_BYTE"
    count=$((count + 1))

    if ((count == 1)) && [[ "$seq" != "[" && "$seq" != "O" ]]; then
      break
    fi

    case "$seq" in
      '[A'|'OA')
        TUI_KEY=up
        return 0
        ;;
      '[B'|'OB')
        TUI_KEY=down
        return 0
        ;;
      '[C'|'OC')
        TUI_KEY=right
        return 0
        ;;
      '[D'|'OD')
        TUI_KEY=left
        return 0
        ;;
      '[H'|'OH'|'[1~')
        TUI_KEY=home
        return 0
        ;;
      '[F'|'OF'|'[4~')
        TUI_KEY=end
        return 0
        ;;
      '[5~')
        TUI_KEY=pageup
        return 0
        ;;
      '[6~')
        TUI_KEY=pagedown
        return 0
        ;;
      '[Z')
        TUI_KEY=backtab
        return 0
        ;;
      '[M')
        first=""
        for ((tail_index = 0; tail_index < 3; tail_index += 1)); do
          TUI_BYTE=""
          tui_poll_byte || break
          seq+="$TUI_BYTE"
        done
        [[ "${#seq}" -ge 5 ]] || break
        first="${seq:2:1}"
        code=0
        printf -v code '%d' "'$first" 2>/dev/null || code=0
        button=$((code - 32))
        if ((button >= 64)); then
          button=$((button % 4))
          case "$button" in
            0) TUI_KEY=wheelup ;;
            1) TUI_KEY=wheeldown ;;
            *) TUI_KEY=mouse ;;
          esac
        else
          TUI_KEY=mouse
        fi
        return 0
        ;;
      '[<'*)
        if [[ "$seq" =~ $mouse_re ]]; then
          button="${BASH_REMATCH[1]}"
          if ((button >= 64)); then
            button=$((button % 4))
            case "$button" in
              0) TUI_KEY=wheelup ;;
              1) TUI_KEY=wheeldown ;;
              *) TUI_KEY=mouse ;;
            esac
          else
            TUI_KEY=mouse
          fi
          return 0
        fi
        ;;
    esac
  done

  if [[ -z "$seq" ]]; then
    TUI_KEY=esc
  else
    TUI_KEY=unknown
  fi
  return 0
}

# 以阻塞或轮询模式读取一个按键并写入 TUI_KEY。
# 用法: tui_read_key_mode [block|poll]
tui_read_key_mode() {
  local wait_mode="${1:-block}" saved="" status=0

  TUI_KEY=""
  saved=$(stty -g <&2 2>/dev/null) || return 1
  if [[ "$wait_mode" == "poll" ]]; then
    stty -echo -icanon min 0 time 1 <&2 2>/dev/null || return 1
    if ! tui_poll_byte; then
      stty "$saved" <&2 2>/dev/null || true
      return 1
    fi
  else
    stty -echo -icanon min 1 time 0 <&2 2>/dev/null || return 1
    TUI_BYTE=""
    IFS= read -r -s -n 1 TUI_BYTE <&2 || status=$?
  fi
  if ((status == 0)); then
    if [[ -z "$TUI_BYTE" ]]; then
      TUI_KEY=enter
    elif [[ "$TUI_BYTE" == $'\r' || "$TUI_BYTE" == $'\n' ]]; then
      TUI_KEY=enter
    elif [[ "$TUI_BYTE" == $'\033' ]]; then
      stty -echo -icanon min 0 time 1 <&2 2>/dev/null || true
      tui_decode_escape
    else
      TUI_KEY="$TUI_BYTE"
    fi
  fi

  stty "$saved" <&2 2>/dev/null || true
  return "$status"
}

# 阻塞读取一个按键。
# 用法: tui_read_key
tui_read_key() {
  tui_read_key_mode block
}

# 轮询一个按键，超时或不可读时返回失败。
# 用法: tui_poll_key
tui_poll_key() {
  tui_read_key_mode poll
}

# 按指定行数滚动 TUI 日志并维护跟随状态。
# 用法: tui_log_scroll_by <增量>
tui_log_scroll_by() {
  local delta="${1:-0}" max_scroll

  [[ "$delta" =~ ^-?[0-9]+$ ]] || return 2
  max_scroll=$((TUI_LOG_LAST_COUNT - TUI_LOG_VIEW_HEIGHT))
  ((max_scroll >= 0)) || max_scroll=0

  TUI_LOG_SCROLL=$((TUI_LOG_SCROLL + delta))
  ((TUI_LOG_SCROLL < 0)) && TUI_LOG_SCROLL=0
  ((TUI_LOG_SCROLL > max_scroll)) && TUI_LOG_SCROLL=$max_scroll
  if ((TUI_LOG_SCROLL == 0)); then
    TUI_LOG_FOLLOW=1
  else
    TUI_LOG_FOLLOW=0
  fi
}

# 处理日志滚动和查看快捷键。
# 用法: tui_handle_key <按键名>
tui_handle_key() {
  local key="${1:-}" page_rows

  case "$key" in
    up)
      tui_log_scroll_by 1
      ;;
    down)
      tui_log_scroll_by -1
      ;;
    pageup)
      page_rows=$((TUI_LOG_VIEW_HEIGHT - 1))
      ((page_rows >= 1)) || page_rows=1
      tui_log_scroll_by "$page_rows"
      ;;
    pagedown)
      page_rows=$((TUI_LOG_VIEW_HEIGHT - 1))
      ((page_rows >= 1)) || page_rows=1
      tui_log_scroll_by "-$page_rows"
      ;;
    home)
      TUI_LOG_FOLLOW=0
      TUI_LOG_SCROLL=$((TUI_LOG_LAST_COUNT - TUI_LOG_VIEW_HEIGHT))
      ((TUI_LOG_SCROLL >= 0)) || TUI_LOG_SCROLL=0
      ;;
    end)
      TUI_LOG_SCROLL=0
      TUI_LOG_FOLLOW=1
      ;;
    wheelup)
      tui_log_scroll_by 3
      ;;
    wheeldown)
      tui_log_scroll_by -3
      ;;
    esc)
      ((TUI_LOG_FOLLOW)) && return 1
      TUI_LOG_SCROLL=0
      TUI_LOG_FOLLOW=1
      ;;
    v|V)
      tui_view_log
      ;;
    left|right|backtab|mouse|unknown)
      ;;
    *)
      return 1
      ;;
  esac
  return 0
}

# 将 TUI 日志缓存导出为可读文本文件。
# 用法: tui_export_log <目标文件> [是否着色]
tui_export_log() {
  local target="${1:-}" use_color="${2:-1}"
  local text kind color prefix reset="" index=0 cache_count

  [[ -n "$target" ]] || return 2
  : >"$target" || return 1
  tui_log_cache_refresh
  cache_count=$TUI_LOG_CACHE_COUNT
  if ((cache_count == 0)) && [[ -z "$TUI_LOG_PENDING" ]]; then
    printf '(暂无日志)\n' >>"$target"
    return 0
  fi

  ((use_color)) && reset="$BASH_KIT_C_RESET"
  while ((index < cache_count)) || { ((index == cache_count)) && [[ -n "$TUI_LOG_PENDING" ]]; }; do
    if ((index < cache_count)); then
      text="${TUI_LOG_CACHE[index]}"
    else
      text="$TUI_LOG_PENDING_CLEAN"
    fi
    color=""
    prefix="  "
    if [[ "$text" == $'\001'* ]]; then
      kind="${text:1:1}"
      text="${text:2}"
      case "$kind" in
        h)
          prefix='▶ '
          ((use_color)) && color="$BASH_KIT_C_CYAN"
          ;;
        s)
          prefix='✓ '
          ((use_color)) && color="$BASH_KIT_C_GREEN"
          ;;
        w)
          prefix='! '
          ((use_color)) && color="$BASH_KIT_C_YELLOW"
          ;;
        e)
          prefix='✗ '
          ((use_color)) && color="$BASH_KIT_C_RED"
          ;;
        c)
          prefix='$ '
          ((use_color)) && color="$BASH_KIT_C_CYAN"
          ;;
      esac
    fi
    printf '%s%s%s%s\n' "$color" "$prefix" "$text" "$reset" >>"$target"
    index=$((index + 1))
  done
}

# 暂停 TUI 并用 less/more 查看完整日志。
# 用法: tui_view_log
tui_view_log() {
  local pager="" saved="" use_color=1

  if command -v less >/dev/null 2>&1; then
    pager=less
  elif command -v more >/dev/null 2>&1; then
    pager='more'
    use_color=0
  else
    _tui_log w "未找到 less/more；安装 less 后可再次按 v 查看完整日志"
    tui_render
    return 1
  fi

  TUI_VIEW_FILE=$(mktemp "$(temp_dir)/bash-kit-log.XXXXXX") || {
    _tui_log w "无法创建完整日志临时文件"
    tui_render
    return 1
  }
  if ! tui_export_log "$TUI_VIEW_FILE" "$use_color"; then
    _tui_log w "无法导出完整日志"
    rm -f -- "$TUI_VIEW_FILE" 2>/dev/null || true
    TUI_VIEW_FILE=""
    tui_render
    return 1
  fi

  tui_mouse_disable
  printf '\033[?25h\033[?1049l' >&2
  saved="$TUI_SAVED_STTY"
  [[ -n "$saved" ]] && stty "$saved" <&2 2>/dev/null || true

  if [[ "$pager" == "less" ]]; then
    if ((TUI_LOG_FOLLOW)); then
      less -R +G "$TUI_VIEW_FILE" <&2 >&2 || true
    else
      less -R "$TUI_VIEW_FILE" <&2 >&2 || true
    fi
  else
    more "$TUI_VIEW_FILE" <&2 >&2 || true
  fi

  [[ -n "$saved" ]] && stty "$saved" <&2 2>/dev/null || true
  rm -f -- "$TUI_VIEW_FILE" 2>/dev/null || true
  TUI_VIEW_FILE=""
  printf '\033[?1049h\033[?25l\033[H\033[2J' >&2
  tui_mouse_enable
  tui_render
  return 0
}

# TUI 确认框的内部实现，结果写入 TUI_CONFIRM_KEY。
# 用法: _tui_confirm <提示> [默认键] [允许键]
_tui_confirm() {
  local prompt="${1:-继续?}" default="${2:-y}" valid="${3:-yn}"
  local answer=""

  TUI_CONFIRM_KEY=""
  default=$(printf '%s' "$default" | tr '[:upper:]' '[:lower:]')
  valid=$(printf '%s' "$valid" | tr '[:upper:]' '[:lower:]')

  if ((TUI_ASSUME_YES)); then
    return 0
  fi

  if ! ((TUI_ENABLED)); then
    while :; do
      printf '%s: ' "$prompt" >&2
      if ! IFS= read -r answer; then
        printf '\n' >&2
        return 1
      fi
      [[ -n "$answer" ]] || answer="$default"
      answer=$(printf '%s' "$answer" | tr '[:upper:]' '[:lower:]')
      if [[ -n "$answer" && "$valid" == *"$answer"* ]]; then
        TUI_CONFIRM_KEY="$answer"
        return 0
      fi
      printf '无效选择，可用按键: %s\n' "$valid" >&2
    done
  fi

  while :; do
    TUI_PROMPT_TEXT="$prompt"
    TUI_PROMPT_ACTIVE=1
    tui_render

    if ! tui_read_key; then
      TUI_PROMPT_ACTIVE=0
      tui_render
      return 1
    fi

    if tui_handle_key "$TUI_KEY"; then
      tui_render
      continue
    fi

    answer="$TUI_KEY"
    [[ -n "$answer" && "$answer" != "enter" ]] || answer="$default"
    answer=$(printf '%s' "$answer" | tr '[:upper:]' '[:lower:]')
    if [[ -n "$answer" && "$valid" == *"$answer"* ]]; then
      TUI_PROMPT_ACTIVE=0
      # shellcheck disable=SC2034
      TUI_CONFIRM_KEY="$answer"
      tui_render
      return 0
    fi
    printf '\a' >&2
    TUI_PROMPT_TEXT="$prompt  · 无效按键，可用: $valid"
  done
}

# 恢复终端、关闭日志文件并恢复调用方 trap。
# 用法: tui_cleanup
tui_cleanup() {
  local status=$?

  ((TUI_CLEANED)) && return "$status"
  TUI_CLEANED=1
  trap - INT TERM HUP
  TUI_PROMPT_ACTIVE=0
  tui_mouse_disable

  if [[ -n "$TUI_VIEW_FILE" && -f "$TUI_VIEW_FILE" ]]; then
    rm -f -- "$TUI_VIEW_FILE" 2>/dev/null || true
    TUI_VIEW_FILE=""
  fi

  if ((TUI_TTY_INIT)); then
    [[ -n "$TUI_SAVED_STTY" ]] && stty "$TUI_SAVED_STTY" <&2 2>/dev/null || true
    printf '\033[?25h\033[?1049l' >&2
    TUI_TTY_INIT=0
  fi

  if ((TUI_LOG_FD_OPEN)); then
    exec 9<&-
    TUI_LOG_FD_OPEN=0
  fi

  if [[ -n "$TUI_LOG_FILE" && -f "$TUI_LOG_FILE" ]]; then
    rm -f -- "$TUI_LOG_FILE" 2>/dev/null || true
    TUI_LOG_FILE=""
  fi

  TUI_LOG_CACHE=()
  TUI_LOG_CACHE_COUNT=0
  TUI_LOG_PENDING=""
  TUI_LOG_PENDING_CLEAN=""
  tui_restore_traps

  return "$status"
}

# TUI 退出时的 EXIT trap 处理。
# 用法: tui_exit_trap
tui_exit_trap() {
  TUI_EXITING=1
  tui_cleanup
}

# 中断当前 TUI 子进程、恢复终端并以 130 退出。
# 用法: tui_interrupt
tui_interrupt() {
  trap - INT TERM HUP
  if [[ -n "$TUI_CHILD_PID" ]]; then
    kill "$TUI_CHILD_PID" 2>/dev/null || true
    TUI_CHILD_PID=""
  fi
  tui_cleanup
  printf '%s已中断%s\n' "$BASH_KIT_C_YELLOW" "$BASH_KIT_C_RESET" >&2
  exit 130
}

# tui_init 的内部实现：解析选项并初始化终端状态。
# 用法: _tui_init [标题] [选项...]
_tui_init() {
  local title="${1:-Task Console}" confirm_steps="${BASH_KIT_TUI_CONFIRM_STEPS:-0}"
  local dry_run=0 assume_yes=0
  shift || true

  is_truthy "$confirm_steps" && confirm_steps=1 || confirm_steps=0

  while (($# > 0)); do
    case "$1" in
      --dry-run) dry_run=1 ;;
      --yes) assume_yes=1 ;;
      --no-tui) BASH_KIT_NO_TUI=1 ;;
      --tui) BASH_KIT_NO_TUI=0 ;;
      --confirm-steps) confirm_steps=1 ;;
    esac
    shift
  done

  if ((TUI_TTY_INIT || TUI_LOG_FD_OPEN)); then
    tui_cleanup
  fi
  tui_reset_state
  TUI_TITLE="$title"
  TUI_STEP_CONFIRM="$confirm_steps"
  TUI_DRY_RUN=$dry_run
  TUI_ASSUME_YES=$assume_yes
  color_init
  TUI_LOG_FILE=$(mktemp "$(temp_dir)/bash-kit-tui.XXXXXX") || return 1
  if exec 9<"$TUI_LOG_FILE"; then
    TUI_LOG_FD_OPEN=1
  fi
  tui_save_traps
  trap 'tui_exit_trap' EXIT
  trap 'tui_interrupt' INT TERM HUP

  if ! tui_truthy "${BASH_KIT_NO_TUI:-0}" && [[ -t 2 ]]; then
    TUI_ENABLED=1
    TUI_SAVED_STTY=$(stty -g <&2 2>/dev/null || true)
    TUI_TTY_INIT=1
    printf '\033[?1049h\033[?25l\033[H\033[2J' >&2
    trap 'TUI_SIZE_TICK=0' WINCH
    tui_mouse_enable
    tui_render
    return 0
  fi

  TUI_ENABLED=0
  printf '\n%s%s%s\n' "$BASH_KIT_C_BOLD" "$TUI_TITLE" "$BASH_KIT_C_RESET" >&2
  [[ -n "$TUI_CONTEXT" ]] && printf '%s  %s%s\n' "$BASH_KIT_C_DIM" "$TUI_CONTEXT" "$BASH_KIT_C_RESET" >&2
  if ((TUI_DRY_RUN)); then
    printf '%s  DRY-RUN：只展示命令，不执行%s\n' "$BASH_KIT_C_YELLOW" "$BASH_KIT_C_RESET" >&2
  fi
}

# 在逐步确认模式下询问是否执行指定步骤。
# 用法: _tui_step_confirm <id> [标签]
_tui_step_confirm() {
  local id="${1:-}" label="${2:-}"

  ((TUI_STEP_CONFIRM)) || return 0
  ((TUI_STEP_CONFIRM_ALL)) && return 0
  [[ -n "$label" ]] || label="$id"

  TUI_CONFIRM_KEY=""
  if ! _tui_confirm "[$label]  [Enter/y] 逐步  [a] 全部  [n] 跳过" y yan; then
    return 1
  fi

  case "$TUI_CONFIRM_KEY" in
    a) TUI_STEP_CONFIRM_ALL=1 ;;
    n) return 1 ;;
  esac
  return 0
}

# tui_run 的内部实现：执行命令并更新步骤与日志状态。
# 用法: _tui_run <id> [--] <命令...>
_tui_run() {
  local id="${1:-}" command_text="" status=0

  [[ -n "$id" ]] || return 2
  shift || true
  [[ "${1:-}" == "--" ]] && shift
  (($# > 0)) || return 2
  [[ -n "$TUI_LOG_FILE" ]] || _tui_init "$TUI_TITLE"

  if ! tui_find_step "$id"; then
    _tui_step "$id" "$id" ""
  fi
  tui_find_step "$id" || return 1
  if ! _tui_step_confirm "$id" "${TUI_STEP_LABELS[TUI_FOUND_INDEX]}"; then
    _tui_skip "$id" "用户跳过"
    return 0
  fi
  command_text_to command_text "$@"
  TUI_STEP_STATUSES[TUI_FOUND_INDEX]="running"
  TUI_STEP_COMMANDS[TUI_FOUND_INDEX]="$command_text"
  TUI_ACTIVE_INDEX=$TUI_FOUND_INDEX
  TUI_CURRENT_STEP="${TUI_STEP_LABELS[TUI_FOUND_INDEX]} · $command_text"

  if ((TUI_ENABLED)); then
    if [[ -n "${TUI_STEP_DESCS[TUI_FOUND_INDEX]}" ]]; then
      _tui_log h "▶ ${TUI_STEP_LABELS[TUI_FOUND_INDEX]} · ${TUI_STEP_DESCS[TUI_FOUND_INDEX]}"
    else
      _tui_log h "▶ ${TUI_STEP_LABELS[TUI_FOUND_INDEX]}"
    fi
    _tui_log c "$command_text"
    tui_render
  else
    printf '\n%s▶ %s%s\n' "$BASH_KIT_C_CYAN" "$TUI_CURRENT_STEP" "$BASH_KIT_C_RESET" >&2
    _tui_log c "$command_text"
  fi

  if ((TUI_DRY_RUN)); then
    TUI_STEP_STATUSES[TUI_FOUND_INDEX]="dry"
    TUI_ACTIVE_INDEX=-1
    TUI_DRY_COUNT=$((TUI_DRY_COUNT + 1))
    TUI_CURRENT_STEP="${TUI_STEP_LABELS[TUI_FOUND_INDEX]} 未执行（dry-run）"
    if ((TUI_ENABLED)); then
      _tui_log w "[dry-run] 已跳过: $command_text"
      tui_render
    else
      printf '%s- %s%s\n' "$BASH_KIT_C_YELLOW" "$TUI_CURRENT_STEP" "$BASH_KIT_C_RESET" >&2
    fi
    return 0
  fi

  if ((TUI_ENABLED)); then
    "$@" </dev/null >>"$TUI_LOG_FILE" 2>&1 &
    TUI_CHILD_PID=$!
    while kill -0 "$TUI_CHILD_PID" 2>/dev/null; do
      if tui_poll_key; then
        tui_handle_key "$TUI_KEY" || true
      fi
      TUI_SPIN_INDEX=$((TUI_SPIN_INDEX + 1))
      tui_render
    done
    wait "$TUI_CHILD_PID" || status=$?
    TUI_CHILD_PID=""
    TUI_SPIN_INDEX=0
  else
    if "$@" </dev/null; then
      status=0
    else
      status=$?
    fi
  fi

  if ((status == 0)); then
    TUI_STEP_STATUSES[TUI_FOUND_INDEX]="done"
    TUI_ACTIVE_INDEX=-1
    TUI_EXECUTED_COUNT=$((TUI_EXECUTED_COUNT + 1))
    TUI_CURRENT_STEP="${TUI_STEP_LABELS[TUI_FOUND_INDEX]} 完成"
    if ((TUI_ENABLED)); then
      _tui_log s "✓ $TUI_CURRENT_STEP"
      tui_render
    else
      printf '%s✓ %s%s\n' "$BASH_KIT_C_GREEN" "$TUI_CURRENT_STEP" "$BASH_KIT_C_RESET" >&2
    fi
  else
    TUI_STEP_STATUSES[TUI_FOUND_INDEX]="failed"
    TUI_ACTIVE_INDEX=-1
    TUI_FAILED_COUNT=$((TUI_FAILED_COUNT + 1))
    TUI_CURRENT_STEP="${TUI_STEP_LABELS[TUI_FOUND_INDEX]} 失败（exit ${status}）"
    if ((TUI_ENABLED)); then
      _tui_log e "✗ $TUI_CURRENT_STEP"
      tui_render
    else
      printf '%s✗ %s%s\n' "$BASH_KIT_C_RED" "$TUI_CURRENT_STEP" "$BASH_KIT_C_RESET" >&2
    fi
  fi

  return "$status"
}

# task 的内部别名，转调 _tui_step。
# 用法: _task <id> [标签] [说明]
_task() {
  _tui_step "$@"
}

# run 的内部别名，转调 _tui_run。
# 用法: _run <id> [--] <命令...>
_run() {
  _tui_run "$@"
}

# task_begin 的内部别名，转调 _tui_step_begin。
# 用法: _task_begin <id> [消息]
_task_begin() {
  _tui_step_begin "$@"
}

# task_done 的内部别名，转调 _tui_step_done。
# 用法: _task_done <id> [消息]
_task_done() {
  _tui_step_done "$@"
}

# task_fail 的内部别名，转调 _tui_step_fail。
# 用法: _task_fail <id> [消息]
_task_fail() {
  _tui_step_fail "$@"
}

# task_skip 的内部别名，转调 _tui_skip。
# 用法: _task_skip <id> [原因]
_task_skip() {
  _tui_skip "$@"
}

# task_progress 的内部别名，转调 _tui_progress。
# 用法: _task_progress <当前值> <总数> [标签]
_task_progress() {
  _tui_progress "$@"
}

# tui_finish 的内部实现：显示汇总、等待退出并清理终端。
# 用法: _tui_finish [消息] [退出码]
_tui_finish() {
  local message="${1:-完成}" status="${2:-0}" elapsed dry_label=""

  elapsed=$((SECONDS - TUI_START_TIME))
  ((TUI_DRY_COUNT > 0 && TUI_EXECUTED_COUNT == 0)) && dry_label="[dry-run] "
  TUI_DONE=1
  TUI_ACTIVE_INDEX=-1
  TUI_CURRENT_STEP="$message · 用时 ${elapsed}s"
  ((TUI_DRY_COUNT > 0)) && TUI_CURRENT_STEP+=" · $TUI_DRY_COUNT 步未执行"

  if ((TUI_ENABLED)); then
    if ((status == 0)); then
      _tui_log s "✓ ${dry_label}${message} · 用时 ${elapsed}s"
    else
      _tui_log e "✗ ${message} · 用时 ${elapsed}s"
    fi
    tui_render
    while :; do
      tui_read_key || break
      if tui_handle_key "$TUI_KEY"; then
        tui_render
        continue
      fi
      case "$TUI_KEY" in
        enter|q|Q) break ;;
      esac
    done
    tui_cleanup
  else
    if ((status == 0)); then
      printf '\n%s✓ %s%s\n' "$BASH_KIT_C_GREEN" "$dry_label$message · 用时 ${elapsed}s" "$BASH_KIT_C_RESET" >&2
    else
      printf '\n%s✗ %s%s\n' "$BASH_KIT_C_RED" "$message · 用时 ${elapsed}s" "$BASH_KIT_C_RESET" >&2
    fi
  fi

  return "$status"
}
