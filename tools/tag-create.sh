#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 脚本: tag-create.sh
# 版本: 1.2.0
# 日期: 2026-11-30
# 维护: SongJinfeng <song.jinfeng@outlook.com>
#
# 用法:
#   ./tools/tag-create.sh [tag 版本]
#
# 说明:
#   未传版本时，自动推断下一个 Patch 版本并预填（带 v 前缀）。
#   没有任何 Tag 时推荐 v0.0.1。
#   输入支持 vX.Y.Z 或 X.Y.Z，包括预发布版本和构建元数据。
#   仅允许在工作区干净时创建 Tag。
#   交互式确认按阶段执行，确认一项执行一项：
#     1. 确认创建 Tag（默认 N）
#     2. 是否生成并提交 CHANGELOG/CHANGELOG-<版本>.md（默认 Y，确认后立即执行）
#     3. 创建 annotated tag
#     4. 是否发布 GitHub Release（默认 Y，确认后立即执行）
#   changelog 提交直接使用 git commit -m；lefthook 检测到 message 来源时会跳过 czg。
#   Tag 在 changelog 提交之后创建，确保 tag 指向包含 changelog 的提交。
#   非交互环境（stdin 不是终端）下只创建 Tag，不提交 changelog、不推送、不发布。
#
# 示例:
#   ./tools/tag-create.sh
#   ./tools/tag-create.sh v0.3.2
#
# 依赖:
#   git
#   git-cliff（仅在生成 changelog 时需要）
#   gh（仅在发布 GitHub Release 时需要）
# ---------------------------------------------------------------------------

set -euo pipefail

# macOS 自动切换 Homebrew Bash
if [[ "$(uname -s)" == "Darwin" ]] && command -v brew >/dev/null 2>&1; then
  BREW_BASH="$(brew --prefix bash)/bin/bash"

  if [[ -x "$BREW_BASH" && "$BASH" != "$BREW_BASH" ]]; then
    exec "$BREW_BASH" "$0" "$@"
  fi
fi

die() {
  printf '错误: %s\n' "$*" >&2
  exit 1
}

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

confirm() {
  local prompt="$1" default="${2:-N}" answer=""

  if [[ "$default" == "Y" ]]; then
    printf '%s [Y/n] ' "$prompt" >&2
  else
    printf '%s [y/N] ' "$prompt" >&2
  fi

  if ! IFS= read -r answer; then
    printf '\n' >&2
    return 1
  fi

  case "$answer" in
    y|Y) return 0 ;;
    "") [[ "$default" == "Y" ]] && return 0 || return 1 ;;
    *) return 1 ;;
  esac
}

# ---------------------------------------------------------------------------
# 初始化
# ---------------------------------------------------------------------------

if (($# > 1)); then
  die '用法: ./tools/tag-create.sh [版本]'
fi

require_command git

ROOT_DIR=$(git rev-parse --show-toplevel 2>/dev/null) ||
  die '当前目录不是 Git 仓库。'

cd "$ROOT_DIR"

# ---------------------------------------------------------------------------
# 工作区检查
# ---------------------------------------------------------------------------

if [[ -n "$(git status --porcelain --untracked-files=normal)" ]]; then
  die '工作区不干净，请先提交或暂存现有改动。'
fi

git rev-parse --verify --quiet HEAD >/dev/null ||
  die '仓库还没有任何提交，无法创建 Tag。'

# 当前分支（仅发布 GitHub Release 时需要，detached HEAD 仍可只打 tag）
branch=$(git symbolic-ref --quiet --short HEAD || true)

# 当前 HEAD
commit=$(git rev-parse --short HEAD)

# ---------------------------------------------------------------------------
# 获取当前版本
# ---------------------------------------------------------------------------

latest_version() {
  local tag version

  while IFS= read -r tag; do
    version="${tag#v}"

    if [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]; then
      printf '%s\n' "$version"
      return 0
    fi
  done < <(
    git tag --merged HEAD --list --sort=-version:refname
  )

  return 1
}

current_version=$(latest_version) || current_version=""

# 显示统一使用 v 前缀
if [[ -n "$current_version" ]]; then
  current_tag="v$current_version"
else
  current_tag="无"
fi

# ---------------------------------------------------------------------------
# 推断下一个版本（带 v 前缀，与显示风格一致）
# ---------------------------------------------------------------------------

if [[ -z "$current_version" ]]; then
  suggested_tag="v0.0.1"
else
  # 提取主版本、次版本、修订版本
  IFS=. read -r major minor patch <<< "$current_version"

  # 去除预发布版本及构建元数据
  patch="${patch%%[-+]*}"

  suggested_tag="v${major}.${minor}.$((10#$patch + 1))"
fi

# ---------------------------------------------------------------------------
# 版本输入
# ---------------------------------------------------------------------------

version="${1:-}"

if [[ -z "$version" ]]; then
  printf '当前版本: %s\n' "$current_tag" >&2

  if [[ -t 0 ]]; then
    if ((BASH_VERSINFO[0] >= 4)); then
      IFS= read -r -e -i "$suggested_tag" \
        -p '创建版本 (vX.Y.Z): ' version || die '已取消。'
    else
      printf '创建版本 (vX.Y.Z) [%s]: ' "$suggested_tag" >&2
      IFS= read -r version || die '已取消。'
    fi

    version="${version:-$suggested_tag}"
  else
    version="$suggested_tag"
    printf '自动推断版本: %s\n' "$version" >&2
  fi
fi

# 兼容 vX.Y.Z 和 X.Y.Z
version="${version#v}"

# ---------------------------------------------------------------------------
# 版本校验
# ---------------------------------------------------------------------------

if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]; then
  die "版本格式无效: $version"
fi

tag="v$version"

# Git 引用格式检查
git check-ref-format "refs/tags/$tag" >/dev/null ||
  die "非法 Tag 名称: $tag"

# ---------------------------------------------------------------------------
# Tag 冲突检查
# ---------------------------------------------------------------------------

if git show-ref --verify --quiet "refs/tags/$tag"; then
  die "Tag 已存在: $tag"
fi

# 同时检查不带 v 前缀的 Tag
if git show-ref --verify --quiet "refs/tags/$version"; then
  die "Tag 已存在（不带 v 前缀）: $version"
fi

# ---------------------------------------------------------------------------
# 交互式确认（每个问题确认后立即执行对应阶段）
# ---------------------------------------------------------------------------

interactive=0
if [[ -t 0 ]]; then
  interactive=1
fi

want_changelog=0
want_release=0

if ((interactive)); then
  echo
  printf '版本变更: %s -> %s\n' "$current_tag" "$tag"
  printf '目标提交: %s\n' "$commit"
  echo

  confirm "确认创建 Tag $tag" || {
    echo '已取消。'
    exit 0
  }
fi

# ---------------------------------------------------------------------------
# 阶段一：生成并提交 changelog（必须在打 tag 之前）
# ---------------------------------------------------------------------------

if ((interactive)); then
  if confirm "生成 changelog（CHANGELOG/CHANGELOG-$version.md）并提交" Y; then
    want_changelog=1
  fi
fi

notes_rel=""
notes_file=""

if ((want_changelog)); then
  require_command git-cliff || die '缺少 git-cliff，无法生成 changelog。'

  CONFIG="$ROOT_DIR/cliff.toml"
  [[ -f "$CONFIG" ]] || die "找不到 cliff.toml 配置: $CONFIG"

  notes_rel="CHANGELOG/CHANGELOG-$version.md"
  notes_file="$ROOT_DIR/$notes_rel"

  if [[ -e "$notes_file" ]]; then
    confirm "changelog 文件已存在: ${notes_rel}，是否覆盖" Y ||
      die '未覆盖 changelog 文件，已取消。'
  fi

  tmp=$(mktemp "${TMPDIR:-/tmp}/release-changelog.XXXXXX")
  trap 'rm -f "$tmp"' EXIT

  git cliff \
    --config "$CONFIG" \
    --unreleased \
    --tag "$tag" \
    --prepend "$tmp" >/dev/null ||
    die '生成 changelog 失败。'

  if ! grep -q '^### ' "$tmp"; then
    die '没有可发布的变更，未创建 changelog。'
  fi

  mkdir -p "$(dirname -- "$notes_file")"
  chmod 644 "$tmp"
  mv "$tmp" "$notes_file"
  trap - EXIT

  printf '已创建: %s\n' "$notes_rel" >&2

  git add -- "$notes_rel"
  if git diff --cached --quiet -- "$notes_rel"; then
    printf 'changelog 内容无变化，跳过提交。\n' >&2
  elif ! git commit -m "chore(version): bump to $tag"; then
    printf 'changelog 已生成并暂存，但提交失败。\n' >&2
    printf '修复后执行: git commit -m "chore(version): bump to %s"\n' "$tag" >&2
    exit 1
  else
    printf '已提交 changelog: %s\n' "$notes_rel" >&2
  fi
fi

# ---------------------------------------------------------------------------
# 阶段二：创建 Annotated Tag（指向包含 changelog 的最新提交）
# ---------------------------------------------------------------------------

if ! git tag -a "$tag" -m "Release $tag"; then
  printf 'Tag 创建失败: %s\n' "$tag" >&2
  exit 1
fi

commit=$(git rev-parse --short HEAD)
printf '\n已创建 Tag: %s\n' "$tag"
printf '目标提交: %s\n' "$commit"

if ((!interactive)); then
  printf '\n非交互环境，跳过 changelog、推送与 GitHub Release。\n'
fi

# ---------------------------------------------------------------------------
# 阶段三：推送与 GitHub Release
# ---------------------------------------------------------------------------

if ((interactive)); then
  if confirm '发布 GitHub Release 页面（会推送当前分支和 tag）' Y; then
    want_release=1
  fi
fi

if ((want_release)); then
  require_command gh || die '缺少 gh，无法发布 GitHub Release。'
  [[ -n "$branch" ]] ||
    die '当前处于 detached HEAD，无法确定要发布的分支。'
  gh auth status >/dev/null 2>&1 ||
    die 'gh 尚未登录，请先执行 gh auth login。'
  git remote get-url origin >/dev/null 2>&1 ||
    die '未配置 origin remote，无法发布 GitHub Release。'

  printf '推送分支 %s 和 tag %s...\n' "$branch" "$tag" >&2
  if ! git push --atomic origin "$branch" "$tag"; then
    printf '推送失败：分支和 tag 未确认推送。\n' >&2
    printf '可重试: git push --atomic origin %s %s\n' "$branch" "$tag" >&2
    exit 1
  fi

  release_args=(release create "$tag" --verify-tag --title "$tag")

  if [[ -n "$notes_rel" && -f "$notes_file" ]]; then
    release_args+=(--notes-file "$notes_file")
  else
    release_args+=(--generate-notes)
  fi

  if ! gh "${release_args[@]}"; then
    printf '分支和 tag 已推送，但创建 GitHub Release 失败。\n' >&2
    printf '可重试: gh %s\n' "${release_args[*]}" >&2
    exit 1
  fi

  printf '已发布 GitHub Release: %s\n' "$tag" >&2
elif [[ -n "$branch" ]]; then
  printf 'tag 尚未推送；需要时执行: git push origin %s %s\n' "$branch" "$tag" >&2
  if ((want_changelog)); then
    printf 'changelog 提交仅在本地；需要时执行: git push origin %s\n' "$branch" >&2
  fi
else
  printf 'tag 尚未推送；需要时执行: git push origin %s\n' "$tag" >&2
fi
