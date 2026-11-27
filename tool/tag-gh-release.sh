#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 脚本: tag-gh-release.sh
# 版本: 1.0.0
# 日期: 2026-11-27
# 维护: SongJinfeng <song.jinfeng@outlook.com>
#
# 用法:
#   ./tool/tag-gh-release.sh [tag 版本]
#
# 说明:
#   自动计算或使用指定版本，生成 CHANGELOG/<版本>.md 并提交。
#   随后询问是否创建 tag、是否发布 GitHub Release 页面。
#   发布 GitHub Release 前会推送当前分支和 tag。
#
# 示例:
#   ./tool/tag-gh-release.sh
#   ./tool/tag-gh-release.sh v0.3.0
#
# 依赖:
#   git git-cliff
#   gh（仅在发布 GitHub Release 时需要）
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

die() {
  printf '错误: %s\n' "$*" >&2
  exit 1
}

# 默认不执行有副作用的操作，只有明确输入 y/yes/是 才继续。
confirm() {
  local prompt="$1" answer=""
  printf '%s [y/N] ' "$prompt" >&2
  if ! IFS= read -r answer; then
    printf '\n' >&2
    return 1
  fi
  case "$answer" in
    y|Y|yes|YES|Yes|是) return 0 ;;
    *) return 1 ;;
  esac
}

if (($# > 1)); then
  die '用法: ./tool/release.sh [版本]'
fi

require_command git git-cliff

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
CONFIG="$ROOT_DIR/cliff.toml"
[[ -f "$CONFIG" ]] || die "找不到配置: $CONFIG"

git -C "$ROOT_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1 ||
  die "不是 Git 仓库: $ROOT_DIR"

if [[ -n "$(git -C "$ROOT_DIR" status --porcelain --untracked-files=normal)" ]]; then
  die '工作区不干净，请先提交或暂存现有改动。'
fi

branch=$(git -C "$ROOT_DIR" symbolic-ref --quiet --short HEAD) ||
  die '当前处于 detached HEAD，无法确定要发布的分支。'

version="${1:-}"
if [[ -z "$version" ]]; then
  version=$(git -C "$ROOT_DIR" cliff --config "$CONFIG" --bumped-version 2>/dev/null) ||
    die 'git-cliff 无法计算下一个版本，请手动传入版本，例如 v0.3.0。'
fi
version="${version#v}"

if ! [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]; then
  die "版本格式无效: $version（应为 X.Y.Z 或 vX.Y.Z）"
fi

tag="v$version"
notes_rel="CHANGELOG/$version.md"
notes_file="$ROOT_DIR/$notes_rel"

if git -C "$ROOT_DIR" show-ref --verify --quiet "refs/tags/$tag"; then
  die "tag 已存在: $tag"
fi

if [[ -e "$notes_file" ]]; then
  die "changelog 文件已存在: $notes_rel"
fi

tmp=$(mktemp "${TMPDIR:-/tmp}/release-changelog.XXXXXX")
trap 'rm -f "$tmp"' EXIT

git -C "$ROOT_DIR" cliff \
  --config "$CONFIG" \
  --unreleased \
  --tag "$tag" \
  --prepend "$tmp" >/dev/null ||
  die '生成 changelog 失败。'

if ! grep -q '^### ' "$tmp"; then
  die '没有可发布的变更，未创建 changelog。'
fi

printf '\n版本: %s\n文件: %s\n\n' "$tag" "$notes_rel" >&2

want_tag=0
if confirm "是否创建 tag $tag"; then
  want_tag=1
fi

want_release=0
if confirm '是否发布 GitHub Release 页面'; then
  want_release=1
fi

if ((want_release && !want_tag)); then
  die '发布 GitHub Release 必须先创建 tag。'
fi

if ((want_release)); then
  require_command gh
  gh auth status >/dev/null 2>&1 ||
    die 'gh 尚未登录，请先执行 gh auth login。'
  git -C "$ROOT_DIR" remote get-url origin >/dev/null 2>&1 ||
    die '未配置 origin remote，无法发布 GitHub Release。'
fi

mkdir -p "$(dirname -- "$notes_file")"
chmod 644 "$tmp"
mv "$tmp" "$notes_file"
printf '已创建: %s\n' "$notes_rel" >&2

git -C "$ROOT_DIR" add -- "$notes_rel"
if ! git -C "$ROOT_DIR" commit -m "chore(version): $tag"; then
  printf 'changelog 已生成并暂存，但提交失败。\n' >&2
  exit 1
fi

if ((want_tag)); then
  if ! git -C "$ROOT_DIR" tag -a "$tag" -m "$tag"; then
    printf 'changelog 已提交，但创建 tag 失败；修复后执行: git tag -a %s -m %s\n' \
      "$tag" "$tag" >&2
    exit 1
  fi
  printf '已创建 tag: %s\n' "$tag" >&2
fi

if ((want_release)); then
  printf '推送分支 %s 和 tag %s...\n' "$branch" "$tag" >&2
  git -C "$ROOT_DIR" push --atomic origin "$branch" "$tag"

  if ! (
    cd "$ROOT_DIR"
    gh release create "$tag" \
      --verify-tag \
      --title "$tag" \
      --notes-file "$notes_file"
  ); then
    printf '分支和 tag 已推送，但创建 GitHub Release 失败。\n' >&2
    printf '可重试: gh release create %s --verify-tag --title %s --notes-file %s\n' \
      "$tag" "$tag" "$notes_rel" >&2
    exit 1
  fi

  printf '已发布 GitHub Release: %s\n' "$tag" >&2
elif ((want_tag)); then
  printf 'tag 尚未推送；需要时执行: git push origin %s %s\n' "$branch" "$tag" >&2
else
  printf '未创建 tag；changelog 提交仅在本地。\n' >&2
fi
