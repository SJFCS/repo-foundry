#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 脚本: tag-create.sh
# 版本: 2.1.0
# 日期: 2026-11-30
# 维护: Songjinfeng <song.jinfeng@outlook.com>
#
# 用法:
#   ./tools/tag-create.sh [tag 版本]
#
# 说明:
#   未传版本时，使用 git-cliff 根据 Conventional Commits 推断下一个版本并预填。
#   交互模式会循环检查 Tag、changelog、GitHub Release：
#     发现一个缺失项，就询问一次是否补上；执行后重新检查，直到没有缺失项。
#   某一步中断后，再次运行会从仍然缺失的步骤继续，不会要求从头开始。
#   输入支持 vX.Y.Z 或 X.Y.Z，包括预发布版本和构建元数据。
#   创建工作区变更之外的 Tag 前，仍要求工作区干净。
#   非交互环境（stdin 不是终端）下只创建本地 Tag，不推送、不提交 changelog、不发布。
#
# 示例:
#   ./tools/tag-create.sh
#   ./tools/tag-create.sh v0.3.2
#
# 依赖:
#   git
#   git-cliff（推断版本和生成 changelog 时需要）
#   gh（查询/创建 GitHub Release，以及 git-cliff 查询 GitHub 元数据时需要）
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
# 输出：仅脚本自身消息着色，git/gh/git-cliff 的命令输出保持原样
# ---------------------------------------------------------------------------

C_RESET=""
C_INFO=""
C_SUCCESS=""
C_WARN=""
C_ERROR=""
C_PROMPT=""
C_DIM=""

if [[ -t 2 && -z "${NO_COLOR+x}" ]]; then
  C_RESET=$'\033[0m'
  C_INFO=$'\033[36m'
  C_SUCCESS=$'\033[32m'
  C_WARN=$'\033[33m'
  C_ERROR=$'\033[31m'
  C_PROMPT=$'\033[1;36m'
  C_DIM=$'\033[2m'
fi

info() {
  printf '%s%s%s\n' "$C_INFO" "$*" "$C_RESET" >&2
}

success() {
  printf '%s%s%s\n' "$C_SUCCESS" "$*" "$C_RESET" >&2
}

warn() {
  printf '%s%s%s\n' "$C_WARN" "$*" "$C_RESET" >&2
}

error() {
  printf '%s%s%s\n' "$C_ERROR" "$*" "$C_RESET" >&2
}

die() {
  error "错误: $*"
  exit 1
}

require_command() {
  local missing=() cmd

  for cmd in "$@"; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
  done

  if ((${#missing[@]})); then
    error "缺少命令: ${missing[*]}"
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
  local prompt="$1" default="${2:-N}" answer="" label

  if ((apply_all)); then
    info "自动执行: $prompt"
    return 0
  fi

  if [[ "$default" == "Y" ]]; then
    label='[Y/n/a]'
  else
    label='[y/N/a]'
  fi

  printf '%s%s %s%s ' "$C_PROMPT" "$prompt" "$label" "$C_RESET" >&2

  if ! IFS= read -r answer; then
    printf '\n' >&2
    return 1
  fi

  case "$answer" in
    y|Y) return 0 ;;
    a|A)
      apply_all=1
      success '已启用全部执行；后续步骤将自动确认。'
      return 0
      ;;
    "") [[ "$default" == "Y" ]] && return 0 || return 1 ;;
    *) return 1 ;;
  esac
}

SPINNER_FRAMES=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)

usage() {
  cat <<'EOF'
用法:
  ./tools/tag-create.sh [tag 版本]
  ./tools/tag-create.sh --help

交互模式:
  Enter  使用默认选项
  y      执行当前步骤
  n      暂停，未完成项会在下次运行时继续检测
  a      执行当前及后续全部步骤
  Ctrl-C 暂停，下次运行可继续补全

环境变量:
  NO_COLOR        设置后禁用颜色
  GITHUB_TOKEN    优先使用该 Token；未设置时从 gh auth token 读取
EOF
}

run_with_spinner() {
  local output_file="$1" message="$2" pid status=0 index=0
  shift 2

  if [[ ! -t 2 ]]; then
    "$@" >"$output_file" 2>/dev/null
    return
  fi

  "$@" >"$output_file" 2>/dev/null &
  pid=$!

  while kill -0 "$pid" 2>/dev/null; do
    printf '\r%s%s %s%s' \
      "$C_INFO" "${SPINNER_FRAMES[$((index % ${#SPINNER_FRAMES[@]}))]}" \
      "$message" "$C_RESET" >&2
    sleep 0.1
    ((index += 1))
  done

  wait "$pid" || status=$?
  printf '\r\033[K' >&2
  return "$status"
}

# ---------------------------------------------------------------------------
# 初始化
# ---------------------------------------------------------------------------

apply_all=0

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

if (($# > 1)); then
  die '用法: ./tools/tag-create.sh [版本]；使用 --help 查看交互说明'
fi

require_command git

ROOT_DIR=$(git rev-parse --show-toplevel 2>/dev/null) ||
  die '当前目录不是 Git 仓库。'

cd "$ROOT_DIR"

git rev-parse --verify --quiet HEAD >/dev/null ||
  die '仓库还没有任何提交，无法创建 Tag。'

interactive=0
if [[ -t 0 ]]; then
  interactive=1
fi

START_TIME=$SECONDS
branch=$(git symbolic-ref --quiet --short HEAD || true)
commit=$(git rev-parse --short HEAD)

tmp_files=()

cleanup() {
  local file
  for file in "${tmp_files[@]}"; do
    [[ -e "$file" ]] && rm -f "$file"
  done
  return 0
}

on_interrupt() {
  printf '\n' >&2
  warn '操作已中断；下次运行会继续检测未完成的 Tag、changelog 和 Release。'
  exit 130
}

trap cleanup EXIT
trap on_interrupt INT TERM

# ---------------------------------------------------------------------------
# 当前版本与工作区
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

notes_path() {
  printf 'CHANGELOG/CHANGELOG-%s.md' "$1"
}

current_ref=$(latest_release_ref) || current_ref=""
current_version="${current_ref#v}"

if [[ -n "$current_ref" ]]; then
  current_tag="v$current_version"
else
  current_tag="无"
fi

commits_since_current=0
if [[ -n "$current_ref" ]]; then
  commits_since_current=$(git rev-list --count "$current_ref..HEAD")
fi

dirty_resume=0
dirty_output=$(git status --porcelain=v1 --untracked-files=all)

if [[ -n "$dirty_output" ]]; then
  only_pending_changelog=1
  pending_notes="$(notes_path "$current_version")"

  while IFS= read -r line; do
    path="${line:3}"
    path="${path#\"}"
    path="${path%\"}"
    [[ "$path" == "$pending_notes" ]] || only_pending_changelog=0
  done <<< "$dirty_output"

  if ((!interactive)) || [[ -z "$current_ref" ]] || ((only_pending_changelog == 0)); then
    die '工作区不干净，请先提交或暂存现有改动。'
  fi

  dirty_resume=1
  warn "检测到未完成的 changelog: $pending_notes"
fi

# ---------------------------------------------------------------------------
# Tag / changelog / Release 状态
# ---------------------------------------------------------------------------

tag_ref_for_version() {
  local version="$1"

  if git show-ref --verify --quiet "refs/tags/v$version"; then
    printf 'v%s\n' "$version"
    return 0
  fi

  if git show-ref --verify --quiet "refs/tags/$version"; then
    printf '%s\n' "$version"
    return 0
  fi

  return 1
}

# 返回 0=远端存在，1=远端缺失，2=无法确认
remote_tag_cache_tag=""
remote_tag_cache_state=""

remote_tag_status() {
  local tag="$1" output state=2 output_file

  if [[ "$remote_tag_cache_tag" == "$tag" ]]; then
    return "$remote_tag_cache_state"
  fi

  if git remote get-url origin >/dev/null 2>&1; then
    output_file=$(mktemp "${TMPDIR:-/tmp}/tag-create-remote.XXXXXX")
    tmp_files+=("$output_file")

    if run_with_spinner "$output_file" \
      "检查远端 Tag $tag（git ls-remote）..." \
      env GIT_TERMINAL_PROMPT=0 git -c http.lowSpeedLimit=1 \
      -c http.lowSpeedTime=5 ls-remote --tags origin "refs/tags/$tag"; then
      output=$(<"$output_file")
      if [[ -n "$output" ]]; then
        state=0
      else
        state=1
      fi
    fi
  fi

  remote_tag_cache_tag="$tag"
  remote_tag_cache_state="$state"
  return "$state"
}

# 返回 0=文件缺失，1=文件未提交/有改动，2=已在 HEAD 中
changelog_status() {
  local version="$1" rel path

  rel="$(notes_path "$version")"
  path="$ROOT_DIR/$rel"

  [[ -e "$path" ]] || return 0

  if git cat-file -e "HEAD:$rel" 2>/dev/null &&
    git diff --quiet HEAD -- "$rel" &&
    [[ -z "$(git status --porcelain=v1 -- "$rel")" ]]; then
    return 2
  fi

  return 1
}

# 返回 0=Release 存在，1=Release 缺失，2=无法确认
release_cache_tag=""
release_cache_state=""

release_status() {
  local tag="$1" state=2

  if [[ "$release_cache_tag" == "$tag" ]]; then
    return "$release_cache_state"
  fi

  if command -v gh >/dev/null 2>&1; then
    if run_with_spinner /dev/null \
      "查询 GitHub Release $tag（gh release view）..." \
      env GH_PROMPT_DISABLED=1 gh release view "$tag"; then
      state=0
    else
      state=1
    fi
  fi

  release_cache_tag="$tag"
  release_cache_state="$state"
  return "$state"
}

branch_push_pending() {
  local ahead

  [[ -n "$branch" ]] || return 1
  git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1 || return 1
  if ! ahead=$(git rev-list --count '@{u}..HEAD' 2>/dev/null); then
    return 1
  fi

  ((ahead > 0))
}

release_complete() {
  local version="$1" tag status=0

  tag=$(tag_ref_for_version "$version") || return 1
  remote_tag_status "$tag" || return 1

  changelog_status "$version" || status=$?
  ((status == 2)) || return 1

  release_status "$tag" || return 1
  return 0
}

repository_label() {
  local url

  url=$(git remote get-url origin 2>/dev/null || true)
  if [[ -z "$url" ]]; then
    basename "$ROOT_DIR"
    return
  fi

  url="${url%.git}"
  url="${url%/}"
  case "$url" in
    *://*) url="${url#*://}"; url="${url#*/}" ;;
    *:*) url="${url#*:}" ;;
    *) url=$(basename "$url") ;;
  esac

  printf '%s\n' "${url:-local}"
}

status_line() {
  local mark="$1" color="$2" label="$3" detail="$4"

  printf '  %s%s%s %-10s %s\n' \
    "$color" "$mark" "$C_RESET" "$label" "$detail" >&2
}

ui_step() {
  printf '\n%s▶ %s%s  %s\n' \
    "$C_PROMPT" "$1" "$C_RESET" "$2" >&2
}

render_status_overview() {
  local ref local_exists=0 remote_state=1 changelog_state=0 release_state=2
  local ahead="" tag_mark tag_color tag_text
  local log_mark log_color log_text branch_mark branch_color branch_text
  local release_mark release_color release_text

  if ref=$(tag_ref_for_version "$version"); then
    target_tag="$ref"
    local_exists=1
    remote_state=0
    remote_tag_status "$target_tag" || remote_state=$?
  else
    target_tag="v$version"
    remote_state=1
  fi

  changelog_status "$version" || changelog_state=$?

  if ((local_exists == 0)); then
    tag_mark='○'
    tag_color="$C_WARN"
    tag_text='待创建'
  elif ((remote_state == 0)); then
    tag_mark='✓'
    tag_color="$C_SUCCESS"
    tag_text='已创建并推送'
  elif ((remote_state == 1)); then
    tag_mark='○'
    tag_color="$C_WARN"
    tag_text='已创建，待推送'
  else
    tag_mark='?'
    tag_color="$C_WARN"
    tag_text='已创建，远端无法确认'
  fi

  if ((changelog_state == 2)); then
    log_mark='✓'
    log_color="$C_SUCCESS"
    log_text='已提交'
  elif ((changelog_state == 1)); then
    log_mark='○'
    log_color="$C_WARN"
    log_text='待提交'
  else
    log_mark='○'
    log_color="$C_WARN"
    log_text='待生成'
  fi

  if [[ -z "$branch" ]]; then
    branch_mark='!'
    branch_color="$C_WARN"
    branch_text='detached HEAD'
  elif git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
    ahead=$(git rev-list --count '@{u}..HEAD' 2>/dev/null || true)
    if [[ "${ahead:-0}" == "0" ]]; then
      branch_mark='✓'
      branch_color="$C_SUCCESS"
      branch_text='已同步'
    else
      branch_mark='○'
      branch_color="$C_WARN"
      branch_text="${ahead} 个提交待推送"
    fi
  else
    branch_mark='·'
    branch_color="$C_DIM"
    branch_text='未配置上游'
  fi

  if ((local_exists == 0)); then
    release_mark='○'
    release_color="$C_WARN"
    release_text='待创建'
  elif ((remote_state != 0)); then
    release_mark='·'
    release_color="$C_DIM"
    release_text='等待 Tag 推送后检查'
  else
    release_state=0
    release_status "$target_tag" || release_state=$?
    if ((release_state == 0)); then
      release_mark='✓'
      release_color="$C_SUCCESS"
      release_text='已发布'
    elif ((release_state == 1)); then
      release_mark='○'
      release_color="$C_WARN"
      release_text='待创建'
    else
      release_mark='?'
      release_color="$C_WARN"
      release_text='无法确认'
    fi
  fi

  printf '\n%sRelease %s%s\n' "$C_PROMPT" "$target_tag" "$C_RESET" >&2
  printf '%s  %s · %s · %s%s\n' \
    "$C_DIM" "$(repository_label)" "${branch:-detached HEAD}" "HEAD $commit" "$C_RESET" >&2
  status_line "$tag_mark" "$tag_color" 'Tag' "$tag_text"
  status_line "$log_mark" "$log_color" 'Changelog' "$log_text"
  status_line "$branch_mark" "$branch_color" 'Branch' "$branch_text"
  status_line "$release_mark" "$release_color" 'Release' "$release_text"
}

# ---------------------------------------------------------------------------
# 推断下一个版本
# ---------------------------------------------------------------------------

next_version_from_cliff() {
  local config="$ROOT_DIR/cliff.toml" output bumped err_file token

  require_command git-cliff || die '缺少 git-cliff，无法推断下一个版本。'
  [[ -f "$config" ]] || die "找不到 cliff.toml 配置: $config"

  token=$(github_token) || return 1
  err_file=$(mktemp "${TMPDIR:-/tmp}/tag-create-cliff.XXXXXX")
  tmp_files+=("$err_file")

  if ! output=$(GITHUB_TOKEN="$token" git cliff \
    --config "$config" \
    --bumped-version \
    --use-branch-tags 2>"$err_file"); then
    cat "$err_file" >&2
    die 'git-cliff 推断下一个版本失败。'
  fi

  bumped="${output##*$'\n'}"
  bumped="${bumped%$'\r'}"
  bumped="${bumped#v}"

  if [[ ! "$bumped" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]; then
    die "git-cliff 返回无效版本: $output"
  fi

  printf '%s\n' "$bumped"
}

# ---------------------------------------------------------------------------
# 选择目标版本
# ---------------------------------------------------------------------------

version="${1:-}"

if [[ -n "$version" ]]; then
  version="${version#v}"

  if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]; then
    die "版本格式无效: $version"
  fi
else
  info "当前版本: $current_tag"

  suggested_version=""
  if [[ -z "$current_ref" || "$commits_since_current" != "0" ]]; then
    info '根据本地 Tag 和提交推断下一个版本...'
    if ! suggested_version=$(next_version_from_cliff); then
      exit 1
    fi
    info "本地推断版本: v$suggested_version"
  fi

  if ((interactive)) && [[ -n "$current_ref" ]] &&
    ! release_complete "$current_version"; then
    version="$current_version"
    warn "检测到 $current_tag 尚未补全，先检查 Tag、changelog 和 Release。"
  else
    if [[ -n "$current_ref" && "$commits_since_current" == "0" ]]; then
      success "当前 HEAD 已与 $current_tag 一致，没有新提交，无需创建新版本。"
      exit 0
    fi

    suggested_tag="v$suggested_version"

    if [[ -n "$current_version" && "$suggested_version" == "$current_version" ]]; then
      success "没有可发布的新提交，当前版本仍是 $current_tag。"
      exit 0
    fi

    if ((interactive)); then
      if ((BASH_VERSINFO[0] >= 4)); then
        IFS= read -r -e -i "$suggested_tag" \
          -p "${C_PROMPT}创建版本 (vX.Y.Z): ${C_RESET}" version || die '已取消。'
      else
        printf '%s创建版本 (vX.Y.Z) [%s]: %s' "$C_PROMPT" "$suggested_tag" "$C_RESET" >&2
        IFS= read -r version || die '已取消。'
      fi

      version="${version:-$suggested_tag}"
      version="${version#v}"
    else
      version="$suggested_version"
      info "自动推断版本: v$version"
    fi
  fi
fi

if [[ ! "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]; then
  die "版本格式无效: $version"
fi

if ((dirty_resume)) && [[ "$version" != "$current_version" ]]; then
  die "工作区只允许恢复 $current_tag 的 changelog，不能创建其他版本。"
fi

target_tag="v$version"
existing_tag=0

if existing_ref=$(tag_ref_for_version "$version"); then
  target_tag="$existing_ref"
  existing_tag=1
fi

git check-ref-format "refs/tags/$target_tag" >/dev/null ||
  die "非法 Tag 名称: $target_tag"

if ((!interactive)); then
  if ((existing_tag)); then
    info "Tag 已存在: $target_tag。非交互环境不补全 changelog 与 Release。"
    exit 0
  fi

  git tag -a "$target_tag" -m "Release $target_tag" ||
    die "Tag 创建失败: $target_tag"

  commit=$(git rev-parse --short HEAD)
  success "已创建本地 Tag: $target_tag"
  info "目标提交: $commit"
  info "非交互环境，跳过推送、changelog 与 GitHub Release。"
  info "需要时执行: git push origin $target_tag"
  exit 0
fi

# ---------------------------------------------------------------------------
# 补全循环
# ---------------------------------------------------------------------------

decline_missing() {
  warn "已跳过: $*"
  info '未完成项会在下次运行时重新检测。'
  exit 0
}

create_tag_and_push() {
  git remote get-url origin >/dev/null 2>&1 ||
    die '未配置 origin remote，无法推送 Tag。'

  git tag -a "$target_tag" -m "Release $target_tag" ||
    die "Tag 创建失败: $target_tag"

  success "已创建 Tag: $target_tag"
  info "推送 Tag $target_tag..."

  if ! git push origin "$target_tag"; then
    warn "Tag 已在本地创建，但推送失败。"
    warn "下次运行会检测到远端缺失并询问是否继续推送。"
    exit 1
  fi

  remote_tag_cache_tag="$target_tag"
  remote_tag_cache_state=0
  success "已推送 Tag: $target_tag"
}

push_tag() {
  git remote get-url origin >/dev/null 2>&1 ||
    die '未配置 origin remote，无法推送 Tag。'

  info "推送 Tag $target_tag..."
  if ! git push origin "$target_tag"; then
    warn "Tag 推送失败；下次运行会继续询问。"
    exit 1
  fi

  remote_tag_cache_tag="$target_tag"
  remote_tag_cache_state=0
  success "已推送 Tag: $target_tag"
}

generate_changelog() {
  local notes_rel notes_file config token tmp

  require_command git-cliff || die '缺少 git-cliff，无法生成 changelog。'
  [[ -n "$branch" ]] ||
    die '当前处于 detached HEAD，无法提交并推送 changelog。'
  git remote get-url origin >/dev/null 2>&1 ||
    die '未配置 origin remote，无法推送 changelog 提交。'

  token=$(github_token) || exit 1
  config="$ROOT_DIR/cliff.toml"
  [[ -f "$config" ]] || die "找不到 cliff.toml 配置: $config"

  notes_rel="$(notes_path "$version")"
  notes_file="$ROOT_DIR/$notes_rel"

  tmp=$(mktemp "${TMPDIR:-/tmp}/release-changelog.XXXXXX")
  tmp_files+=("$tmp")

  info "生成 $notes_rel..."
  if ! GITHUB_TOKEN="$token" git cliff \
    --config "$config" \
    --latest \
    --prepend "$tmp" >/dev/null; then
    die '生成 changelog 失败。'
  fi

  if ! grep -q '^### ' "$tmp"; then
    die '没有可发布的变更，未创建 changelog。'
  fi

  mkdir -p "$(dirname -- "$notes_file")"
  chmod 644 "$tmp"
  mv "$tmp" "$notes_file"
  success "已创建: $notes_rel"
}

push_branch() {
  git remote get-url origin >/dev/null 2>&1 ||
    die '未配置 origin remote，无法推送分支。'

  info "推送分支 $branch..."
  if ! git push origin "$branch"; then
    warn "分支推送失败；下次运行会继续询问。"
    exit 1
  fi

  success "已推送分支: $branch"
}

commit_changelog() {
  local notes_rel

  [[ -n "$branch" ]] ||
    die '当前处于 detached HEAD，无法提交并推送 changelog。'
  git remote get-url origin >/dev/null 2>&1 ||
    die '未配置 origin remote，无法推送 changelog 提交。'

  notes_rel="$(notes_path "$version")"
  [[ -f "$ROOT_DIR/$notes_rel" ]] ||
    die "找不到 changelog 文件: $notes_rel"

  git add -- "$notes_rel"

  if git diff --cached --quiet -- "$notes_rel"; then
    die "changelog 没有可提交的改动: $notes_rel"
  fi

  if ! git commit -m "chore(version): bump to $target_tag"; then
    warn "changelog 已生成并暂存，但提交失败。"
    warn "下次运行会检测到未提交的 changelog 并继续询问。"
    exit 1
  fi

  success "已提交 changelog: $notes_rel"
  push_branch
}

create_release() {
  local notes_rel notes_file
  local -a release_args

  require_command gh || die '缺少 gh，无法发布 GitHub Release。'
  gh auth status >/dev/null 2>&1 ||
    die 'gh 尚未登录，请先执行 gh auth login。'
  git remote get-url origin >/dev/null 2>&1 ||
    die '未配置 origin remote，无法创建 GitHub Release。'

  notes_rel="$(notes_path "$version")"
  notes_file="$ROOT_DIR/$notes_rel"

  release_args=(release create "$target_tag" --verify-tag --title "$target_tag")

  if [[ -f "$notes_file" ]]; then
    release_args+=(--notes-file "$notes_file")
  else
    release_args+=(--generate-notes)
  fi

  if ! gh "${release_args[@]}"; then
    warn "创建 GitHub Release 失败；下次运行会继续询问。"
    exit 1
  fi

  release_cache_tag="$target_tag"
  release_cache_state=0
  success "已发布 GitHub Release: $target_tag"
}

render_status_overview
printf '%s  Enter=默认 · a=全部执行 · Ctrl-C=暂停后继续%s\n' \
  "$C_DIM" "$C_RESET" >&2

remote_tag_verified=0
attempts=0

while :; do
  ((attempts += 1))
  ((attempts <= 20)) ||
    die '补全步骤重复执行仍未完成，请检查 Tag、changelog 和 Release 状态。'

  if ! existing_ref=$(tag_ref_for_version "$version"); then
    ui_step 'Tag' "创建并推送 annotated Tag $target_tag"
    info "目标提交: $commit"
    confirm "创建并推送 Tag $target_tag" N ||
      decline_missing "Tag $target_tag"

    create_tag_and_push
    existing_ref="$target_tag"
    existing_tag=1
    remote_tag_verified=1
    continue
  fi

  target_tag="$existing_ref"

  if ((!remote_tag_verified)); then
    remote_status=0
    remote_tag_status "$target_tag" || remote_status=$?

    if ((remote_status != 0)); then
      ui_step 'Tag' "推送已有 Tag $target_tag"
      if ((remote_status == 2)); then
        warn '无法确认远端 Tag 状态。'
      else
        info '本地 Tag 已创建，远端尚未推送。'
      fi

      confirm "推送 Tag $target_tag" Y ||
        decline_missing "远端 Tag $target_tag"

      push_tag
    fi

    remote_tag_verified=1
  fi

  changelog_state=0
  changelog_status "$version" || changelog_state=$?

  if ((changelog_state == 0)); then
    ui_step 'Changelog' "生成、提交并推送 $(notes_path "$version")"
    confirm "生成 changelog（$(notes_path "$version")），提交并推送" Y ||
      decline_missing "$(notes_path "$version")"

    generate_changelog
    commit_changelog
    continue
  fi

  if ((changelog_state == 1)); then
    ui_step 'Changelog' "提交并推送已有 $(notes_path "$version")"
    confirm "提交并推送已有 changelog（$(notes_path "$version")）" Y ||
      decline_missing "$(notes_path "$version") 的提交"

    commit_changelog
    continue
  fi

  if branch_push_pending; then
    ui_step 'Branch' "推送 $branch 上未推送的提交"
    confirm "推送分支 $branch" Y ||
      decline_missing "分支 $branch 的推送"

    push_branch
    continue
  fi

  release_state=0
  release_status "$target_tag" || release_state=$?

  if ((release_state != 0)); then
    ui_step 'Release' "创建 GitHub Release $target_tag"
    if ((release_state == 2)); then
      warn '无法确认 GitHub Release 状态。'
    else
      info 'GitHub Release 尚未创建。'
    fi

    confirm "创建 GitHub Release $target_tag" Y ||
      decline_missing "GitHub Release $target_tag"

    create_release
    continue
  fi

  break
done

render_status_overview
printf '\n' >&2
success "Release $target_tag 完成 · 用时 $((SECONDS - START_TIME))s"
info 'Tag、changelog 和 GitHub Release 均已就绪。'
