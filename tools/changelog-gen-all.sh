
#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 脚本: changelog-gen-all.sh
# 版本: 1.0.0
# 日期: 2026-11-29
# 维护: SongJinfeng <song.jinfeng@outlook.com>
#
# 用法:
#   ./tools/changelog-gen-all.sh
#
# 说明:
#   按语义版本顺序遍历所有 Git Tag，逐个生成历史 CHANGELOG。
#   每个版本仅包含上一个 Tag 到当前 Tag 之间的提交。
#   已存在的文件自动跳过。
#
# 输出:
#   CHANGELOG/CHANGELOG-<版本>.md
#
# 依赖:
#   git git-cliff
# ---------------------------------------------------------------------------

set -euo pipefail

# macOS Bash 3.2 兼容
if [[ "$(uname -s)" == "Darwin" ]] && command -v brew >/dev/null 2>&1; then
  BREW_BASH="$(brew --prefix bash)/bin/bash"
  [[ ! -x "$BREW_BASH" || "$BASH" == "$BREW_BASH" ]] ||
    exec "$BREW_BASH" "$0" "$@"
fi

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
CONFIG="$ROOT_DIR/cliff.toml"
OUTPUT_DIR="$ROOT_DIR/CHANGELOG"

for cmd in git git-cliff; do
  command -v "$cmd" >/dev/null 2>&1 || {
    printf '缺少依赖: %s\n' "$cmd" >&2
    exit 1
  }
done

[[ -f "$CONFIG" ]] || {
  printf '找不到配置: %s\n' "$CONFIG" >&2
  exit 1
}

git -C "$ROOT_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1 ||
  { echo '当前目录不是 Git 仓库' >&2; exit 1; }

mkdir -p "$OUTPUT_DIR"

mapfile -t TAGS < <(
  git -C "$ROOT_DIR" tag --merged HEAD --sort=version:refname |
    grep -E '^v?[0-9]+\.[0-9]+\.[0-9]+$' || true
)

((${#TAGS[@]})) || {
  echo '没有找到语义版本 Tag' >&2
  exit 1
}

tmp=$(mktemp "${TMPDIR:-/tmp}/changelog.XXXXXX")
trap 'rm -f "$tmp"' EXIT

for ((i = 0; i < ${#TAGS[@]}; i++)); do
  tag="${TAGS[$i]}"
  version="${tag#v}"
  output="$OUTPUT_DIR/CHANGELOG-$version.md"

  [[ -e "$output" ]] && {
    printf '跳过: %s\n' "$output"
    continue
  }

    if ((i == 0)); then
    first_commit=$(git -C "$ROOT_DIR" rev-list --max-parents=0 "$tag" | tail -n 1)
    range="$first_commit..$tag"
    else
    range="${TAGS[$((i - 1))]}..$tag"
    fi

  printf '生成: %s (%s)\n' "$version" "$range"

  git-cliff \
    --config "$CONFIG" \
    --tag "$tag" \
    "$range" > "$tmp"

  [[ -s "$tmp" ]] || {
    printf '跳过空变更: %s\n' "$tag"
    continue
  }

  install -m 644 "$tmp" "$output"
done

echo '历史 CHANGELOG 生成完成。'
