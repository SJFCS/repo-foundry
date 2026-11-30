# @module ui/select/internal
# Depends: core/boolean core/color ui/text
# shellcheck shell=bash

BASH_KIT_SELECTION=""
BASH_KIT_SELECTIONS=()

BKS_LIST_ACTIVE=0
BKS_LIST_INTERRUPTED=0
BKS_LIST_MULTI=0
BKS_LIST_TITLE=""
BKS_LIST_QUERY=""
BKS_LIST_CURSOR=0
BKS_LIST_KEY=""
BKS_LIST_STTY=""
BKS_LIST_COLS=80
BKS_LIST_LINES=24
BKS_LIST_TRAPS_SAVED=0
BKS_LIST_EXITING=0
BKS_LIST_OLD_EXIT_TRAP=""
BKS_LIST_OLD_INT_TRAP=""
BKS_LIST_OLD_TERM_TRAP=""
BKS_LIST_OLD_HUP_TRAP=""
BKS_LIST_ITEMS=()
BKS_LIST_MARKS=()
BKS_LIST_VISIBLE=()

# 生成选择器边框使用的水平分隔线。
# 用法: list_select_rule <数量>
list_select_rule() {
  ui_text_rule "${1:-0}"
}

# 刷新选择器使用的终端行数和列数。
# 用法: list_select_term_size
list_select_term_size() {
  local size rows cols

  if [[ -t 2 ]]; then
    size=$(stty size <&2 2>/dev/null || true)
    if [[ "$size" =~ ^([0-9]+)[[:space:]]+([0-9]+)$ ]]; then
      rows="${BASH_REMATCH[1]}"
      cols="${BASH_REMATCH[2]}"
      [[ "$rows" =~ ^[0-9]+$ ]] && BKS_LIST_LINES="$rows"
      [[ "$cols" =~ ^[0-9]+$ ]] && BKS_LIST_COLS="$cols"
    fi
  fi

  ((BKS_LIST_LINES >= 10)) || BKS_LIST_LINES=24
  ((BKS_LIST_COLS >= 20)) || BKS_LIST_COLS=80
}

# 判断模式字符是否按顺序出现在文本中，忽略大小写。
# 用法: list_select_fuzzy_match <模式> <文本>
list_select_fuzzy_match() {
  local needle="$1" haystack="$2"
  local needle_length="${#1}" haystack_length="${#2}"
  local needle_index=0 haystack_index=0 needle_char haystack_char
  local found had_nocasematch=0

  if shopt -q nocasematch; then
    had_nocasematch=1
  fi
  shopt -s nocasematch

  while ((needle_index < needle_length)); do
    needle_char="${needle:needle_index:1}"
    found=0
    while ((haystack_index < haystack_length)); do
      haystack_char="${haystack:haystack_index:1}"
      haystack_index=$((haystack_index + 1))
      if [[ "$haystack_char" == "$needle_char" ]]; then
        found=1
        break
      fi
    done

    if ((!found)); then
      ((had_nocasematch)) || shopt -u nocasematch
      return 1
    fi
    needle_index=$((needle_index + 1))
  done

  ((had_nocasematch)) || shopt -u nocasematch
  return 0
}

# 根据当前查询刷新可见选项并修正光标位置。
# 用法: list_select_filter
list_select_filter() {
  local index=0 item

  BKS_LIST_VISIBLE=()
  while ((index < ${#BKS_LIST_ITEMS[@]})); do
    item="${BKS_LIST_ITEMS[index]}"
    if [[ -z "$BKS_LIST_QUERY" ]] ||
      list_select_fuzzy_match "$BKS_LIST_QUERY" "$item"; then
      BKS_LIST_VISIBLE+=("$index")
    fi
    index=$((index + 1))
  done

  if ((BKS_LIST_CURSOR >= ${#BKS_LIST_VISIBLE[@]})); then
    BKS_LIST_CURSOR=$((${#BKS_LIST_VISIBLE[@]} - 1))
  fi
  ((BKS_LIST_CURSOR >= 0)) || BKS_LIST_CURSOR=0
}

# 读取一个选择器按键并写入 BKS_LIST_KEY。
# 用法: list_select_read_key
list_select_read_key() {
  local key="" rest=""

  if ! IFS= read -r -s -n 1 -t 1 key; then
    if ((BKS_LIST_INTERRUPTED)); then
      BKS_LIST_KEY=""
      return 1
    fi
    BKS_LIST_KEY=TIMEOUT
    return 0
  fi

  if ((BKS_LIST_INTERRUPTED)); then
    BKS_LIST_KEY=""
    return 1
  fi

  if [[ -z "$key" ]]; then
    BKS_LIST_KEY=ENTER
    return 0
  fi

  if [[ "$key" == $'\033' ]]; then
    if IFS= read -r -s -n 1 -t 1 rest; then
      if [[ "$rest" == "[" || "$rest" == "O" ]]; then
        IFS= read -r -s -n 1 -t 1 rest || rest=""
        case "$rest" in
          A) key=UP ;;
          B) key=DOWN ;;
          H) key=HOME ;;
          F) key=END ;;
        esac
      else
        key=$'\033'
      fi
    else
      key=$'\033'
    fi
  fi

  BKS_LIST_KEY="$key"
  return 0
}

# 保存调用方原有的 EXIT/INT/TERM/HUP trap。
# 用法: list_select_save_traps
list_select_save_traps() {
  BKS_LIST_OLD_EXIT_TRAP=$(trap -p EXIT)
  BKS_LIST_OLD_INT_TRAP=$(trap -p INT)
  BKS_LIST_OLD_TERM_TRAP=$(trap -p TERM)
  BKS_LIST_OLD_HUP_TRAP=$(trap -p HUP)
  BKS_LIST_TRAPS_SAVED=1
}

# 从 trap -p 输出中提取并执行原 trap 动作。
# 用法: list_select_run_trap_action <trap 定义>
list_select_run_trap_action() {
  local spec="${1:-}" action=""

  [[ -n "$spec" ]] || return 0
  action="${spec#trap -- }"
  eval "set -- $action"
  (($# >= 2)) || return 0
  [[ "$1" == "-" ]] || eval "$1"
}

# 恢复调用方原有的 EXIT/INT/TERM/HUP trap。
# 用法: list_select_restore_traps
list_select_restore_traps() {
  ((BKS_LIST_TRAPS_SAVED)) || return 0
  BKS_LIST_TRAPS_SAVED=0
  trap - EXIT INT TERM HUP

  [[ -n "$BKS_LIST_OLD_INT_TRAP" ]] && eval "$BKS_LIST_OLD_INT_TRAP"
  [[ -n "$BKS_LIST_OLD_TERM_TRAP" ]] && eval "$BKS_LIST_OLD_TERM_TRAP"
  [[ -n "$BKS_LIST_OLD_HUP_TRAP" ]] && eval "$BKS_LIST_OLD_HUP_TRAP"

  if ((BKS_LIST_EXITING)); then
    list_select_run_trap_action "$BKS_LIST_OLD_EXIT_TRAP"
  elif [[ -n "$BKS_LIST_OLD_EXIT_TRAP" ]]; then
    eval "$BKS_LIST_OLD_EXIT_TRAP"
  fi

  BKS_LIST_OLD_EXIT_TRAP=""
  BKS_LIST_OLD_INT_TRAP=""
  BKS_LIST_OLD_TERM_TRAP=""
  BKS_LIST_OLD_HUP_TRAP=""
}

# 退出交替屏幕、恢复终端状态和 trap。
# 用法: list_select_cleanup
list_select_cleanup() {
  ((BKS_LIST_ACTIVE)) || return 0
  BKS_LIST_ACTIVE=0
  trap - INT TERM HUP

  if [[ -n "$BKS_LIST_STTY" ]]; then
    stty "$BKS_LIST_STTY" <&2 2>/dev/null || true
  fi
  printf '\033[?25h\033[?1049l' >&2
  list_select_restore_traps
}

# 选择器退出时的 EXIT trap 处理。
# 用法: list_select_exit_trap
list_select_exit_trap() {
  BKS_LIST_EXITING=1
  list_select_cleanup
}

# 选择器收到中断信号时标记中断并清理终端。
# 用法: list_select_interrupt
list_select_interrupt() {
  BKS_LIST_INTERRUPTED=1
  list_select_cleanup
}

# 根据当前查询、光标和选项重绘选择器界面。
# 用法: list_select_render
list_select_render() {
  ((BKS_LIST_ACTIVE)) || return 0

  local frame inner left cell margin="" output="" plain="" content="" rule=""
  local fill fill_width visible total selected index
  local height start end cursor prefix marker label label_clip label_width
  local prefix_width available padding row row_color row_padding
  local query help

  list_select_term_size
  frame=$((BKS_LIST_COLS - 2))
  ((frame > 88)) && frame=88
  ((frame < 32)) && frame=32
  inner=$((frame - 2))
  cell=$((inner - 1))
  left=$(((BKS_LIST_COLS - frame) / 2))
  ((left >= 0)) || left=0
  printf -v margin '%*s' "$left" ''

  visible=${#BKS_LIST_VISIBLE[@]}
  total=${#BKS_LIST_ITEMS[@]}
  selected=0
  index=0
  while ((index < total)); do
    if ((BKS_LIST_MARKS[index])); then
      selected=$((selected + 1))
    fi
    index=$((index + 1))
  done

  height=$((BKS_LIST_LINES - 6))
  ((height > 14)) && height=14
  ((height >= 3)) || height=3
  start=0
  if ((BKS_LIST_CURSOR >= height)); then
    start=$((BKS_LIST_CURSOR - height + 1))
  fi
  if ((start + height > visible)); then
    start=$((visible - height))
    ((start >= 0)) || start=0
  fi
  end=$((start + height))
  ((end <= visible)) || end=$visible

  ui_text_width_to fill_width "─ ${BKS_LIST_TITLE} "
  fill=$((inner - fill_width))
  ((fill >= 0)) || fill=0
  ui_text_rule_to rule "$fill"
  output+="$margin${BASH_KIT_C_DIM}╭─ $BASH_KIT_C_RESET$BASH_KIT_C_BOLD${BKS_LIST_TITLE}$BASH_KIT_C_RESET${BASH_KIT_C_DIM} ${rule}╮$BASH_KIT_C_RESET"$'\n'

  query="${BKS_LIST_QUERY}_"
  if [[ -z "$BKS_LIST_QUERY" ]]; then
    plain="  / 输入即筛选…"
  else
    plain="  / $query"
  fi
  ui_text_fit_to content "$plain" "$cell"
  output+="$margin${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET$BASH_KIT_C_DIM$content $BASH_KIT_C_RESET${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET"$'\n'

  if ((BKS_LIST_MULTI)); then
    plain="  $visible/$total · 已选 $selected"
  else
    plain="  $visible/$total · Enter 选择当前项"
  fi
  ui_text_fit_to content "$plain" "$cell"
  output+="$margin${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET$BASH_KIT_C_DIM$content $BASH_KIT_C_RESET${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET"$'\n'

  ui_text_fit_to content '' "$cell"
  output+="$margin${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET$content ${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET"$'\n'

  if ((visible == 0)); then
    plain="  无匹配结果"
    ui_text_fit_to content "$plain" "$cell"
    output+="$margin${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET$BASH_KIT_C_DIM$content $BASH_KIT_C_RESET${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET"$'\n'
  else
    index=$start
    while ((index < end)); do
      cursor="${BKS_LIST_VISIBLE[index]}"
      label="${BKS_LIST_ITEMS[cursor]}"
      prefix="  "
      if ((index == BKS_LIST_CURSOR)); then
        prefix+="▶ "
      else
        prefix+="  "
      fi
      if ((BKS_LIST_MULTI)); then
        if ((BKS_LIST_MARKS[cursor])); then
          marker="[x] "
        else
          marker="[ ] "
        fi
        prefix+="$marker"
      fi

      ui_text_width_to prefix_width "$prefix"
      available=$((inner - prefix_width - 2))
      ((available >= 1)) || available=1
      ui_text_clip_to label_clip "$label" "$available"
      ui_text_width_to label_width "$label_clip"
      padding=$((inner - prefix_width - label_width - 2))
      ((padding >= 0)) || padding=0
      printf -v row_padding '%*s' "$padding" ''
      row="$prefix$label_clip$row_padding  "

      row_color="$BASH_KIT_C_RESET"
      if ((index == BKS_LIST_CURSOR)); then
        row_color="$BASH_KIT_C_CYAN$BASH_KIT_C_BOLD"
      elif ((BKS_LIST_MARKS[cursor])); then
        row_color="$BASH_KIT_C_GREEN"
      fi

      output+="$margin${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET$row_color$row$BASH_KIT_C_RESET${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET"$'\n'
      index=$((index + 1))
    done
  fi

  index=${#BKS_LIST_VISIBLE[@]}
  if ((visible == 0)); then
    index=1
  fi
  end=$((start + height))
  ((end <= visible)) || end=$visible
  ((visible == 0)) && end=1
  index=$end
  while ((index < start + height)); do
    ui_text_fit_to content '' "$cell"
    output+="$margin${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET$content ${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET"$'\n'
    index=$((index + 1))
  done

  if ((BKS_LIST_MULTI)); then
    help="↑↓ 移动  Space/Tab 多选  Enter 确认  Ctrl-A 全选  Ctrl-D 清空  Esc 取消"
  else
    help="↑↓ 移动  Enter 选择  Esc 取消  输入即筛选  ⌫ 删除  Ctrl-U 清空"
  fi
  ui_text_fit_to content "  $help" "$cell"
  output+="$margin${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET$BASH_KIT_C_DIM$content $BASH_KIT_C_RESET${BASH_KIT_C_DIM}│$BASH_KIT_C_RESET"$'\n'
  ui_text_rule_to rule "$inner"
  output+="$margin${BASH_KIT_C_DIM}╰${rule}╯$BASH_KIT_C_RESET"$'\n'

  printf '\033[H\033[2J%s' "$output" >&2
}

# 记录选择结果、清理终端并输出选中项。
# 用法: list_select_finish
list_select_finish() {
  local marker index total selected=0

  if ((BKS_LIST_MULTI)); then
    total=${#BKS_LIST_ITEMS[@]}
    index=0
    while ((index < total)); do
      if ((BKS_LIST_MARKS[index])); then
        selected=$((selected + 1))
      fi
      index=$((index + 1))
    done

    if ((selected == 0 && ${#BKS_LIST_VISIBLE[@]} > 0)); then
      marker="${BKS_LIST_VISIBLE[BKS_LIST_CURSOR]}"
      BKS_LIST_MARKS[marker]=1
    fi

    BASH_KIT_SELECTIONS=()
    index=0
    while ((index < total)); do
      if ((BKS_LIST_MARKS[index])); then
        BASH_KIT_SELECTIONS+=("${BKS_LIST_ITEMS[index]}")
      fi
      index=$((index + 1))
    done
  else
    marker="${BKS_LIST_VISIBLE[BKS_LIST_CURSOR]}"
    BASH_KIT_SELECTION="${BKS_LIST_ITEMS[marker]}"
  fi

  list_select_cleanup
  if ((BKS_LIST_MULTI)); then
    for marker in "${BASH_KIT_SELECTIONS[@]}"; do
      printf '%s\n' "$marker"
    done
  else
    printf '%s\n' "$BASH_KIT_SELECTION"
  fi
  return 0
}

# list_select 的内部实现：解析参数并运行选择循环。
# 用法: _list_select [--multi] [--title <标题>] [--] <选项...>
_list_select() {
  local multi=0 title="选择列表" item key total

  if ((BKS_LIST_ACTIVE)); then
    printf 'list_select: 已经有选择器正在运行\n' >&2
    return 2
  fi

  while (($# > 0)); do
    case "$1" in
      --multi)
        multi=1
        shift
        ;;
      --title)
        shift
        title="${1:-选择列表}"
        shift || true
        ;;
      --title=*)
        title="${1#--title=}"
        shift
        ;;
      --)
        shift
        break
        ;;
      -*)
        printf 'list_select: 未知参数 %s\n' "$1" >&2
        return 2
        ;;
      *)
        break
        ;;
    esac
  done

  BASH_KIT_SELECTION=""
  BASH_KIT_SELECTIONS=()
  BKS_LIST_ITEMS=()
  BKS_LIST_MARKS=()
  BKS_LIST_VISIBLE=()
  BKS_LIST_QUERY=""
  BKS_LIST_CURSOR=0
  BKS_LIST_KEY=""
  BKS_LIST_STTY=""
  BKS_LIST_COLS=80
  BKS_LIST_LINES=24
  BKS_LIST_INTERRUPTED=0
  BKS_LIST_EXITING=0
  BKS_LIST_MULTI=$multi
  BKS_LIST_TITLE=$(ui_text_sanitize "$title")

  while (($# > 0)); do
    BKS_LIST_ITEMS+=("$(ui_text_sanitize "$1")")
    BKS_LIST_MARKS+=(0)
    shift
  done

  total=${#BKS_LIST_ITEMS[@]}
  if ((total == 0)); then
    printf 'list_select: 至少需要一个选项\n' >&2
    return 2
  fi
  if ! is_tty 0 || ! is_tty 2; then
    printf 'list_select: 需要交互终端（stdin 和 stderr 必须是 TTY）\n' >&2
    return 2
  fi

  color_init
  list_select_filter
  BKS_LIST_STTY=$(stty -g <&2 2>/dev/null) || {
    printf 'list_select: 无法读取终端状态\n' >&2
    return 2
  }
  BKS_LIST_ACTIVE=1
  printf '\033[?1049h\033[?25l' >&2
  stty -echo -icanon -isig min 1 time 0 <&2 2>/dev/null || {
    list_select_cleanup
    return 2
  }
  list_select_save_traps
  trap 'list_select_exit_trap' EXIT
  trap 'list_select_interrupt' INT TERM HUP
  list_select_render

  while :; do
    if ! list_select_read_key; then
      list_select_cleanup
      return 1
    fi
    if ((BKS_LIST_INTERRUPTED)); then
      list_select_cleanup
      return 1
    fi
    key="$BKS_LIST_KEY"
    if [[ "$key" == "TIMEOUT" ]]; then
      continue
    fi

    case "$key" in
      UP|CTRL_P)
        if ((BKS_LIST_CURSOR > 0)); then
          BKS_LIST_CURSOR=$((BKS_LIST_CURSOR - 1))
        fi
        ;;
      DOWN|CTRL_N)
        if ((BKS_LIST_CURSOR + 1 < ${#BKS_LIST_VISIBLE[@]})); then
          BKS_LIST_CURSOR=$((BKS_LIST_CURSOR + 1))
        fi
        ;;
      HOME)
        BKS_LIST_CURSOR=0
        ;;
      END)
        BKS_LIST_CURSOR=$((${#BKS_LIST_VISIBLE[@]} - 1))
        ((BKS_LIST_CURSOR >= 0)) || BKS_LIST_CURSOR=0
        ;;
      ENTER|$'\r'|$'\n')
        if ((${#BKS_LIST_VISIBLE[@]} > 0)); then
          list_select_finish
          return 0
        fi
        ;;
      $'\033'|$'\003')
        list_select_cleanup
        return 1
        ;;
      $'\177'|$'\b')
        if [[ -n "$BKS_LIST_QUERY" ]]; then
          BKS_LIST_QUERY="${BKS_LIST_QUERY%?}"
          BKS_LIST_CURSOR=0
          list_select_filter
        fi
        ;;
      $'\025')
        BKS_LIST_QUERY=""
        BKS_LIST_CURSOR=0
        list_select_filter
        ;;
      $'\001')
        if ((BKS_LIST_MULTI)); then
          for item in "${BKS_LIST_VISIBLE[@]}"; do
            BKS_LIST_MARKS[item]=1
          done
        fi
        ;;
      $'\004')
        if ((BKS_LIST_MULTI)); then
          total=${#BKS_LIST_ITEMS[@]}
          item=0
          while ((item < total)); do
            BKS_LIST_MARKS[item]=0
            item=$((item + 1))
          done
        fi
        ;;
      $'\016')
        if ((BKS_LIST_CURSOR + 1 < ${#BKS_LIST_VISIBLE[@]})); then
          BKS_LIST_CURSOR=$((BKS_LIST_CURSOR + 1))
        fi
        ;;
      $'\020')
        if ((BKS_LIST_CURSOR > 0)); then
          BKS_LIST_CURSOR=$((BKS_LIST_CURSOR - 1))
        fi
        ;;
      ' ')
        if ((BKS_LIST_MULTI && ${#BKS_LIST_VISIBLE[@]} > 0)); then
          item="${BKS_LIST_VISIBLE[BKS_LIST_CURSOR]}"
          if ((BKS_LIST_MARKS[item])); then
            BKS_LIST_MARKS[item]=0
          else
            BKS_LIST_MARKS[item]=1
          fi
          if ((BKS_LIST_CURSOR + 1 < ${#BKS_LIST_VISIBLE[@]})); then
            BKS_LIST_CURSOR=$((BKS_LIST_CURSOR + 1))
          fi
        elif ((!BKS_LIST_MULTI)); then
          BKS_LIST_QUERY+=" "
          BKS_LIST_CURSOR=0
          list_select_filter
        fi
        ;;
      $'\t')
        if ((BKS_LIST_MULTI && ${#BKS_LIST_VISIBLE[@]} > 0)); then
          item="${BKS_LIST_VISIBLE[BKS_LIST_CURSOR]}"
          if ((BKS_LIST_MARKS[item])); then
            BKS_LIST_MARKS[item]=0
          else
            BKS_LIST_MARKS[item]=1
          fi
          if ((BKS_LIST_CURSOR + 1 < ${#BKS_LIST_VISIBLE[@]})); then
            BKS_LIST_CURSOR=$((BKS_LIST_CURSOR + 1))
          fi
        fi
        ;;
      *)
        if [[ -n "$key" && "$key" != [[:cntrl:]] ]]; then
          BKS_LIST_QUERY+="$key"
          BKS_LIST_CURSOR=0
          list_select_filter
        fi
        ;;
    esac

    list_select_render
  done
}
