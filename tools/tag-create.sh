#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 脚本: tag-create.sh
# 版本: 1.3.2
# 日期: 2026-11-30
# 维护: SongJinfeng <song.jinfeng@outlook.com>
#
# 用法:
#   ./tools/tag-create.sh [tag 版本]
#
# 说明:
#   未传版本时，使用 git-cliff 根据 Conventional Commits 推断下一个版本并预填（带 v 前缀）。
#   当前 HEAD 已与最新版本一致，或推断结果与当前版本相同时，直接退出，不创建 Tag。
#   输入支持 vX.Y.Z 或 X.Y.Z，包括预发布版本和构建元数据。
#   仅允许在工作区干净时创建 Tag。
#   交互式确认按阶段执行，确认一项执行一项：
#     1. 确认创建并推送 annotated tag（默认 N）
#     2. 是否生成 CHANGELOG/CHANGELOG-<版本>.md，提交并推送（默认 Y）
#     3. 是否创建 GitHub Release（默认 Y）
#   changelog 提交直接使用 git commit -m；lefthook 检测到 message 来源时会跳过 czg。
#   Tag 指向运行脚本时的 HEAD；changelog 随后单独提交并推送。
#   非交互环境（stdin 不是终端）下只创建本地 Tag，不推送、不提交 changelog、不发布。
#
# 示例:
#   ./tools/tag-create.sh
#   ./tools/tag-create.sh v0.3.2
#
# 依赖:
#   git
#   git-cliff（推断版本和生成 changelog 时需要）
#   gh（git-cliff 查询 GitHub 元数据时需要；已设置 GITHUB_TOKEN 时不需要）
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

github_token() {
  local token

  if [[ -n "${GITHUB_TOKEN:-}" ]]; then
    printf '%s\n' "$GITHUB_TOKEN"
    return 0
  fi

  require_command gh || die '缺少 gh，无法获取 GITHUB_TOKEN。'

  if ! token=$(gh auth token 2>/dev/null) || [[ -z "$token" ]]; then
    die '无法通过 gh 获取 GITHUB_TOKEN，请先执行 gh auth login，或直接设置 GITHUB_TOKEN。'
  fi

  printf '%s\n' "$token"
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

# 当前分支（提交并推送 changelog 时需要；detached HEAD 仍可只打 tag）
branch=$(git symbolic-ref --quiet --short HEAD || true)

# 当前 HEAD
commit=$(git rev-parse --short HEAD)

# ---------------------------------------------------------------------------
# 获取当前版本
# ---------------------------------------------------------------------------

latest_release_ref() {
  local tag version

  while IFS= read -r tag; do
    version="${tag#v}"

    if [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]; then
      printf '%s\n' "$tag"
      return 0
    fi
  done < <(
    git tag --merged HEAD --list --sort=-version:refname
  )

  return 1
}

current_ref=$(latest_release_ref) || current_ref=""
current_version="${current_ref#v}"

# 显示统一使用 v 前缀
if [[ -n "$current_ref" ]]; then
  current_tag="v$current_version"
else
  current_tag="无"
fi

commits_since_current=0
if [[ -n "$current_ref" ]]; then
  commits_since_current=$(git rev-list --count "$current_ref..HEAD")
fi

# ---------------------------------------------------------------------------
# 使用 git-cliff 推断下一个版本（带 v 前缀，与显示风格一致）
# ---------------------------------------------------------------------------

next_version_from_cliff() {
  local config="$ROOT_DIR/cliff.toml" output bumped err_file token

  require_command git-cliff || die '缺少 git-cliff，无法推断下一个版本。'
  [[ -f "$config" ]] || die "找不到 cliff.toml 配置: $config"

  token=$(github_token) || return 1
  err_file=$(mktemp "${TMPDIR:-/tmp}/tag-create-cliff.XXXXXX")

  if ! output=$(GITHUB_TOKEN="$token" git cliff \
    --config "$config" \
    --bumped-version \
    --use-branch-tags 2>"$err_file"); then
    cat "$err_file" >&2
    rm -f "$err_file"
    die 'git-cliff 推断下一个版本失败。'
  fi

  rm -f "$err_file"

  bumped="${output##*$'\n'}"
  bumped="${bumped%$'\r'}"
  bumped="${bumped#v}"

  if [[ ! "$bumped" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]; then
    die "git-cliff 返回无效版本: $output"
  fi

  printf '%s\n' "$bumped"
}

# ---------------------------------------------------------------------------
# 版本输入
# ---------------------------------------------------------------------------

version="${1:-}"

if [[ -z "$version" ]]; then
  printf '当前版本: %s\n' "$current_tag" >&2

  if [[ -n "$current_ref" && "$commits_since_current" == "0" ]]; then
    printf '当前 HEAD 已与 %s 一致，没有新提交，无需创建新版本。\n' "$current_tag" >&2
    exit 0
  fi

  if ! suggested_version=$(next_version_from_cliff); then
    exit 1
  fi

  suggested_tag="v$suggested_version"

  if [[ -n "$current_version" && "$suggested_version" == "$current_version" ]]; then
    printf '没有可发布的新提交，当前版本仍是 %s。\n' "$current_tag" >&2
    exit 0
  fi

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

if [[ -n "$current_version" && "$version" == "$current_version" ]]; then
  die "版本与当前版本一致: $tag；没有新的可发布版本。"
fi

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
notes_rel=""
notes_file=""

if ((interactive)); then
  echo
  printf '版本变更: %s -> %s\n' "$current_tag" "$tag"
  printf '目标提交: %s\n' "$commit"
  echo

  confirm "创建并推送 Tag $tag" || {
    echo '已取消。'
    exit 0
  }

  git remote get-url origin >/dev/null 2>&1 ||
    die '未配置 origin remote，无法推送 Tag。'
fi

# ---------------------------------------------------------------------------
# 阶段一：创建并推送 Annotated Tag
# ---------------------------------------------------------------------------

if ! git tag -a "$tag" -m "Release $tag"; then
  printf 'Tag 创建失败: %s\n' "$tag" >&2
  exit 1
fi

commit=$(git rev-parse --short HEAD)

if ((interactive)); then
  printf '\n已创建 Tag: %s\n' "$tag"
  printf '目标提交: %s\n' "$commit"
  printf '推送 Tag...\n'

  if ! git push origin "$tag"; then
    printf 'Tag 已在本地创建，但推送失败。\n' >&2
    printf '可重试: git push origin %s\n' "$tag" >&2
    exit 1
  fi

  printf '已推送 Tag: %s\n' "$tag"
else
  printf '\n已创建本地 Tag: %s\n' "$tag"
  printf '目标提交: %s\n' "$commit"
  printf '非交互环境，跳过推送、changelog 与 GitHub Release。\n'
fi

# ---------------------------------------------------------------------------
# 阶段二：生成并提交 changelog，随后推送提交
# ---------------------------------------------------------------------------

if ((interactive)); then
  if confirm "生成 changelog（CHANGELOG/CHANGELOG-$version.md），提交并推送" Y; then
    want_changelog=1
  fi
fi

if ((want_changelog)); then
  require_command git-cliff || die '缺少 git-cliff，无法生成 changelog。'
  token=$(github_token) || exit 1
  [[ -n "$branch" ]] ||
    die '当前处于 detached HEAD，无法提交并推送 changelog。'
  git remote get-url origin >/dev/null 2>&1 ||
    die '未配置 origin remote，无法推送 changelog 提交。'

  CONFIG="$ROOT_DIR/cliff.toml"
  [[ -f "$CONFIG" ]] || die "找不到 cliff.toml 配置: $CONFIG"

  notes_rel="CHANGELOG/CHANGELOG-$version.md"
  notes_file="$ROOT_DIR/$notes_rel"

  if [[ -e "$notes_file" ]]; then
    confirm "changelog 文件已存在: ${notes_rel}，是否覆盖" Y ||
      die "未覆盖 changelog 文件。Tag $tag 已创建并推送，changelog 未生成。"
  fi

  tmp=$(mktemp "${TMPDIR:-/tmp}/release-changelog.XXXXXX")
  trap 'rm -f "$tmp"' EXIT

  # Tag 已指向 HEAD，使用 --latest 生成刚创建 Tag 的变更，而不是 --unreleased。
  # git-cliff 2.14.2 的 --current 不能与 --prepend 组合使用。
  GITHUB_TOKEN="$token" git cliff \
    --config "$CONFIG" \
    --latest \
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

  printf '推送分支 %s...\n' "$branch" >&2
  if ! git push origin "$branch"; then
    printf 'changelog 已提交，但分支推送失败。\n' >&2
    printf '可重试: git push origin %s\n' "$branch" >&2
    exit 1
  fi

  printf '已推送分支: %s\n' "$branch" >&2
fi

# ---------------------------------------------------------------------------
# 阶段三：创建 GitHub Release
# ---------------------------------------------------------------------------

if ((interactive)); then
  if confirm "创建 GitHub Release $tag" Y; then
    want_release=1
  fi
fi

if ((want_release)); then
  require_command gh || die '缺少 gh，无法发布 GitHub Release。'
  gh auth status >/dev/null 2>&1 ||
    die 'gh 尚未登录，请先执行 gh auth login。'
  git remote get-url origin >/dev/null 2>&1 ||
    die '未配置 origin remote，无法创建 GitHub Release。'

  release_args=(release create "$tag" --verify-tag --title "$tag")

  if [[ -n "$notes_rel" && -f "$notes_file" ]]; then
    release_args+=(--notes-file "$notes_file")
  else
    release_args+=(--generate-notes)
  fi

  if ! gh "${release_args[@]}"; then
    printf 'Tag 和 changelog 提交流程已完成，但创建 GitHub Release 失败。\n' >&2
    printf '可重试: gh %s\n' "${release_args[*]}" >&2
    exit 1
  fi

  printf '已发布 GitHub Release: %s\n' "$tag" >&2
elif ((interactive)); then
  if ((want_changelog)); then
    printf '未创建 GitHub Release；Tag 和 changelog 提交均已推送。\n' >&2
  else
    printf '未创建 GitHub Release；Tag 已推送。\n' >&2
  fi
else
  printf 'Tag 尚未推送；需要时执行: git push origin %s\n' "$tag" >&2
fi
