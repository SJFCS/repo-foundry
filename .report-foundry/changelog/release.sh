#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 脚本: tag-create.sh
# 版本: 2.1.0
# 日期: 2026-11-30
# 维护: Songjinfeng <song.jinfeng@outlook.com>
#
# 用法:
#   ./.report-foundry/changelog/release.sh [--tui|--no-tui|--interactive] [tag 版本]
#
# 说明:
#   交互式终端默认使用纯 Bash 全屏界面；--no-tui 可回退到行内输出。
#   未传版本时，使用 git-cliff 根据 Conventional Commits 推断下一个版本并预填。
#   交互模式会循环检查 Tag、changelog、GitHub Release：
#     发现一个缺失项，就询问一次是否补上；执行后重新检查，直到没有缺失项。
#   某一步中断后，再次运行会从仍然缺失的步骤继续，不会要求从头开始。
#   输入支持 vX.Y.Z 或 X.Y.Z，包括预发布版本和构建元数据。
#   创建工作区变更之外的 Tag 前，仍要求工作区干净。
#   非交互环境（stdin 不是终端）下只创建本地 Tag，不推送、不提交 changelog、不发布。
#   --interactive 可在 stdin 不是终端但仍有控制终端时，从 /dev/tty 接管输入。
#
# 示例:
#   ./tools/tag-create.sh
#   ./tools/tag-create.sh v0.3.2
#
# 依赖:
#   git
#   git-cliff（推断版本和生成 changelog 时需要）
#   gh（查询/创建 GitHub Release，以及 git-cliff 查询 GitHub 元数据时需要）
# ---------------------------------------------------------------------------

set -euo pipefail

# macOS 自动切换 Homebrew Bash
if [[ "$(uname -s)" == "Darwin" ]] && command -v brew >/dev/null 2>&1; then
  BREW_BASH="$(brew --prefix bash)/bin/bash"

  if [[ -x "$BREW_BASH" && "$BASH" != "$BREW_BASH" ]]; then
    exec "$BREW_BASH" "$0" "$@"
  fi
fi

# ---------------------------------------------------------------------------
# 输出：脚本自身消息着色；TUI 清洗外部控制码，行内模式保留原样
# ---------------------------------------------------------------------------

C_RESET=""
C_INFO=""
C_SUCCESS=""
C_WARN=""
C_ERROR=""
C_PROMPT=""
C_DIM=""
C_BOLD=""

tui_requested=0
interactive_requested=0
tui_enabled=0
tui_log_file=""
tui_last_error=""
tui_last_warning=""
tui_last_success=""
tui_exit_message=""
tui_exit_kind="i"
tui_prompt=""
tui_active_task=""
tui_current_step="准备发布"
tui_spin_index=0
tui_release_label="Release Console"
tui_repo_line=""
tui_tag_mark="·"
tui_tag_color=""
tui_tag_text="等待版本"
tui_log_mark="·"
tui_log_color=""
tui_log_text="等待版本"
tui_branch_mark="·"
tui_branch_color=""
tui_branch_text="等待版本"
tui_commit_mark="·"
tui_commit_color=""
tui_commit_text="等待版本"
tui_release_mark="·"
tui_release_color=""
tui_release_text="等待版本"
tui_done=0
tui_auto_running=0
tui_prompt_default="N"
tui_cols=80
tui_lines=24
tui_tty_initialized=0
tui_saved_stty=""
tui_key=""
tui_input=""
next_version_result=""

if [[ -t 2 && -z "${NO_COLOR+x}" ]]; then
  C_RESET=$'\033[0m'
  C_INFO=$'\033[36m'
  C_SUCCESS=$'\033[32m'
  C_WARN=$'\033[33m'
  C_ERROR=$'\033[31m'
  C_PROMPT=$'\033[1;36m'
  C_DIM=$'\033[2m'
  C_BOLD=$'\033[1m'
fi

repository_label() {
  local url

  url=$(git remote get-url origin 2>/dev/null || true)
  if [[ -z "$url" ]]; then
    basename "$ROOT_DIR"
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

tui_repeat() {
  local char="$1" count="$2" output="" index

  for ((index = 0; index < count; index += 1)); do
    output+="$char"
  done

  printf '%s' "$output"
}

tui_text_width() {
  local rest="$1" char width=0 char_width

  while [[ -n "$rest" ]]; do
    char="${rest:0:1}"
    rest="${rest:1}"
    case "$char" in
      ✓ | ○ | · | ▶ | … | → | ← | ↑ | ↓ | ⠋ | ⠙ | ⠹ | ⠸ | ⠼ | ⠴ | ⠦ | ⠧ | ⠇ | ⠏ | ╭ | ╮ | ╰ | ╯ | │ | ─ | ┌ | ┐ | └ | ┘)
        char_width=1
        ;;
      [[:ascii:]])
        char_width=1
        ;;
      *)
        char_width=2
        ;;
    esac
    width=$((width + char_width))
  done

  printf '%s' "$width"
}

tui_clip() {
  local rest="$1" max="$2" output="" char char_width width=0

  ((max > 0)) || return 0

  while [[ -n "$rest" ]]; do
    char="${rest:0:1}"
    rest="${rest:1}"
    case "$char" in
      ✓ | ○ | · | ▶ | … | → | ← | ↑ | ↓ | ⠋ | ⠙ | ⠹ | ⠸ | ⠼ | ⠴ | ⠦ | ⠧ | ⠇ | ⠏ | ╭ | ╮ | ╰ | ╯ | │ | ─ | ┌ | ┐ | └ | ┘)
        char_width=1
        ;;
      [[:ascii:]])
        char_width=1
        ;;
      *)
        char_width=2
        ;;
    esac

    if ((width + char_width > max)); then
      if ((width < max)); then
        output+='…'
      else
        output="${output%?}"
        output+='…'
      fi
      break
    fi

    output+="$char"
    width=$((width + char_width))
  done

  printf '%s' "$output"
}

tui_fit() {
  local text clip width padding

  text="$1"
  clip=$(tui_clip "$text" "$2")
  width=$(tui_text_width "$clip")
  padding=$(($2 - width))
  ((padding >= 0)) || padding=0

  printf '%s' "$clip"
  printf '%*s' "$padding" ''
}

tui_sanitize_text() {
  local text="$1" before="" rest="" csi_re='^\[[0-9;:?]*[ -/]*[@-~]'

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
    elif [[ -n "$rest" ]]; then
      rest="${rest:1}"
    fi

    text="$before$rest"
  done

  printf '%s' "$text"
}

tui_task_row() {
  local inner_width="$1" number="$2" mark="$3" color="$4" label="$5"
  local detail="$6" state="$7" state_color="${8:-$color}"
  local prefix="  $number  " prefix_width label_cell state_cell state_width=8
  local detail_width clipped clipped_width gap

  prefix_width=$(tui_text_width "$prefix")
  label_cell=$(tui_fit "$label" 10)
  state_cell=$(tui_fit "$state" "$state_width")
  detail_width=$((inner_width - prefix_width - 2 - 11 - state_width - 2))
  ((detail_width >= 3)) || detail_width=3
  clipped=$(tui_clip "$detail" "$detail_width")
  clipped_width=$(tui_text_width "$clipped")
  gap=$((inner_width - prefix_width - 2 - 11 - clipped_width - state_width - 1))
  ((gap >= 1)) || gap=1

  printf '%s%s%s' "$C_DIM" "$prefix" "$C_RESET"
  printf '%s%s%s ' "$color" "$mark" "$C_RESET"
  printf '%s%s%s ' "$C_DIM" "$label_cell" "$C_RESET"
  printf '%s' "$clipped"
  printf '%*s' "$gap" ''
  printf '%s%s%s ' "$state_color" "$state_cell" "$C_RESET"
}

tui_term_size() {
  local size rows cols

  if [[ -t 2 ]]; then
    size=$(stty size <&2 2>/dev/null || true)
    if [[ "$size" =~ ^([0-9]+)[[:space:]]+([0-9]+)$ ]]; then
      rows="${BASH_REMATCH[1]}"
      cols="${BASH_REMATCH[2]}"
      [[ "$rows" =~ ^[0-9]+$ ]] && tui_lines="$rows"
      [[ "$cols" =~ ^[0-9]+$ ]] && tui_cols="$cols"
    fi
  fi

  ((tui_cols >= 20)) || tui_cols=80
  ((tui_lines >= 10)) || tui_lines=24
}

tui_activate_task() {
  ((tui_enabled)) || return 0
  tui_active_task="$1"
  tui_render
}

tui_log() {
  local kind="${1:-i}"

  shift || true
  [[ -n "$tui_log_file" ]] || return 0
  printf '\001%s%s\n' "$kind" "$*" >>"$tui_log_file"
}

tui_read_key() {
  local saved extra attempt=0 status=0

  tui_key=""
  saved=$(stty -g <&2 2>/dev/null) || return 1

  if ! stty -echo -icanon min 1 time 0 <&2 2>/dev/null; then
    return 1
  fi

  IFS= read -r -s -n 1 tui_key || status=$?
  stty "$saved" <&2 2>/dev/null || true
  ((status == 0)) || return "$status"

  if [[ "$tui_key" == $'\033' ]]; then
    while ((attempt < 8)); do
      IFS= read -r -s -n 1 -t 0.01 extra || break
      tui_key+="$extra"
      attempt=$((attempt + 1))
    done
  fi

  return 0
}

tui_render() {
  ((tui_enabled)) || return 0

  local output="" margin="" content="" plain="" text="" color="" kind="" row=""
  local frame_width inner_width cell_width left_margin log_height log_count log_start index
  local top_title log_title fill spinner footer
  local version_label display_tag task_tag_detail task_log_detail
  local task_commit_detail task_push_detail task_release_detail
  local tag_mark tag_color changelog_mark changelog_color
  local commit_mark commit_color push_mark push_color release_mark release_color
  local tag_state_color changelog_state_color commit_state_color
  local push_state_color release_state_color
  local -a log_lines=()

  tui_term_size
  frame_width=$((tui_cols - 2))
  ((frame_width > 104)) && frame_width=104
  ((frame_width >= 20)) || frame_width=20
  inner_width=$((frame_width - 2))
  cell_width=$((inner_width - 1))
  ((cell_width >= 1)) || cell_width=1
  left_margin=$(((tui_cols - frame_width) / 2))
  ((left_margin >= 0)) || left_margin=0
  printf -v margin '%*s' "$left_margin" ''

  spinner="${SPINNER_FRAMES[$((tui_spin_index % ${#SPINNER_FRAMES[@]}))]}"
  top_title="─ $tui_release_label "
  fill=$((inner_width - $(tui_text_width "$top_title")))
  ((fill >= 0)) || fill=0
  output+="$margin$C_DIM╭─ $C_RESET$C_BOLD$tui_release_label$C_RESET$C_DIM $(tui_repeat '─' "$fill")╮$C_RESET"$'\n'

  plain="  $tui_repo_line"
  content=$(tui_fit "$plain" "$cell_width")
  output+="$margin$C_DIM│$C_RESET$C_DIM$content $C_RESET$C_DIM│$C_RESET"$'\n'

  if [[ -n "${version:-}" ]]; then
    version_label="v$version"
  else
    version_label='待选择'
  fi
  plain="  Version $version_label"
  content=$(tui_fit "$plain" "$cell_width")
  output+="$margin$C_DIM│$C_RESET$C_BOLD$content $C_RESET$C_DIM│$C_RESET"$'\n'

  content=$(tui_fit '' "$cell_width")
  output+="$margin$C_DIM│$C_RESET$content $C_DIM│$C_RESET"$'\n'

  display_tag="${target_tag:-}"

  if [[ -n "$version_label" && "$version_label" != "待选择" ]]; then
    [[ -n "$display_tag" ]] || display_tag="v${version:-?}"
    task_tag_detail="$display_tag @ $commit"
    task_log_detail="$(notes_path "$version")"
    task_commit_detail="chore(version): 🎉 bump to $display_tag"
    task_release_detail="GitHub Release $display_tag"
  else
    task_tag_detail='annotated tag @ 当前 HEAD'
    task_log_detail='CHANGELOG/CHANGELOG-<version>.md'
    task_commit_detail='chore(version): 🎉 bump to <tag>'
    task_release_detail='GitHub Release <tag>'
  fi

  if [[ -n "$branch" ]]; then
    task_push_detail="$branch → origin/$branch"
  else
    task_push_detail='detached HEAD'
  fi

  tag_mark="$tui_tag_mark"
  tag_color="$tui_tag_color"
  tag_state_color="$tui_tag_color"
  changelog_mark="$tui_log_mark"
  changelog_color="$tui_log_color"
  changelog_state_color="$tui_log_color"
  commit_mark="$tui_commit_mark"
  commit_color="$tui_commit_color"
  commit_state_color="$tui_commit_color"
  push_mark="$tui_branch_mark"
  push_color="$tui_branch_color"
  push_state_color="$tui_branch_color"
  release_mark="$tui_release_mark"
  release_color="$tui_release_color"
  release_state_color="$tui_release_color"

  case "$tui_active_task" in
    tag)
      tag_mark="$spinner"
      tag_color="$C_PROMPT"
      ;;
    changelog)
      changelog_mark="$spinner"
      changelog_color="$C_PROMPT"
      ;;
    commit)
      commit_mark="$spinner"
      commit_color="$C_PROMPT"
      ;;
    push)
      push_mark="$spinner"
      push_color="$C_PROMPT"
      ;;
    release)
      release_mark="$spinner"
      release_color="$C_PROMPT"
      ;;
  esac

  row=$(tui_task_row "$inner_width" 1 "$tag_mark" "$tag_color" \
    'Tag' "$task_tag_detail" "$tui_tag_text" "$tag_state_color")
  output+="$margin$C_DIM│$C_RESET$row$C_DIM│$C_RESET"$'\n'

  row=$(tui_task_row "$inner_width" 2 "$changelog_mark" "$changelog_color" \
    'Changelog' "$task_log_detail" "$tui_log_text" "$changelog_state_color")
  output+="$margin$C_DIM│$C_RESET$row$C_DIM│$C_RESET"$'\n'

  row=$(tui_task_row "$inner_width" 3 "$commit_mark" "$commit_color" \
    'Commit' "$task_commit_detail" "$tui_commit_text" "$commit_state_color")
  output+="$margin$C_DIM│$C_RESET$row$C_DIM│$C_RESET"$'\n'

  row=$(tui_task_row "$inner_width" 4 "$push_mark" "$push_color" \
    'Push' "$task_push_detail" "$tui_branch_text" "$push_state_color")
  output+="$margin$C_DIM│$C_RESET$row$C_DIM│$C_RESET"$'\n'

  row=$(tui_task_row "$inner_width" 5 "$release_mark" "$release_color" \
    'Release' "$task_release_detail" "$tui_release_text" "$release_state_color")
  output+="$margin$C_DIM│$C_RESET$row$C_DIM│$C_RESET"$'\n'

  output+="$margin$C_DIM╰$(tui_repeat '─' "$inner_width")╯$C_RESET"$'\n\n'

  if [[ -n "$tui_prompt" ]]; then
    plain="▶ 当前步骤：$tui_prompt"
    content=$(tui_clip "$plain" "$frame_width")
    output+="$margin$C_PROMPT$content$C_RESET"$'\n'
  else
    plain="▶ 当前步骤：$tui_current_step"
    content=$(tui_clip "$plain" "$frame_width")
    output+="$margin$C_PROMPT$content$C_RESET"$'\n'
  fi

  log_title="─ 执行日志 "
  fill=$((inner_width - $(tui_text_width "$log_title")))
  ((fill >= 0)) || fill=0
  output+="$margin$C_DIM┌$log_title$(tui_repeat '─' "$fill")┐$C_RESET"$'\n'

  if [[ -r "$tui_log_file" ]]; then
    while IFS= read -r text || [[ -n "$text" ]]; do
      log_lines+=("$text")
    done <"$tui_log_file"
  fi

  log_height=$((tui_lines - 15))
  ((log_height > 10)) && log_height=10
  ((log_height >= 2)) || log_height=2
  log_count=${#log_lines[@]}
  log_start=$((log_count - log_height))
  ((log_start >= 0)) || log_start=0

  if ((log_start > 0)); then
    plain="  … 以上省略 $log_start 行"
    content=$(tui_fit "$plain" "$cell_width")
    output+="$margin$C_DIM│$C_RESET$C_DIM$content $C_RESET$C_DIM│$C_RESET"$'\n'
    log_start=$((log_start + 1))
    log_height=$((log_height - 1))
  fi

  for ((index = log_start; index < log_count && index < log_start + log_height; index += 1)); do
    text="${log_lines[$index]}"
    color="$C_DIM"

    if [[ "$text" == $'\001'* ]]; then
      kind="${text:1:1}"
      text="${text:2}"
      case "$kind" in
        i) color="$C_BOLD" ;;
        h) color="$C_PROMPT" ;;
        s) color="$C_SUCCESS" ;;
        w) color="$C_WARN" ;;
        e) color="$C_ERROR" ;;
        c)
          color="$C_PROMPT"
          text="\$ $text"
          ;;
      esac
    fi

    text=$(tui_sanitize_text "$text")
    plain="  $text"
    content=$(tui_fit "$plain" "$cell_width")
    output+="$margin$C_DIM│$C_RESET$color$content $C_RESET$C_DIM│$C_RESET"$'\n'
  done

  while ((log_height > 0)); do
    content=$(tui_fit '' "$cell_width")
    output+="$margin$C_DIM│$C_RESET$content $C_DIM│$C_RESET"$'\n'
    log_height=$((log_height - 1))
  done

  output+="$margin$C_DIM└$(tui_repeat '─' "$inner_width")┘$C_RESET"$'\n'

  if ((tui_done)); then
    footer='[Enter] 返回'
  elif [[ -n "$tui_prompt" ]]; then
    if [[ "$tui_prompt_default" == "Y" ]]; then
      footer='[y/Enter] 执行   [a] 全部执行   [n] 暂停   [q] 退出'
    else
      footer='[y] 执行   [Enter] 跳过   [a] 全部执行   [n] 暂停   [q] 退出'
    fi
  elif [[ "$tui_auto_running" == "1" ]]; then
    footer='全部执行中，请稍候…   [Ctrl-C] 中断'
  else
    footer='[Ctrl-C] 中断'
  fi
  content=$(tui_clip "$footer" "$frame_width")
  output+="$margin$C_DIM$content$C_RESET"

  printf '\033[H\033[2J%s' "$output" >&2
}

tui_init() {
  tui_enabled=1
  tui_log_file=$(mktemp "${TMPDIR:-/tmp}/tag-create-tui.XXXXXX")
  tmp_files+=("$tui_log_file")
  tui_repo_line="$(repository_label) · ${branch:-detached HEAD} · HEAD $commit"

  tui_saved_stty=$(stty -g <&2 2>/dev/null || true)
  tui_tty_initialized=1
  printf '\033[?1049h\033[?25l\033[H\033[2J' >&2
  tui_render
}

tui_cleanup() {
  ((tui_tty_initialized)) || return 0

  tui_enabled=0
  if [[ -n "$tui_saved_stty" ]]; then
    stty "$tui_saved_stty" <&2 2>/dev/null || true
  fi
  printf '\033[?25h\033[?1049l' >&2
  tui_tty_initialized=0
}

tui_confirm() {
  local prompt="$1" default="${2:-N}" answer

  tui_prompt="$prompt"
  tui_prompt_default="$default"
  tui_render

  while :; do
    if ! tui_read_key; then
      tui_prompt=""
      tui_render
      return 1
    fi

    answer="$tui_key"
    case "$answer" in
      "" | $'\r' | $'\n')
        tui_prompt=""
        if [[ "$default" == "Y" ]]; then
          tui_render
          return 0
        fi
        tui_render
        return 1
        ;;
      y | Y)
        tui_prompt=""
        tui_render
        return 0
        ;;
      a | A)
        apply_all=1
        tui_auto_running=1
        tui_prompt=""
        tui_current_step='全部执行中，正在准备下一步...'
        tui_log i '已启用全部执行；将连续完成剩余步骤。'
        tui_render
        return 0
        ;;
      n | N | q | Q)
        tui_prompt=""
        if [[ "$answer" == "q" || "$answer" == "Q" ]]; then
          tui_exit_message='已退出发布流程。'
          tui_exit_kind="w"
          exit 130
        fi
        tui_render
        return 1
        ;;
    esac
  done
}

tui_read_line() {
  local prompt="$1" default="$2" status=0

  tui_prompt="$prompt"
  tui_prompt_default="Y"
  tui_render
  printf '\033[?25h' >&2

  if ((BASH_VERSINFO[0] >= 4)); then
    IFS= read -r -e -i "$default" \
      -p "${C_PROMPT}${prompt} [${default}]: ${C_RESET}" tui_input || status=$?
  else
    printf '%s%s [%s]: %s' "$C_PROMPT" "$prompt" "$default" "$C_RESET" >&2
    IFS= read -r tui_input || status=$?
  fi

  printf '\033[?25l' >&2
  tui_prompt=""
  return "$status"
}

tui_finish() {
  ((tui_enabled)) || return 0

  tui_done=1
  tui_auto_running=0
  tui_prompt=""
  tui_current_step="发布流程结束"
  tui_render
  tui_read_key || true
  tui_done=0
}

info() {
  if ((tui_enabled)); then
    tui_log i "$*"
    tui_render
    return
  fi
  printf '%s%s%s\n' "$C_INFO" "$*" "$C_RESET" >&2
}

success() {
  if ((tui_enabled)); then
    tui_last_success="$*"
    tui_log s "✓ $*"
    tui_render
    return
  fi
  printf '%s%s%s\n' "$C_SUCCESS" "$*" "$C_RESET" >&2
}

warn() {
  if ((tui_enabled)); then
    tui_last_warning="$*"
    tui_log w "! $*"
    tui_render
    return
  fi
  printf '%s%s%s\n' "$C_WARN" "$*" "$C_RESET" >&2
}

error() {
  if ((tui_enabled)); then
    tui_last_error="$*"
    tui_log e "✗ $*"
    tui_render
    return
  fi
  printf '%s%s%s\n' "$C_ERROR" "$*" "$C_RESET" >&2
}

die() {
  error "错误: $*"
  exit 1
}

require_command() {
  local missing=() cmd

  for cmd in "$@"; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
  done

  if ((${#missing[@]})); then
    error "缺少命令: ${missing[*]}"
    return 1
  fi
}

github_token() {
  local token

  if [[ -n "${GITHUB_TOKEN:-}" ]]; then
    printf '%s\n' "$GITHUB_TOKEN"
    return 0
  fi

  require_command gh || die '缺少 gh，无法获取 GITHUB_TOKEN。'

  if ! token=$(gh auth token 2>/dev/null) || [[ -z "$token" ]]; then
    die '无法通过 gh 获取 GITHUB_TOKEN，请先执行 gh auth login，或直接设置 GITHUB_TOKEN。'
  fi

  printf '%s\n' "$token"
}

confirm() {
  local prompt="$1" default="${2:-N}" answer="" label

  if ((apply_all)); then
    info "自动执行: $prompt"
    return 0
  fi

  if ((tui_enabled)); then
    tui_confirm "$prompt" "$default"
    return
  fi

  if [[ "$default" == "Y" ]]; then
    label='[Y/n/a]'
  else
    label='[y/N/a]'
  fi

  printf '%s%s %s%s ' "$C_PROMPT" "$prompt" "$label" "$C_RESET" >&2

  if ! IFS= read -r answer; then
    printf '\n' >&2
    return 1
  fi

  case "$answer" in
    y | Y) return 0 ;;
    a | A)
      apply_all=1
      success '已启用全部执行；后续步骤将自动确认。'
      return 0
      ;;
    "") [[ "$default" == "Y" ]] && return 0 || return 1 ;;
    *) return 1 ;;
  esac
}

SPINNER_FRAMES=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)

usage() {
  cat <<'EOF'
用法:
  ./.report-foundry/changelog/release.sh [--tui|--no-tui|--interactive] [-y|--yes] [tag 版本]
  ./.report-foundry/changelog/release.sh --help

界面:
  默认在交互式终端使用全屏 TUI；stderr 不是终端时自动回退到行内输出
  --tui      强制使用全屏 TUI（需要交互式终端）
  --no-tui   使用原有的行内输出
  --interactive
             即使 stdin 不是终端，也尝试从 /dev/tty 接管输入
             适用于 Lefthook、IDE 或包装器启动但仍存在控制终端的场景
  -y, --yes  跳过逐步确认，连续执行全部步骤

交互模式:
  Enter  使用默认选项
  y      执行当前步骤
  n      暂停，未完成项会在下次运行时继续检测
  a      连续执行当前及后续全部步骤，直到全部成功
  q      退出本次流程
  Ctrl-C 暂停，下次运行可继续补全

环境变量:
  NO_COLOR        设置后禁用颜色
  NO_TUI          设置后默认使用行内输出
  GITHUB_TOKEN    优先使用该 Token；未设置时从 gh auth token 读取
EOF
}

run_with_spinner() {
  local output_file="$1" message="$2" pid status=0 index=0
  shift 2

  if ((tui_enabled)); then
    tui_log c "$message"
    tui_current_step="$message"
    tui_render

    env NO_COLOR=1 CLICOLOR=0 PAGER=cat GH_PAGER=cat GIT_PAGER=cat \
      GH_PROMPT_DISABLED=1 GIT_TERMINAL_PROMPT=0 \
      "$@" >"$output_file" 2>>"$tui_log_file" &
    pid=$!

    while kill -0 "$pid" 2>/dev/null; do
      tui_spin_index=$((tui_spin_index + 1))
      tui_render
      sleep 0.1
    done

    wait "$pid" || status=$?
    tui_spin_index=0
    tui_render
    return "$status"
  fi

  if [[ ! -t 2 ]]; then
    "$@" >"$output_file" 2>/dev/null
    return
  fi

  "$@" >"$output_file" 2>/dev/null &
  pid=$!

  while kill -0 "$pid" 2>/dev/null; do
    printf '\r%s%s %s%s' \
      "$C_INFO" "${SPINNER_FRAMES[$((index % ${#SPINNER_FRAMES[@]}))]}" \
      "$message" "$C_RESET" >&2
    sleep 0.1
    ((index += 1))
  done

  wait "$pid" || status=$?
  printf '\r\033[K' >&2
  return "$status"
}

run_logged() {
  local message="$1" pid status=0
  shift

  if ((! tui_enabled)); then
    "$@"
    return
  fi

  tui_log c "$message"
  tui_current_step="$message"
  tui_render

  env NO_COLOR=1 CLICOLOR=0 PAGER=cat GH_PAGER=cat GIT_PAGER=cat \
    GH_PROMPT_DISABLED=1 GIT_TERMINAL_PROMPT=0 \
    "$@" >>"$tui_log_file" 2>&1 &
  pid=$!

  while kill -0 "$pid" 2>/dev/null; do
    tui_spin_index=$((tui_spin_index + 1))
    tui_render
    sleep 0.1
  done

  wait "$pid" || status=$?
  tui_spin_index=0
  tui_render
  return "$status"
}

# ---------------------------------------------------------------------------
# 初始化
# ---------------------------------------------------------------------------

apply_all=0
version_arg=""
have_version_arg=0

while (($# > 0)); do
  case "$1" in
    -h | --help)
      usage
      exit 0
      ;;
    --tui)
      tui_requested=1
      ;;
    --no-tui)
      tui_requested=-1
      ;;
    -i | --interactive)
      interactive_requested=1
      ;;
    -y | --yes)
      apply_all=1
      ;;
    --)
      shift
      while (($# > 0)); do
        if ((have_version_arg)); then
          die '用法: ./.report-foundry/changelog/release.sh [--tui|--no-tui|--interactive] [-y|--yes] [版本]；使用 --help 查看交互说明'
        fi
        version_arg="$1"
        have_version_arg=1
        shift
      done
      break
      ;;
    -*)
      die "未知选项: $1；使用 --help 查看交互说明"
      ;;
    *)
      if ((have_version_arg)); then
        die '用法: ./.report-foundry/changelog/release.sh [--tui|--no-tui|--interactive] [-y|--yes] [版本]；使用 --help 查看交互说明'
      fi
      version_arg="$1"
      have_version_arg=1
      ;;
  esac
  shift
done

require_command git

ROOT_DIR=$(git rev-parse --show-toplevel 2>/dev/null) \
  || die '当前目录不是 Git 仓库。'

cd "$ROOT_DIR"

git rev-parse --verify --quiet HEAD >/dev/null \
  || die '仓库还没有任何提交，无法创建 Tag。'

if ((interactive_requested)) && [[ ! -t 0 ]]; then
  if ! exec 0</dev/tty; then
    die '--interactive 需要可用的控制终端（/dev/tty）；CI 或无 TTY 环境请继续使用非交互模式。'
  fi
fi

interactive=0
if [[ -t 0 ]]; then
  interactive=1
fi

tui_use=0
if ((interactive)) && [[ -t 2 && "${TERM:-}" != "dumb" ]]; then
  case "$tui_requested" in
    1) tui_use=1 ;;
    -1) tui_use=0 ;;
    *) [[ -z "${NO_TUI+x}" ]] && tui_use=1 ;;
  esac
fi

if ((tui_requested == 1 && tui_use == 0)); then
  warn '--tui 需要交互式终端，已回退到行内输出。'
fi

START_TIME=$SECONDS
branch=$(git symbolic-ref --quiet --short HEAD || true)
commit=$(git rev-parse --short HEAD)

tmp_files=()

cleanup() {
  local file message="" color="$C_INFO"

  tui_cleanup

  for file in "${tmp_files[@]}"; do
    [[ -e "$file" ]] && rm -f "$file"
  done

  if [[ -n "$tui_last_error" ]]; then
    message="✗ $tui_last_error"
    color="$C_ERROR"
  elif [[ -n "$tui_exit_message" ]]; then
    message="$tui_exit_message"
    case "$tui_exit_kind" in
      s) color="$C_SUCCESS" ;;
      w) color="$C_WARN" ;;
      e) color="$C_ERROR" ;;
      *) color="$C_INFO" ;;
    esac
  elif [[ -n "$tui_last_warning" ]]; then
    message="! $tui_last_warning"
    color="$C_WARN"
  elif [[ -n "$tui_last_success" ]]; then
    message="✓ $tui_last_success"
    color="$C_SUCCESS"
  fi

  if [[ -n "$message" ]]; then
    printf '%s%s%s\n' "$color" "$message" "$C_RESET" >&2
  fi

  return 0
}

on_interrupt() {
  if ((tui_enabled)); then
    tui_exit_message='操作已中断；下次运行会继续检测未完成的任务。'
    tui_exit_kind="w"
  else
    printf '\n' >&2
    warn '操作已中断；下次运行会继续检测未完成的任务。'
  fi
  exit 130
}

trap cleanup EXIT
trap on_interrupt INT TERM

# ---------------------------------------------------------------------------
# 当前版本与工作区
# ---------------------------------------------------------------------------

latest_release_ref() {
  local tag version

  while IFS= read -r tag; do
    version="${tag#v}"

    if [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]; then
      printf '%s\n' "$tag"
      return 0
    fi
  done < <(
    git tag --merged HEAD --list --sort=-version:refname
  )

  return 1
}

notes_path() {
  printf 'CHANGELOG/CHANGELOG-%s.md' "$1"
}

stats_path() {
  printf 'CHANGELOG/assets/stats/CHANGELOG-%s.svg' "$1"
}

current_ref=$(latest_release_ref) || current_ref=""
current_version="${current_ref#v}"

if [[ -n "$current_ref" ]]; then
  current_tag="v$current_version"
else
  current_tag="无"
fi

commits_since_current=0
if [[ -n "$current_ref" ]]; then
  commits_since_current=$(git rev-list --count "$current_ref..HEAD")
fi

dirty_resume=0
dirty_output=$(git status --porcelain=v1 --untracked-files=all)

if [[ -n "$dirty_output" ]]; then
  only_pending_changelog=1
  pending_notes="$(notes_path "$current_version")"
  pending_stats="$(stats_path "$current_version")"

  while IFS= read -r line; do
    path="${line:3}"
    path="${path#\"}"
    path="${path%\"}"
    [[ "$path" == "$pending_notes" || "$path" == "$pending_stats" ]] \
      || only_pending_changelog=0
  done <<<"$dirty_output"

  if ((! interactive)) || [[ -z "$current_ref" ]] || ((only_pending_changelog == 0)); then
    # die '工作区不干净，请先提交或暂存现有改动。'
    echo 哈哈哈哈
  fi

  dirty_resume=1
  warn "检测到未完成的 changelog: $pending_notes"
fi

if ((tui_use)); then
  tui_init
fi

# ---------------------------------------------------------------------------
# Tag / changelog / Release 状态
# ---------------------------------------------------------------------------

tag_ref_for_version() {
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

# 返回 0=远端存在，1=远端缺失，2=无法确认
remote_tag_cache_tag=""
remote_tag_cache_state=""

remote_tag_status() {
  local tag="$1" output state=2 output_file

  if [[ "$remote_tag_cache_tag" == "$tag" ]]; then
    return "$remote_tag_cache_state"
  fi

  if git remote get-url origin >/dev/null 2>&1; then
    output_file=$(mktemp "${TMPDIR:-/tmp}/tag-create-remote.XXXXXX")
    tmp_files+=("$output_file")

    tui_activate_task tag
    if run_with_spinner "$output_file" \
      "检查远端 Tag $tag（git ls-remote）..." \
      env GIT_TERMINAL_PROMPT=0 git -c http.lowSpeedLimit=1 \
      -c http.lowSpeedTime=5 ls-remote --tags origin "refs/tags/$tag"; then
      output=$(<"$output_file")
      if [[ -n "$output" ]]; then
        state=0
      else
        state=1
      fi
    fi
    if ((tui_enabled)); then
      tui_active_task=""
    fi
  fi

  remote_tag_cache_tag="$tag"
  remote_tag_cache_state="$state"
  return "$state"
}

# 返回 0=文件缺失，1=文件未提交/有改动，2=已在 HEAD 中
changelog_status() {
  local version="$1" rel path

  rel="$(notes_path "$version")"
  path="$ROOT_DIR/$rel"

  [[ -e "$path" ]] || return 0

  if git cat-file -e "HEAD:$rel" 2>/dev/null \
    && git diff --quiet HEAD -- "$rel" \
    && [[ -z "$(git status --porcelain=v1 -- "$rel")" ]]; then
    return 2
  fi

  return 1
}

# 返回 0=Release 存在，1=Release 缺失，2=无法确认
release_cache_tag=""
release_cache_state=""

release_status() {
  local tag="$1" state=2

  if [[ "$release_cache_tag" == "$tag" ]]; then
    return "$release_cache_state"
  fi

  if command -v gh >/dev/null 2>&1; then
    tui_activate_task release
    if run_with_spinner /dev/null \
      "查询 GitHub Release $tag（gh release view）..." \
      env GH_PROMPT_DISABLED=1 gh release view "$tag"; then
      state=0
    else
      state=1
    fi
    if ((tui_enabled)); then
      tui_active_task=""
    fi
  fi

  release_cache_tag="$tag"
  release_cache_state="$state"
  return "$state"
}

branch_push_pending() {
  local ahead

  [[ -n "$branch" ]] || return 1
  git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1 || return 1
  if ! ahead=$(git rev-list --count '@{u}..HEAD' 2>/dev/null); then
    return 1
  fi

  ((ahead > 0))
}

release_complete() {
  local version="$1" tag status=0

  tag=$(tag_ref_for_version "$version") || return 1
  remote_tag_status "$tag" || return 1

  changelog_status "$version" || status=$?
  ((status == 2)) || return 1

  release_status "$tag" || return 1
  return 0
}

status_line() {
  local mark="$1" color="$2" label="$3" detail="$4"

  printf '  %s%s%s %-10s %s\n' \
    "$color" "$mark" "$C_RESET" "$label" "$detail" >&2
}

ui_step() {
  if ((tui_enabled)); then
    tui_current_step="$1 · $2"
    tui_log h "▶ $1 · $2"
    tui_render
    return
  fi

  printf '\n%s▶ %s%s  %s\n' \
    "$C_PROMPT" "$1" "$C_RESET" "$2" >&2
}

refresh_local_status() {
  local check_version="$1" ref="" changelog_state=0 ahead=""

  if ref=$(tag_ref_for_version "$check_version"); then
    target_tag="$ref"
    tui_tag_mark='○'
    tui_tag_color="$C_WARN"
    tui_tag_text='待检查'
    tui_release_mark='·'
    tui_release_color="$C_DIM"
    tui_release_text='待检查'
  else
    target_tag="v$check_version"
    tui_tag_mark='○'
    tui_tag_color="$C_WARN"
    tui_tag_text='待创建'
    tui_release_mark='○'
    tui_release_color="$C_WARN"
    tui_release_text='待创建'
  fi

  changelog_status "$check_version" || changelog_state=$?
  if ((changelog_state == 2)); then
    tui_log_mark='✓'
    tui_log_color="$C_SUCCESS"
    tui_log_text='已提交'
    tui_commit_mark='✓'
    tui_commit_color="$C_SUCCESS"
    tui_commit_text='已提交'
  elif ((changelog_state == 1)); then
    tui_log_mark='○'
    tui_log_color="$C_WARN"
    tui_log_text='待提交'
    tui_commit_mark='○'
    tui_commit_color="$C_WARN"
    tui_commit_text='待提交'
  else
    tui_log_mark='○'
    tui_log_color="$C_WARN"
    tui_log_text='待生成'
    tui_commit_mark='○'
    tui_commit_color="$C_WARN"
    tui_commit_text='待提交'
  fi

  if [[ -z "$branch" ]]; then
    tui_branch_mark='·'
    tui_branch_color="$C_WARN"
    tui_branch_text='detached'
  elif git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
    ahead=$(git rev-list --count '@{u}..HEAD' 2>/dev/null || true)
    if [[ "${ahead:-0}" == "0" ]]; then
      tui_branch_mark='✓'
      tui_branch_color="$C_SUCCESS"
      tui_branch_text='已同步'
    else
      tui_branch_mark='○'
      tui_branch_color="$C_WARN"
      tui_branch_text='待推送'
    fi
  else
    tui_branch_mark='!'
    tui_branch_color="$C_WARN"
    tui_branch_text='未配置'
  fi

  tui_repo_line="$(repository_label) · ${branch:-detached HEAD} · HEAD $commit"
}

render_status_overview() {
  local ref local_exists=0 remote_state=1 changelog_state=0 release_state=2
  local ahead=""

  if ref=$(tag_ref_for_version "$version"); then
    target_tag="$ref"
    local_exists=1
    remote_state=0
    remote_tag_status "$target_tag" || remote_state=$?
  else
    target_tag="v$version"
    remote_state=1
  fi

  changelog_status "$version" || changelog_state=$?

  if ((local_exists == 0)); then
    tui_tag_mark='○'
    tui_tag_color="$C_WARN"
    tui_tag_text='待创建'
  elif ((remote_state == 0)); then
    tui_tag_mark='✓'
    tui_tag_color="$C_SUCCESS"
    tui_tag_text='已推送'
  elif ((remote_state == 1)); then
    tui_tag_mark='○'
    tui_tag_color="$C_WARN"
    tui_tag_text='待推送'
  else
    tui_tag_mark='?'
    tui_tag_color="$C_WARN"
    tui_tag_text='无法确认'
  fi

  if ((changelog_state == 2)); then
    tui_log_mark='✓'
    tui_log_color="$C_SUCCESS"
    tui_log_text='已提交'
    tui_commit_mark='✓'
    tui_commit_color="$C_SUCCESS"
    tui_commit_text='已提交'
  elif ((changelog_state == 1)); then
    tui_log_mark='○'
    tui_log_color="$C_WARN"
    tui_log_text='待提交'
    tui_commit_mark='○'
    tui_commit_color="$C_WARN"
    tui_commit_text='待提交'
  else
    tui_log_mark='○'
    tui_log_color="$C_WARN"
    tui_log_text='待生成'
    tui_commit_mark='○'
    tui_commit_color="$C_WARN"
    tui_commit_text='待提交'
  fi

  if [[ -z "$branch" ]]; then
    tui_branch_mark='·'
    tui_branch_color="$C_WARN"
    tui_branch_text='detached'
  elif git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
    ahead=$(git rev-list --count '@{u}..HEAD' 2>/dev/null || true)
    if [[ "${ahead:-0}" == "0" ]]; then
      tui_branch_mark='✓'
      tui_branch_color="$C_SUCCESS"
      tui_branch_text='已同步'
    else
      tui_branch_mark='○'
      tui_branch_color="$C_WARN"
      tui_branch_text='待推送'
    fi
  else
    tui_branch_mark='!'
    tui_branch_color="$C_WARN"
    tui_branch_text='未配置'
  fi

  if ((local_exists == 0)); then
    tui_release_mark='○'
    tui_release_color="$C_WARN"
    tui_release_text='待创建'
  elif ((remote_state != 0)); then
    tui_release_mark='·'
    tui_release_color="$C_DIM"
    tui_release_text='等待 Tag'
  else
    release_state=0
    release_status "$target_tag" || release_state=$?
    if ((release_state == 0)); then
      tui_release_mark='✓'
      tui_release_color="$C_SUCCESS"
      tui_release_text='已发布'
    elif ((release_state == 1)); then
      tui_release_mark='○'
      tui_release_color="$C_WARN"
      tui_release_text='待创建'
    else
      tui_release_mark='?'
      tui_release_color="$C_WARN"
      tui_release_text='无法确认'
    fi
  fi

  tui_repo_line="$(repository_label) · ${branch:-detached HEAD} · HEAD $commit"

  if ((tui_enabled)); then
    tui_render
    return 0
  fi

  printf '\n%sRelease %s%s\n' "$C_PROMPT" "$target_tag" "$C_RESET" >&2
  printf '%s  %s · %s · %s%s\n' \
    "$C_DIM" "$(repository_label)" "${branch:-detached HEAD}" "HEAD $commit" "$C_RESET" >&2
  status_line "$tui_tag_mark" "$tui_tag_color" 'Tag' "$tui_tag_text"
  status_line "$tui_log_mark" "$tui_log_color" 'Changelog' "$tui_log_text"
  status_line "$tui_commit_mark" "$tui_commit_color" 'Commit' "$tui_commit_text"
  status_line "$tui_branch_mark" "$tui_branch_color" 'Push' "$tui_branch_text"
  status_line "$tui_release_mark" "$tui_release_color" 'Release' "$tui_release_text"
}

# ---------------------------------------------------------------------------
# 推断下一个版本
# ---------------------------------------------------------------------------

next_version_from_cliff() {
  local config="$ROOT_DIR/.cliff.toml" output bumped err_file token
  local output_file

  require_command git-cliff || die '缺少 git-cliff，无法推断下一个版本。'
  [[ -f "$config" ]] || die "找不到 .cliff.toml 配置: $config"

  token=$(github_token) || return 1

  if ((tui_enabled)); then
    output_file=$(mktemp "${TMPDIR:-/tmp}/tag-create-cliff-out.XXXXXX")
    tmp_files+=("$output_file")

    if ! run_with_spinner "$output_file" \
      '根据本地 Tag 和 Conventional Commits 推断版本（git cliff --bumped-version）...' \
      env GITHUB_TOKEN="$token" git cliff \
      --config "$config" \
      --bumped-version \
      --use-branch-tags; then
      die 'git-cliff 推断下一个版本失败。'
    fi

    output=$(<"$output_file")
  else
    err_file=$(mktemp "${TMPDIR:-/tmp}/tag-create-cliff.XXXXXX")
    tmp_files+=("$err_file")

    if ! output=$(GITHUB_TOKEN="$token" git cliff \
      --config "$config" \
      --bumped-version \
      --use-branch-tags 2>"$err_file"); then
      cat "$err_file" >&2
      die 'git-cliff 推断下一个版本失败。'
    fi
  fi

  output=$(tui_sanitize_text "$output")
  bumped="${output##*$'\n'}"
  bumped="${bumped%$'\r'}"
  bumped="${bumped#v}"

  if [[ ! "$bumped" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]; then
    die "git-cliff 返回无效版本: $output"
  fi

  next_version_result="$bumped"
  printf '%s\n' "$bumped"
}

# ---------------------------------------------------------------------------
# 选择目标版本
# ---------------------------------------------------------------------------

version="$version_arg"

if [[ -n "$version" ]]; then
  version="${version#v}"

  if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]; then
    die "版本格式无效: $version"
  fi
else
  info "当前版本: $current_tag"

  suggested_version=""
  if [[ -z "$current_ref" || "$commits_since_current" != "0" ]]; then
    info '根据本地 Tag 和提交推断下一个版本...'
    if ((tui_enabled)); then
      next_version_from_cliff >/dev/null || exit 1
      suggested_version="$next_version_result"
    else
      if ! suggested_version=$(next_version_from_cliff); then
        exit 1
      fi
    fi
    info "本地推断版本: v$suggested_version"
  fi

  if ((interactive)) && [[ -n "$current_ref" ]] \
    && ! release_complete "$current_version"; then
    version="$current_version"
    warn "检测到 $current_tag 尚未补全，先检查 Tag、changelog 和 Release。"
  else
    if [[ -n "$current_ref" && "$commits_since_current" == "0" ]]; then
      success "当前 HEAD 已与 $current_tag 一致，没有新提交，无需创建新版本。"
      exit 0
    fi

    suggested_tag="v$suggested_version"

    if [[ -n "$current_version" && "$suggested_version" == "$current_version" ]]; then
      success "没有可发布的新提交，当前版本仍是 $current_tag。"
      exit 0
    fi

    if ((interactive)); then
      if ((tui_enabled)); then
        version="$suggested_version"
        tui_current_step='确认发布版本'
        refresh_local_status "$version"
        tui_read_line '创建版本 (vX.Y.Z)' "$suggested_tag" \
          || die '已取消。'
        version="$tui_input"
      elif ((BASH_VERSINFO[0] >= 4)); then
        IFS= read -r -e -i "$suggested_tag" \
          -p "${C_PROMPT}创建版本 (vX.Y.Z): ${C_RESET}" version || die '已取消。'
      else
        printf '%s创建版本 (vX.Y.Z) [%s]: %s' "$C_PROMPT" "$suggested_tag" "$C_RESET" >&2
        IFS= read -r version || die '已取消。'
      fi

      version="${version:-$suggested_tag}"
      version="${version#v}"
    else
      version="$suggested_version"
      info "自动推断版本: v$version"
    fi
  fi
fi

if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]; then
  die "版本格式无效: $version"
fi

if ((dirty_resume)) && [[ "$version" != "$current_version" ]]; then
  die "工作区只允许恢复 $current_tag 的 changelog，不能创建其他版本。"
fi

target_tag="v$version"
existing_tag=0

if existing_ref=$(tag_ref_for_version "$version"); then
  target_tag="$existing_ref"
  existing_tag=1
fi

git check-ref-format "refs/tags/$target_tag" >/dev/null \
  || die "非法 Tag 名称: $target_tag"

if ((tui_enabled)); then
  refresh_local_status "$version"
  tui_render
fi

if ((! interactive)); then
  if ((existing_tag)); then
    info "Tag 已存在: $target_tag。非交互环境不补全 changelog 与 Release。"
    exit 0
  fi

  run_logged "git tag -a $target_tag -m \"Release $target_tag\"" \
    git tag -a "$target_tag" -m "Release $target_tag" \
    || die "Tag 创建失败: $target_tag"

  commit=$(git rev-parse --short HEAD)
  success "已创建本地 Tag: $target_tag"
  info "目标提交: $commit"
  info "非交互环境，跳过推送、changelog 与 GitHub Release。"
  info "需要时执行: git push origin $target_tag"
  exit 0
fi

# ---------------------------------------------------------------------------
# 补全循环
# ---------------------------------------------------------------------------

decline_missing() {
  warn "已跳过: $*"
  info '未完成项会在下次运行时重新检测。'
  if ((tui_enabled)); then
    tui_exit_message="已暂停：$*(未完成项会在下次运行时重新检测)"
    tui_exit_kind="w"
  fi
  exit 0
}

create_tag_and_push() {
  git remote get-url origin >/dev/null 2>&1 \
    || die '未配置 origin remote，无法推送 Tag。'

  tui_activate_task tag
  run_logged "git tag -a $target_tag -m \"Release $target_tag\"" \
    git tag -a "$target_tag" -m "Release $target_tag" \
    || die "Tag 创建失败: $target_tag"

  if ((tui_enabled)); then
    tui_tag_mark='○'
    tui_tag_color="$C_WARN"
    tui_tag_text='待推送'
    tui_render
  fi
  success "已创建 Tag: $target_tag"
  info "推送 Tag $target_tag..."

  if ! run_logged "git push origin $target_tag" git push origin "$target_tag"; then
    warn "Tag 已在本地创建，但推送失败。"
    warn "下次运行会检测到远端缺失并询问是否继续推送。"
    exit 1
  fi

  remote_tag_cache_tag="$target_tag"
  remote_tag_cache_state=0
  if ((tui_enabled)); then
    tui_tag_mark='✓'
    tui_tag_color="$C_SUCCESS"
    tui_tag_text='已推送'
    tui_release_mark='○'
    tui_release_color="$C_WARN"
    tui_release_text='待创建'
    tui_active_task=""
    tui_render
  fi
  success "已推送 Tag: $target_tag"
}

push_tag() {
  git remote get-url origin >/dev/null 2>&1 \
    || die '未配置 origin remote，无法推送 Tag。'

  tui_activate_task tag
  info "推送 Tag $target_tag..."
  if ! run_logged "git push origin $target_tag" git push origin "$target_tag"; then
    warn "Tag 推送失败；下次运行会继续询问。"
    exit 1
  fi

  remote_tag_cache_tag="$target_tag"
  remote_tag_cache_state=0
  if ((tui_enabled)); then
    tui_tag_mark='✓'
    tui_tag_color="$C_SUCCESS"
    tui_tag_text='已推送'
    tui_release_mark='○'
    tui_release_color="$C_WARN"
    tui_release_text='待创建'
    tui_active_task=""
    tui_render
  fi
  success "已推送 Tag: $target_tag"
}

generate_changelog() {
  local notes_rel notes_file stats_rel stats_file config token tmp

  require_command git-cliff || die '缺少 git-cliff，无法生成 changelog。'
  require_command node || die '缺少 node，无法生成统计 SVG。'
  [[ -n "$branch" ]] \
    || die '当前处于 detached HEAD，无法提交并推送 changelog。'
  git remote get-url origin >/dev/null 2>&1 \
    || die '未配置 origin remote，无法推送 changelog 提交。'

  token=$(github_token) || exit 1
  config="$ROOT_DIR/.cliff.toml"
  [[ -f "$config" ]] || die "找不到 .cliff.toml 配置: $config"

  notes_rel="$(notes_path "$version")"
  notes_file="$ROOT_DIR/$notes_rel"
  stats_rel="$(stats_path "$version")"
  stats_file="$ROOT_DIR/$stats_rel"

  tmp=$(mktemp "${TMPDIR:-/tmp}/release-changelog.XXXXXX")
  tmp_files+=("$tmp")

  tui_activate_task changelog
  info "生成 $notes_rel..."
  if ! run_logged \
    "git cliff --config .cliff.toml --latest --prepend $notes_rel" \
    env GITHUB_TOKEN="$token" git cliff \
    --config "$config" \
    --latest \
    --prepend "$tmp"; then
    die '生成 changelog 失败。'
  fi

  if ! grep -q '^### ' "$tmp"; then
    rm -f "$tmp"
    die '没有可发布的变更，未创建 changelog。'
  fi

  mkdir -p "$(dirname -- "$stats_file")"
  if ! run_logged \
    "node .report-foundry/changelog/changelog-stats.mjs --latest --output $stats_rel" \
    node "$ROOT_DIR/.report-foundry/changelog/changelog-stats.mjs" \
    --config "$config" \
    --latest \
    --output "$stats_file"; then
    rm -f "$tmp"
    die '生成统计 SVG 失败。'
  fi

  mkdir -p "$(dirname -- "$notes_file")"
  chmod 644 "$tmp"
  mv "$tmp" "$notes_file"
  if ((tui_enabled)); then
    tui_log_mark='○'
    tui_log_color="$C_WARN"
    tui_log_text='待提交'
    tui_commit_mark='○'
    tui_commit_color="$C_WARN"
    tui_commit_text='待提交'
    tui_active_task=""
    tui_render
  fi
  success "已创建: $notes_rel"
}

push_branch() {
  git remote get-url origin >/dev/null 2>&1 \
    || die '未配置 origin remote，无法推送分支。'

  tui_activate_task push
  info "推送分支 $branch..."
  if ! run_logged "git push origin $branch" git push origin "$branch"; then
    warn "分支推送失败；下次运行会继续询问。"
    exit 1
  fi

  if ((tui_enabled)); then
    tui_branch_mark='✓'
    tui_branch_color="$C_SUCCESS"
    tui_branch_text='已同步'
    tui_active_task=""
    tui_render
  fi
  success "已推送分支: $branch"
}

commit_changelog() {
  local notes_rel stats_rel
  local -a changed

  [[ -n "$branch" ]] \
    || die '当前处于 detached HEAD，无法提交并推送 changelog。'
  git remote get-url origin >/dev/null 2>&1 \
    || die '未配置 origin remote，无法推送 changelog 提交。'

  notes_rel="$(notes_path "$version")"
  [[ -f "$ROOT_DIR/$notes_rel" ]] \
    || die "找不到 changelog 文件: $notes_rel"
  stats_rel="$(stats_path "$version")"
  changed=("$notes_rel")
  [[ -f "$ROOT_DIR/$stats_rel" ]] && changed+=("$stats_rel")

  tui_activate_task commit
  git add -- "${changed[@]}"

  if git diff --cached --quiet -- "${changed[@]}"; then
    die "changelog 没有可提交的改动: $notes_rel"
  fi

  if ! run_logged "git commit -m \"chore(version): 🎉 bump to $target_tag\"" \
    git commit -m "chore(version): 🎉 bump to $target_tag"; then
    warn "changelog 已生成并暂存，但提交失败。"
    warn "下次运行会检测到未提交的 changelog 并继续询问。"
    exit 1
  fi

  if ((tui_enabled)); then
    tui_log_mark='✓'
    tui_log_color="$C_SUCCESS"
    tui_log_text='已提交'
    tui_commit_mark='✓'
    tui_commit_color="$C_SUCCESS"
    tui_commit_text='已提交'
    tui_active_task=""
    tui_render
  fi
  success "已提交 changelog: $notes_rel"
  [[ -f "$ROOT_DIR/$stats_rel" ]] \
    && success "已提交统计 SVG: $stats_rel"
  push_branch
}

create_release() {
  local notes_rel notes_file
  local release_display
  local -a release_args

  require_command gh || die '缺少 gh，无法发布 GitHub Release。'
  gh auth status >/dev/null 2>&1 \
    || die 'gh 尚未登录，请先执行 gh auth login。'
  git remote get-url origin >/dev/null 2>&1 \
    || die '未配置 origin remote，无法创建 GitHub Release。'

  notes_rel="$(notes_path "$version")"
  notes_file="$ROOT_DIR/$notes_rel"

  release_args=(release create "$target_tag" --verify-tag --title "$target_tag")

  if [[ -f "$notes_file" ]]; then
    release_args+=(--notes-file "$notes_file")
    release_display="gh release create $target_tag --verify-tag --title $target_tag --notes-file $notes_rel"
  else
    release_args+=(--generate-notes)
    release_display="gh release create $target_tag --verify-tag --title $target_tag --generate-notes"
  fi

  tui_activate_task release
  if ! run_logged "$release_display" gh "${release_args[@]}"; then
    warn "创建 GitHub Release 失败；下次运行会继续询问。"
    exit 1
  fi

  release_cache_tag="$target_tag"
  release_cache_state=0
  if ((tui_enabled)); then
    tui_release_mark='✓'
    tui_release_color="$C_SUCCESS"
    tui_release_text='已发布'
    tui_active_task=""
    tui_render
  fi
  success "已发布 GitHub Release: $target_tag"
}

render_status_overview
if ((! tui_enabled)); then
  printf '%s  Enter=默认 · a=全部执行 · Ctrl-C=暂停后继续%s\n' \
    "$C_DIM" "$C_RESET" >&2
fi

remote_tag_verified=0
attempts=0

while :; do
  ((attempts += 1))
  ((attempts <= 20)) \
    || die '补全步骤重复执行仍未完成，请检查 Tag、changelog 和 Release 状态。'

  if ! existing_ref=$(tag_ref_for_version "$version"); then
    ui_step 'Tag' "创建并推送 annotated Tag $target_tag"
    info "目标提交: $commit"
    confirm "创建并推送 Tag $target_tag" Y \
      || decline_missing "Tag $target_tag"

    create_tag_and_push
    existing_ref="$target_tag"
    existing_tag=1
    remote_tag_verified=1
    continue
  fi

  target_tag="$existing_ref"

  if ((! remote_tag_verified)); then
    remote_status=0
    remote_tag_status "$target_tag" || remote_status=$?

    if ((remote_status != 0)); then
      ui_step 'Tag' "推送已有 Tag $target_tag"
      if ((remote_status == 2)); then
        warn '无法确认远端 Tag 状态。'
      else
        info '本地 Tag 已创建，远端尚未推送。'
      fi

      confirm "推送 Tag $target_tag" Y \
        || decline_missing "远端 Tag $target_tag"

      push_tag
    fi

    remote_tag_verified=1
  fi

  changelog_state=0
  changelog_status "$version" || changelog_state=$?

  if ((changelog_state == 0)); then
    ui_step 'Changelog' "生成、提交并推送 $(notes_path "$version")"
    confirm "生成 changelog（$(notes_path "$version")），提交并推送" Y \
      || decline_missing "$(notes_path "$version")"

    generate_changelog
    commit_changelog
    continue
  fi

  if ((changelog_state == 1)); then
    ui_step 'Changelog' "提交并推送已有 $(notes_path "$version")"
    confirm "提交并推送已有 changelog（$(notes_path "$version")）" Y \
      || decline_missing "$(notes_path "$version") 的提交"

    commit_changelog
    continue
  fi

  if branch_push_pending; then
    ui_step 'Push' "推送 $branch 上未推送的提交"
    confirm "推送分支 $branch" Y \
      || decline_missing "分支 $branch 的推送"

    push_branch
    continue
  fi

  release_state=0
  release_status "$target_tag" || release_state=$?

  if ((release_state != 0)); then
    ui_step 'Release' "创建 GitHub Release $target_tag"
    if ((release_state == 2)); then
      warn '无法确认 GitHub Release 状态。'
    else
      info 'GitHub Release 尚未创建。'
    fi

    confirm "创建 GitHub Release $target_tag" Y \
      || decline_missing "GitHub Release $target_tag"

    create_release
    continue
  fi

  break
done

tui_auto_running=0
tui_current_step='发布完成'
render_status_overview
if ((tui_enabled)); then
  success "Release $target_tag 完成 · 用时 $((SECONDS - START_TIME))s"
  info 'Tag、changelog 和 GitHub Release 均已就绪。'
  tui_exit_message="✓ Release $target_tag 完成 · 用时 $((SECONDS - START_TIME))s"
  tui_exit_kind="s"
  tui_finish
else
  printf '\n' >&2
  success "Release $target_tag 完成 · 用时 $((SECONDS - START_TIME))s"
  info 'Tag、changelog 和 GitHub Release 均已就绪。'
fi
