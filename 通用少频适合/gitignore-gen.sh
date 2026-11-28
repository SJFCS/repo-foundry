#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 脚本: gitignore-gen.sh
# 版本: 1.0.1
# 日期: 2026-11-28
# 维护: SongJinfeng <song.jinfeng@outlook.com>
#
# 用法:
#   ./tool/gitignore-gen.sh
#
# 说明:
#   用 gibo 多选模板，去重合并到 .gitignore。
#   Git 工作区内写入仓库根目录；非 Git 目录写入当前目录。
#
# 依赖: fzf gibo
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

require_command fzf gibo

if ROOT_DIR=$(git rev-parse --show-toplevel 2>/dev/null); then
  :
else
  ROOT_DIR=$(pwd -P)
fi

GITIGNORE="$ROOT_DIR/.gitignore"

# 1. 多选模板；Esc、Ctrl-C 或空选择都直接退出。
selected=$(
  gibo list |
    fzf --multi \
      --pointer='▶' \
      --marker='✓ ' \
      --border \
      --prompt='gibo> ' \
      --header='TAB 多选 · Enter 确认选择' \
      --preview='gibo dump {}' \
      --preview-window='right:40%:wrap'
) || true

if [[ -z "${selected:-}" ]]; then
  echo "未选择，退出" >&2
  exit 0
fi

# 2. 二次确认：默认全选，Esc/TAB 不生效，Ctrl-C 可取消。
printf '%s\n' "$selected" |
  fzf --multi \
    --bind 'load:select-all' \
    --bind 'esc:ignore,tab:ignore,btab:ignore' \
    --pointer='▶' \
    --border \
    --marker='✓ ' \
    --border-label=' 已选模板（默认全选） ' \
    --prompt='确认> ' \
    --header='Enter 确认写入 · Ctrl-C 取消 · ↑↓ 可浏览查看' \
    --header-first \
    --preview='gibo dump {} | head -n 30' \
    --preview-window='right:50%:wrap' \
    >/dev/null || { echo "已取消" >&2; exit 0; }

# 3. 合并写入：保留原文件，追加所选模板，并去掉重复行。
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
{
  cat "$GITIGNORE" 2>/dev/null || true
  while IFS= read -r tpl; do
    [[ -z "$tpl" ]] && continue
    printf '\n# ===== gibo dump %s @ %s =====\n' "$tpl" "$(date +%F)"
    gibo dump "$tpl"
  done <<< "$selected"
} | awk '
  { gsub(/^[[:space:]]+|[[:space:]]+$/, "") }
  /^# ===== gibo dump / { print; blank=0; next }
  $0 == "" { if (blank) next; blank=1; print; next }
  blank=0
  !seen[$0]++
' >"$tmp"

mv "$tmp" "$GITIGNORE"
printf '✅ 已合并: %s -> %s\n' "${selected//$'\n'/ }" "$GITIGNORE" >&2
