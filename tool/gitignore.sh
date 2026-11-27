#!/usr/bin/env bash
set -euo pipefail

# ---------- 1. 第一次 fzf：多选 ----------
selected=$(
  gibo list \
  | fzf --multi \
        --border \
        --prompt='gibo> ' \
        --header='TAB 多选 · Enter 确认选择' \
        --preview='cat {+f}' \
        --preview-window='right:40%:wrap' \
        ${bind_start:+$bind_start}
) || true

[[ -z "${selected:-}" ]] && { echo "未选择，退出" >&2; exit 0; }

# ---------- 2. 第二次 fzf：只读展示已选，Enter 确认 / Esc 取消 ----------
# 注意：不用 --multi，不能 TAB；输出丢弃，只看退出码
printf '%s\n' "$selected" \
| fzf --no-multi \
      --border \
      --border-label=' 已选模板（只读确认） ' \
      --prompt='确认> ' \
      --header='Enter 确认写入 · Esc 取消 · ↑↓ 可浏览查看' \
      --header-first \
      --preview='gibo dump {} | head -n 30' \
      --preview-window='right:50%:wrap' \
      >/dev/null \
|| { echo "已取消" >&2; exit 0; }
# ↑ Enter 退出码 0 → 继续；Esc/Ctrl-C 非 0 → 取消

# ---------- 3. 合并写入（用第一次的 selected，不被二次 fzf 影响） ----------
tmp=$(mktemp); trap 'rm -f "$tmp"' EXIT
{
  cat .gitignore 2>/dev/null || true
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
' > "$tmp"

mv "$tmp" .gitignore
echo "✅ 已合并: $(echo "$selected" | tr '\n' ' ')" >&2