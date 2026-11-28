#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 脚本: issue-github-czg.sh
# 版本: 1.0.1
# 日期: 2026-11-28
# 维护: SongJinfeng <song.jinfeng@outlook.com>
#
# 用法:
#   ./tool/issue-github-czg.sh [czg 参数...]
#
# 说明:
#   从 GitHub 拉取 issue，多选“类型 + issue”后，通过 CZG_ISSUES 变量
#   把引用传给 czg，生成提交信息。
#
# 环境变量:
#   CZ_ISSUE_STATE   issue 状态，默认 open
#   CZ_ISSUE_LIMIT   最大拉取数量，默认 100
#   CZ_ISSUE_PREFIX  只显示 closes 或 refs 一种类型
#
# 依赖: gh fzf czg
# ---------------------------------------------------------------------------
set -euo pipefail

# 检查命令是否存在，缺失时一次性列出后返回非零。
require_command() {
  local missing=() cmd
  for cmd in "$@"; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
  done
  if ((${#missing[@]})); then
    printf '缺少命令: %s\n' "${missing[*]}" >&2
    return 1
  fi
}

require_command gh fzf czg

# 解析 remote URL 的主机名，兼容 https、ssh 和 scp 风格地址。
remote_host() {
  local url="$1" host
  case "$url" in
    *://*)
      host="${url#*://}"
      host="${host%%/*}"
      ;;
    *:*)
      host="${url%%:*}"
      ;;
    *)
      host=""
      ;;
  esac
  host="${host##*@}"
  printf '%s' "${host%%:*}"
}

# 从 remote URL 提取 owner/repo，兼容 https、ssh 和 scp 风格地址。
remote_repository() {
  local url="$1" path
  case "$url" in
    *://*)
      path="${url#*://}"
      path="${path#*/}"
      ;;
    *:*)
      path="${url#*:}"
      ;;
    *)
      return 1
      ;;
  esac

  path="${path%/}"
  path="${path%.git}"
  case "$path" in
    */*)
      printf '%s' "$path"
      ;;
    *)
      return 1
      ;;
  esac
}

# gh 默认优先使用 origin；没有时回退到当前分支上游或第一个 remote。
resolve_remote() {
  local remote
  for remote in $(git remote); do
    if [[ "$remote" == origin ]]; then
      printf '%s' "$remote"
      return 0
    fi
  done

  remote=$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null) || remote=""
  if [[ -n "$remote" ]] && git remote get-url "${remote%%/*}" >/dev/null 2>&1; then
    printf '%s' "${remote%%/*}"
    return 0
  fi

  git remote | head -n 1
}

# 确认当前目录可向 GitHub 仓库取 issue，并给出对应的错误提示。
require_github_repository() {
  if [[ "$(git rev-parse --is-inside-work-tree 2>/dev/null)" != "true" ]]; then
    echo "错误: 当前目录不是 git 仓库" >&2
    return 1
  fi

  if [[ -z "$(git remote)" ]]; then
    echo "错误: 当前 git 仓库没有配置 remote" >&2
    return 1
  fi

  local remote url host auth_ok=0
  remote=$(resolve_remote)
  url=$(git remote get-url "$remote" 2>/dev/null) || url=""
  host=$(remote_host "$url")

  if [[ -z "$host" ]]; then
    echo "错误: 无法识别 remote 地址: ${url:-$remote}" >&2
    return 1
  fi

  repository_name=$(remote_repository "$url") || {
    echo "错误: 无法从 remote 地址识别仓库名: $url" >&2
    return 1
  }

  gh auth token --hostname "$host" >/dev/null 2>&1 && auth_ok=1

  case "$host" in
    github.com|*.ghe.com) ;;
    *)
      if ((auth_ok == 0)); then
        echo "错误: 当前 remote 不是 GitHub 仓库: $url" >&2
        return 1
      fi
      ;;
  esac

  ((auth_ok)) || {
    echo "错误: GitHub 未登录 ($host)，请执行: gh auth login --hostname $host" >&2
    return 1
  }
}

require_github_repository

state="${CZ_ISSUE_STATE:-open}"
limit="${CZ_ISSUE_LIMIT:-100}"
if ! [[ "$limit" =~ ^[1-9][0-9]*$ ]]; then
  echo "CZ_ISSUE_LIMIT 必须是正整数: $limit" >&2
  exit 1
fi

# 在 stderr 上显示耗时任务的进度，结束后清理整行。
spinner() {
  local pid="$1"
  local message="$2"
  local i=0
  local -a frames=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)

  while kill -0 "$pid" 2>/dev/null; do
    printf '\r%s %s' "${frames[i % ${#frames[@]}]}" "$message" >&2
    i=$((i + 1))
    sleep 0.1
  done

  printf '\r\033[K' >&2
  wait "$pid"
}

# 以 TAB 分隔 id、编号、标题，便于后续解析。
fetch_issues() {
  gh issue list \
    --state "$state" \
    --limit "$limit" \
    --json id,number,title \
    --jq '.[] | "\(.id)\t#\(.number)\t\(.title)"'
}

# 后台拉取 issue，避免网络慢时界面一直没有反馈。
results_file=$(mktemp)
errors_file=$(mktemp)
trap 'rm -f "$results_file" "$errors_file"' EXIT

fetch_issues >"$results_file" 2>"$errors_file" &
fetch_pid=$!
fetch_status=0
fetch_message="正在获取 GitHub issue（${repository_name}）..."

if [[ -t 2 ]]; then
  spinner "$fetch_pid" "$fetch_message" || fetch_status=$?
else
  echo "$fetch_message" >&2
  wait "$fetch_pid" || fetch_status=$?
fi

if [[ "$fetch_status" -ne 0 ]]; then
  cat "$errors_file" >&2
  echo "读取 GitHub issue 失败，请确认已执行 gh auth login 且当前仓库有 GitHub remote。" >&2
  exit 1
fi

issues=$(<"$results_file")

if [[ -z "${issues:-}" ]]; then
  echo "没有找到状态为 $state 的 issue" >&2
  exit 0
fi

# 每行选择一种关联类型：closes 关闭，refs 仅引用。
prefix_options=(
  $'closes\t关闭'
  $'refs\t引用'
)

if [[ -n "${CZ_ISSUE_PREFIX:-}" ]]; then
  active_prefixes=("$CZ_ISSUE_PREFIX")
else
  active_prefixes=()
  for option in "${prefix_options[@]}"; do
    active_prefixes+=("${option%%$'\t'*}")
  done
fi

prefix_label() {
  local wanted="$1"
  local option
  for option in "${prefix_options[@]}"; do
    if [[ "${option%%$'\t'*}" == "$wanted" ]]; then
      printf '%s' "${option#*$'\t'}"
      return
    fi
  done
  printf '%s' "$wanted"
}

legend=""
for prefix in "${active_prefixes[@]}"; do
  legend+="${legend:+  }$prefix=$(prefix_label "$prefix")"
done

# 计算编号列宽，让后续列表保持对齐。
number_width=0
while IFS=$'\t' read -r _ number _; do
  [[ -z "$number" ]] && continue
  if [[ "${#number}" -gt "$number_width" ]]; then
    number_width="${#number}"
  fi
done <<< "$issues"

column_header=$(printf '%-7s %-*s  %s' 'TYPE' "$number_width" 'ISSUE' 'TITLE')

# 展开为“类型 + issue”行，第 3 列是 fzf 实际展示的文本。
association_options=()
while IFS=$'\t' read -r _ number title; do
  [[ -z "$number" ]] && continue
  for prefix in "${active_prefixes[@]}"; do
    display=$(printf '%-7s %-*s  %s' "$prefix" "$number_width" "$number" "$title")
    association_options+=("$prefix"$'\t'"$number"$'\t'"$display")
  done
done <<< "$issues"

# 前两列保留给解析，第 3 列用于展示。
fzf_status=0
selected_associations=$(
  printf '%s\n' "${association_options[@]}" |
    fzf --multi \
        --no-sort \
        --height=80% \
        --layout=reverse \
        --border=rounded \
        --delimiter=$'\t' \
        --with-nth=3 \
        --marker='✓' \
        --pointer='▶' \
        --prompt="选择关联（${repository_name}） > " \
        --header="TAB 多选，每行 = 类型 + ISSUE"$'\n'"$column_header"$'\n'"$legend"
) || fzf_status=$?

if [[ "$fzf_status" -eq 130 ]]; then
  echo "已取消关联选择" >&2
  exit 0
fi

if [[ "$fzf_status" -ne 0 ]]; then
  echo "fzf 执行失败，退出码: $fzf_status" >&2
  exit "$fzf_status"
fi

if [[ -z "${selected_associations:-}" ]]; then
  echo "未选择关联类型，退出" >&2
  exit 0
fi

association_rows=()
while IFS=$'\t' read -r prefix number _; do
  [[ -z "$prefix" || -z "$number" ]] && continue
  association_rows+=("$prefix"$'\t'"$number")
done <<< "$selected_associations"

# 拼接成 czg 需要的 footer 引用，例如：closes #1, refs #2。
issue_refs=""
for association in "${association_rows[@]}"; do
  IFS=$'\t' read -r prefix number <<< "$association"
  [[ -z "$prefix" || -z "$number" ]] && continue
  issue_refs+="${issue_refs:+, }$prefix $number"
done

if [[ -z "$issue_refs" ]]; then
  echo "没有解析到 issue 编号" >&2
  exit 1
fi

printf '已选 issue: %s\n' "$issue_refs" >&2
rm -f "$results_file" "$errors_file"
trap - EXIT
# 清理临时文件后再 exec，让 czg 直接继承当前终端。
CZG_ISSUES="$issue_refs" exec czg "$@"
