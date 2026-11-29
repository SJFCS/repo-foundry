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
#   未传版本时交互输入；推荐版本由 git-cliff 推断并预填，可直接回车。
#   没有任何 tag 时推荐 0.0.1；输入版本支持 vX.Y.Z 或 X.Y.Z。
#   生成 CHANGELOG/CHANGELOG-<版本>.md 并提交。
#   目标文件已存在时，会询问是否覆盖。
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

require_command git git-cliff

die() {
  printf '错误: %s\n' "$*" >&2
  exit 1
}

# 默认不执行有副作用的操作，只有明确输入 y/Y 才继续。
confirm() {
  local prompt="$1" answer=""
  printf '%s [y/N] ' "$prompt" >&2
  if ! IFS= read -r answer; then
    printf '\n' >&2
    return 1
  fi
  case "$answer" in
    y|Y) return 0 ;;
    *) return 1 ;;
  esac
}

if (($# > 1)); then
  die '用法: ./tool/tag-gh-release.sh [版本]'
fi

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
CONFIG="$ROOT_DIR/cliff.toml"
[[ -f "$CONFIG" ]] || die "找不到 cliff.toml 配置: $CONFIG"

# shellcheck source=tool/changelog-env.sh
source "$ROOT_DIR/tool/changelog-env.sh"
changelog_export_repo

git -C "$ROOT_DIR" rev-parse --is-inside-work-tree >/dev/null 2>&1 ||
  die "不是 Git 仓库: $ROOT_DIR"

if [[ -n "$(git -C "$ROOT_DIR" status --porcelain --untracked-files=normal)" ]]; then
  die '工作区不干净，请先提交或暂存现有改动。'
fi

branch=$(git -C "$ROOT_DIR" symbolic-ref --quiet --short HEAD) ||
  die '当前处于 detached HEAD，无法确定要发布的分支。'

# git-cliff 在没有 tag 时会固定返回 0.1.0；首个版本改用 0.0.1。
infer_version() {
  if [[ -z "$(git -C "$ROOT_DIR" tag --list)" ]]; then
    printf 'v0.0.1\n'
    return 0
  fi
  git -C "$ROOT_DIR" cliff --config "$CONFIG" --bumped-version 2>/dev/null
}

latest_version() {
  local tag
  tag=$(git -C "$ROOT_DIR" tag --merged HEAD --list --sort=-version:refname | sed -n '1p')
  [[ -n "$tag" ]] || return 1
  printf '%s\n' "${tag#v}"
}

# 优先使用支持 read -i 的 Bash；旧版 Bash 退回普通输入，回车仍可使用默认值。
readline_bash() {
  local candidate
  if ((BASH_VERSINFO[0] >= 4)); then
    printf '%s\n' "$BASH"
    return 0
  fi
  for candidate in /opt/homebrew/bin/bash /usr/local/bin/bash bash5 bash4; do
    candidate=$(command -v "$candidate" 2>/dev/null) || continue
    if "$candidate" -c '((BASH_VERSINFO[0] >= 4))' >/dev/null 2>&1; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  return 1
}

# 当前版本单独显示，推荐版本只预填到输入行。
prompt_version() {
  local default_version="$1" current_version="$2" value="" bash_bin=""
  printf '当前版本: %s\n' "$current_version" >&2
  if ((BASH_VERSINFO[0] >= 4)); then
    IFS= read -r -e -i "$default_version" -p "版本: " value || return 1
  elif bash_bin=$(readline_bash); then
    value=$("$bash_bin" -c \
      'IFS= read -r -e -i "$1" -p "版本: " value || exit 1; printf "%s" "${value:-$1}"' \
      _ "$default_version") || return 1
  else
    printf '版本: ' >&2
    IFS= read -r value || return 1
  fi
  printf '%s\n' "${value:-$default_version}"
}

version="${1:-}"
if [[ -z "$version" ]]; then
  default_version=$(infer_version) ||
    die 'git-cliff 无法计算下一个版本，请手动传入版本，例如 v0.3.0。'
  default_version="${default_version#v}"
  if [[ -t 0 ]]; then
    current_version=$(latest_version) || current_version='无'
    version=$(prompt_version "$default_version" "$current_version") || die '未输入版本。'
  else
    version="$default_version"
    printf '自动推断版本: %s\n' "$version" >&2
  fi
fi
version="${version#v}"

if ! [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]; then
  die "版本格式无效: ${version}（git-cliff 需要三段式语义化版本，如 1.14.0）"
fi

tag="v$version"
notes_rel="CHANGELOG/CHANGELOG-$version.md"
notes_file="$ROOT_DIR/$notes_rel"

if git -C "$ROOT_DIR" show-ref --verify --quiet "refs/tags/$tag"; then
  die "tag 已存在: $tag"
fi

if [[ -e "$notes_file" ]]; then
  confirm "changelog 文件已存在: ${notes_rel}，是否覆盖" ||
    die '已取消，未覆盖 changelog 文件。'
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
if ! git -C "$ROOT_DIR" commit -m "chore(version): bump to $tag"; then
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
