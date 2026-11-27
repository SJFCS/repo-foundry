#!/usr/bin/env bash
set -euo pipefail

for cmd in gh fzf czg; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "缺少命令: $cmd" >&2
    exit 1
  fi
done

state="${CZ_ISSUE_STATE:-open}"
limit="${CZ_ISSUE_LIMIT:-100}"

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

fetch_issues() {
  gh issue list \
    --state "$state" \
    --limit "$limit" \
    --json id,number,title \
    --jq '.[] | "\(.id)\t#\(.number)\t\(.title)"'
}

results_file=$(mktemp)
errors_file=$(mktemp)
trap 'rm -f "$results_file" "$errors_file"' EXIT

fetch_issues >"$results_file" 2>"$errors_file" &
fetch_pid=$!
fetch_status=0

if [[ -t 2 ]]; then
  spinner "$fetch_pid" '正在获取 GitHub issue...' || fetch_status=$?
else
  echo '正在获取 GitHub issue...' >&2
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

fzf_status=0
selected=$(
  printf '%s\n' "$issues" |
    fzf --multi \
        --border \
        --delimiter=$'\t' \
        --with-nth=2.. \
        --prompt='issue> ' \
        --header='TAB 多选 · Enter 确认 · Esc 取消 · 底部显示 GitHub ID' \
        --preview='printf "GitHub ID: %s\n" {1}' \
        --preview-window='down:1'
) || fzf_status=$?

if [[ "$fzf_status" -eq 130 ]]; then
  echo "已取消 issue 选择" >&2
  exit 0
fi

if [[ "$fzf_status" -ne 0 ]]; then
  echo "fzf 执行失败，退出码: $fzf_status" >&2
  exit "$fzf_status"
fi

if [[ -z "${selected:-}" ]]; then
  echo "未选择 issue，退出" >&2
  exit 0
fi

prefix="${CZ_ISSUE_PREFIX:-closed}"
issue_refs=""
while IFS=$'\t' read -r _ number _; do
  [[ -z "$number" ]] && continue
  issue_refs+="${issue_refs:+, }$prefix $number"
done <<< "$selected"

if [[ -z "$issue_refs" ]]; then
  echo "没有解析到 issue 编号" >&2
  exit 1
fi

printf '已选 issue: %s\n' "$issue_refs" >&2
rm -f "$results_file" "$errors_file"
trap - EXIT
CZG_ISSUES="$issue_refs" exec czg "$@"
