#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 脚本: tag-create.sh
# 版本: 1.0.1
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
#   创建 annotated tag，默认不提交、不推送。
#   非交互环境（stdin 不是终端）下只创建 Tag，不推送、不生成 changelog。
#
# 示例:
#   ./tools/tag-create.sh
#   ./tools/tag-create.sh v0.3.2
#
# 依赖:
#   git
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

  suggested_tag="v${major}.${minor}.$((patch + 1))"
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
# 确认创建
# ---------------------------------------------------------------------------

echo
printf '版本变更: %s -> %s\n' "$current_tag" "$tag"
printf '目标提交: %s\n' "$commit"
echo

confirm "确认创建 Tag $tag" || {
  echo '已取消。'
  exit 0
}

# ---------------------------------------------------------------------------
# 创建 Annotated Tag
# ---------------------------------------------------------------------------

git tag -a "$tag" -m "Release $tag"

printf '\n已创建 Tag: %s\n' "$tag"
printf '目标提交: %s\n' "$commit"

# ---------------------------------------------------------------------------
# 交互式后续操作（仅终端下执行）
# ---------------------------------------------------------------------------

if [[ -t 0 ]]; then
  read -r -p "推送命令: git push origin $tag ？[Y/n] " ans || ans=""
  ans=${ans:-y}
  if [[ "$ans" =~ ^[Yy]$ ]]; then
    git push origin "$tag"
  fi

  read -r -p "生成 changelog（git cliff --latest）？[Y/n] " ans || ans=""
  ans=${ans:-y}
  if [[ "$ans" =~ ^[Yy]$ ]]; then
    GITHUB_TOKEN="$(gh auth token)" git cliff --latest
  fi
else
  printf '\n非交互环境，跳过推送与 changelog 生成。\n'
  printf '如需推送: git push origin %s\n' "$tag"
fi