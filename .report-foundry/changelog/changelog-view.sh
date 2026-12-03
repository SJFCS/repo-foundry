#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 脚本: tag-auto.sh
# 版本: 1.0.0
# 日期: 2026-11-29
# 维护: SongJinfeng <song.jinfeng@outlook.com>
#
# 用法:
#   ./.report-foundry/changelog/changelog-view.sh
#
# 说明:
#   交互选择 CHANGELOG 并创建对应版本 Tag。
#   自动推荐下一个次版本号，可手动修改。
#
# 依赖:
#   git fzf
#   bat（可选）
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
# 初始化
# ---------------------------------------------------------------------------

for cmd in git fzf; do
  command -v "$cmd" >/dev/null 2>&1 || {
    printf '缺少依赖: %s\n' "$cmd" >&2
    exit 1
  }
done

ROOT_DIR=$(git rev-parse --show-toplevel 2>/dev/null) || {
  echo "Not inside a Git repository" >&2
  exit 1
}

CHANGELOG_DIR="${CHANGELOG_DIR:-$ROOT_DIR/CHANGELOG}"

[[ -d "$CHANGELOG_DIR" ]] || {
  echo "CHANGELOG directory not found: $CHANGELOG_DIR" >&2
  exit 1
}

cd "$ROOT_DIR"

# ---------------------------------------------------------------------------
# 获取最新语义版本 Tag
# ---------------------------------------------------------------------------

latest_tag=$(
  git tag --list \
    | sed 's/^v//' \
    | grep -E '^[0-9]+\.[0-9]+\.[0-9]+$' \
    | sort -V \
    | tail -n 1 || true
)

latest_tag="${latest_tag:-0.0.0}"

IFS=. read -r major minor <<<"$latest_tag"
suggested_tag="${major}.$((minor + 1)).0"

# ---------------------------------------------------------------------------
# CHANGELOG 文件列表
# ---------------------------------------------------------------------------

changelogs=()

while IFS= read -r -d '' file; do
  filename="${file##*/}"

  # 支持 0.1.0.md 和 CHANGELOG-0.1.0.md
  if [[ "$filename" =~ ^(CHANGELOG-)?[0-9]+\.[0-9]+\.[0-9]+\.md$ ]]; then
    changelogs+=("$file")
  fi
done < <(find "$CHANGELOG_DIR" -maxdepth 1 -type f -name '*.md' -print0)

if ((${#changelogs[@]} == 0)); then
  echo "No CHANGELOG files found in: $CHANGELOG_DIR" >&2
  exit 1
fi

# 按语义版本排序
# shellcheck disable=SC2207
IFS=$'\n' changelogs=($(printf '%s\n' "${changelogs[@]}" | sort -V))
unset IFS

# ---------------------------------------------------------------------------
# 选择 CHANGELOG
# ---------------------------------------------------------------------------

# shellcheck disable=SC2016
selected=$(
  printf '%s\n' "${changelogs[@]}" \
    | fzf \
      --delimiter='/' \
      --with-nth='-1' \
      --prompt="CHANGELOG ❯ " \
      --height=90% \
      --layout=reverse \
      --border \
      --preview-window='right,85%,border-left,wrap' \
      --preview='
        file={}
        if [[ -f "$file" ]]; then
          if command -v bat >/dev/null 2>&1; then
            bat --style=numbers --color=always --paging=never -- "$file"
          else
            cat -- "$file"
          fi
        else
          echo "File not found: $file"
        fi
      '
) || exit 0

# ---------------------------------------------------------------------------
# 输入 Tag 版本
# ---------------------------------------------------------------------------

version=$(
  printf '%s\n' "$suggested_tag" \
    | fzf \
      --print-query \
      --prompt="Tag version ❯ " \
      --height=20% \
      --layout=reverse \
      --border \
      --header="Default: $suggested_tag | Enter to accept, type to edit"
) || exit 0

version=$(printf '%s\n' "$version" | head -n 1)
version="${version:-$suggested_tag}"

# ---------------------------------------------------------------------------
# 版本校验
# ---------------------------------------------------------------------------

if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  echo "Invalid version: $version" >&2
  exit 1
fi

tag="v$version"

if git rev-parse -q --verify "refs/tags/$tag" >/dev/null 2>&1 \
  || git rev-parse -q --verify "refs/tags/$version" >/dev/null 2>&1; then
  echo "Tag already exists: $version" >&2
  exit 1
fi

# ---------------------------------------------------------------------------
# 确认创建
# ---------------------------------------------------------------------------

echo
printf 'CHANGELOG: %s\n' "${selected#"$ROOT_DIR"/}"
printf 'New tag:   %s\n' "$tag"
echo

read -r -p "Create tag? [Y/n] " confirm || exit 0
[[ "$confirm" =~ ^[Nn]$ ]] && exit 0

# ---------------------------------------------------------------------------
# 创建 Tag
# ---------------------------------------------------------------------------

git tag -a "$tag" -m "Release $tag"

printf 'Created tag: %s\n' "$tag"
