#!/usr/bin/env bash
# 精简版 release.sh：普通行内交互，任务清单固定打印在输出顶部。

set -euo pipefail

C_RESET="" C_INFO="" C_SUCCESS="" C_WARN="" C_ERROR="" C_PROMPT="" C_DIM="" C_BOLD=""
if [[ -t 2 && -z "${NO_COLOR+x}" ]]; then
  C_RESET=$'\033[0m'
  C_INFO=$'\033[36m'
  C_SUCCESS=$'\033[32m'
  C_WARN=$'\033[33m'
  C_ERROR=$'\033[31m'
  C_PROMPT=$'\033[1;36m'
  C_DIM=$'\033[2m'
  C_BOLD=$'\033[1m'
fi

SPINNER_FRAMES=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
TMP_FILES=()
apply_all=0
version_arg=""
have_version_arg=0

info() { printf '%s%s%s\n' "$C_INFO" "$*" "$C_RESET" >&2; }
success() { printf '%s✓ %s%s\n' "$C_SUCCESS" "$*" "$C_RESET" >&2; }
warn() { printf '%s! %s%s\n' "$C_WARN" "$*" "$C_RESET" >&2; }
error() { printf '%s✗ %s%s\n' "$C_ERROR" "$*" "$C_RESET" >&2; }
die() {
  error "错误: $*"; exit 1
}

cleanup() {
  local file
  ((${#TMP_FILES[@]})) || return 0
  for file in "${TMP_FILES[@]}"; do
    rm -f -- "$file"
  done
}

on_interrupt() {
  printf '\n' >&2
  warn '操作已中断；下次运行会继续检测未完成的任务。'
  exit 130
}

trap cleanup EXIT
trap on_interrupt INT TERM

usage() {
  cat <<'EOF'
用法:
  ./release-simple.sh [-y|--yes] [版本]
  ./release-simple.sh --help

  -y, --yes  跳过逐步确认，连续完成剩余步骤

未传入版本时，根据 git-cliff 推断下一个版本。
交互输入支持 vX.Y.Z 或 X.Y.Z；直接回车使用默认值。
EOF
}

require_command() {
  local missing=() cmd
  for cmd in "$@"; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
  done
  ((${#missing[@]})) || return 0
  error "缺少命令: ${missing[*]}"
  return 1
}

github_token() {
  local token
  if [[ -n "${GITHUB_TOKEN:-}" ]]; then
    printf '%s\n' "$GITHUB_TOKEN"
    return 0
  fi
  require_command gh || return 1
  if ! token=$(gh auth token 2>/dev/null) || [[ -z "$token" ]]; then
    die '无法通过 gh 获取 GITHUB_TOKEN，请先执行 gh auth login，或设置 GITHUB_TOKEN。'
  fi
  printf '%s\n' "$token"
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
    *://*)
      url="${url#*://}"
      url="${url#*/}"
      ;;
    *:*) url="${url#*:}" ;;
    *) url=$(basename "$url") ;;
  esac
  printf '%s\n' "${url:-local}"
}

run_with_spinner() {
  local message="$1" output_file="$2" quiet="$3" pid index=0 status=0 err
  shift 3

  err=$(mktemp "${TMPDIR:-/tmp}/release-simple-error.XXXXXX")
  TMP_FILES+=("$err")

  if [[ ! -t 2 ]]; then
    "$@" >"$output_file" 2>"$err" || status=$?
  else
    "$@" >"$output_file" 2>"$err" &
    pid=$!
    while kill -0 "$pid" 2>/dev/null; do
      printf '\r%s%s%s %s%s\033[K' \
        "$C_INFO" "${SPINNER_FRAMES[$((index % ${#SPINNER_FRAMES[@]}))]}" \
        "$C_RESET" "$message" "$C_RESET" >&2
      sleep 0.1
      index=$((index + 1))
    done
    wait "$pid" || status=$?
    printf '\r\033[K' >&2
  fi

  if ((status)) && ((! quiet)); then
    cat "$err" >&2
  fi
  rm -f -- "$err"
  return "$status"
}

latest_release_ref() {
  local tag version
  while IFS= read -r tag; do
    version="${tag#v}"
    if [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]; then
      printf '%s\n' "$tag"
      return 0
    fi
  done < <(git tag --merged HEAD --list --sort=-version:refname)
  return 1
}

notes_path() { printf 'CHANGELOG/CHANGELOG-%s.md' "$1"; }
stats_path() { printf 'CHANGELOG/assets/stats/CHANGELOG-%s.svg' "$1"; }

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

remote_tag_cache_tag=""
remote_tag_cache_state=""
remote_tag_status() {
  local tag="$1" output state=2
  if [[ "$remote_tag_cache_tag" == "$tag" ]]; then
    return "$remote_tag_cache_state"
  fi
  if git remote get-url origin >/dev/null 2>&1; then
    output=$(mktemp "${TMPDIR:-/tmp}/release-simple-remote.XXXXXX")
    TMP_FILES+=("$output")
    if run_with_spinner "检查远端 Tag $tag..." "$output" 1 \
      env GIT_TERMINAL_PROMPT=0 git -c http.lowSpeedLimit=1 \
      -c http.lowSpeedTime=5 ls-remote --tags origin "refs/tags/$tag"; then
      if [[ -s "$output" ]]; then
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

# 0=缺失，1=待提交，2=已提交
changelog_status() {
  local version="$1" rel path
  rel=$(notes_path "$version")
  path="$ROOT_DIR/$rel"
  [[ -e "$path" ]] || return 0
  if git cat-file -e "HEAD:$rel" 2>/dev/null \
    && git diff --quiet HEAD -- "$rel" \
    && [[ -z "$(git status --porcelain=v1 -- "$rel")" ]]; then
    return 2
  fi
  return 1
}

release_cache_tag=""
release_cache_state=""
release_status() {
  local tag="$1" state=2
  if [[ "$release_cache_tag" == "$tag" ]]; then
    return "$release_cache_state"
  fi
  if command -v gh >/dev/null 2>&1; then
    state=1
    run_with_spinner "查询 GitHub Release $tag..." /dev/null 1 \
      env GH_PROMPT_DISABLED=1 gh release view "$tag" && state=0
  fi
  release_cache_tag="$tag"
  release_cache_state="$state"
  return "$state"
}

branch_push_pending() {
  local ahead
  [[ -n "$branch" ]] || return 1
  git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1 || return 1
  ahead=$(git rev-list --count '@{u}..HEAD' 2>/dev/null) || return 1
  ((ahead > 0))
}

release_complete() {
  local version="$1" tag status=0
  tag=$(tag_ref_for_version "$version") || return 1
  remote_tag_status "$tag" || return 1
  changelog_status "$version" || status=$?
  ((status == 2)) || return 1
  release_status "$tag" || return 1
}

next_version_from_cliff() {
  local config="$ROOT_DIR/.cliff.toml" output token bumped
  require_command git-cliff || die '缺少 git-cliff，无法推断下一个版本。'
  [[ -f "$config" ]] || die "找不到 .cliff.toml 配置: $config"
  token=$(github_token) || return 1
  output=$(mktemp "${TMPDIR:-/tmp}/release-simple-cliff.XXXXXX")
  TMP_FILES+=("$output")

  if ! run_with_spinner '根据 Tag 和 Conventional Commits 推断版本...' "$output" 0 \
    env NO_COLOR=1 CLICOLOR=0 GITHUB_TOKEN="$token" git cliff \
    --config "$config" --bumped-version --use-branch-tags; then
    die 'git-cliff 推断下一个版本失败。'
  fi

  output=$(tr -d '\r' <"$output")
  bumped="${output##*$'\n'}"
  bumped="${bumped#v}"
  [[ "$bumped" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]] \
    || die "git-cliff 返回无效版本: $output"
  printf '%s\n' "$bumped"
}

confirm() {
  local prompt="$1" default="${2:-N}" answer label
  if ((apply_all)); then
    info "自动执行: $prompt"
    return 0
  fi
  if [[ "$default" == "Y" ]]; then label='Y/n/a'; else label='y/N/a'; fi
  printf '  %s%s [%s] %s' "$C_PROMPT" "$prompt" "$label" "$C_RESET" >&2
  if ! IFS= read -r answer; then
    printf '\n' >&2
    return 1
  fi
  case "$answer" in
    y | Y) return 0 ;;
    a | A)
      apply_all=1
      success '已启用全部执行；后续步骤将自动确认。'
      return 0
      ;;
    "")
      [[ "$default" == "Y" ]]
      return
      ;;
    *) return 1 ;;
  esac
}

task_line() {
  local mark="$1" color="$2" label="$3" detail="$4" state="$5" state_color="$6"
  printf '  %s%s%s %-10s %s%-8s%s %s\n' \
    "$color" "$mark" "$C_RESET" "$label" "$state_color" "[$state]" "$C_RESET" "$detail" >&2
}

show_tasks() {
  local ref tag_state=1 tag_mark='○' tag_color="$C_WARN" tag_text='待创建'
  local remote_state=2 log_state=0
  local log_mark='○' log_color="$C_WARN" log_text='待生成'
  local commit_mark='○' commit_color="$C_WARN" commit_text='待提交'
  local push_mark='○' push_color="$C_WARN" push_text='待推送' ahead
  local release_mark='·' release_color="$C_DIM" release_text='等待 Tag'
  local release_state=2

  if ref=$(tag_ref_for_version "$version"); then
    target_tag="$ref"
    tag_state=0
    remote_tag_status "$target_tag" || remote_state=$?
  else
    target_tag="v$version"
  fi

  if ((tag_state == 0)); then
    if ((remote_state == 0)); then
      tag_mark='✓' tag_color="$C_SUCCESS" tag_text='已推送'
    elif ((remote_state == 1)); then
      tag_mark='○' tag_color="$C_WARN" tag_text='待推送'
    else
      tag_mark='?' tag_color="$C_WARN" tag_text='待确认'
    fi
  fi

  changelog_status "$version" || log_state=$?
  case "$log_state" in
    2)
      log_mark='✓' log_color="$C_SUCCESS" log_text='已提交'
      commit_mark='✓' commit_color="$C_SUCCESS" commit_text='已提交'
      ;;
    1) log_mark='○' log_color="$C_WARN" log_text='待提交' ;;
  esac

  if [[ -z "$branch" ]]; then
    push_mark='!' push_color="$C_WARN" push_text='detached HEAD'
  elif ! git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
    push_mark='!' push_color="$C_WARN" push_text='未配置 upstream'
  else
    ahead=$(git rev-list --count '@{u}..HEAD' 2>/dev/null || true)
    if [[ "${ahead:-0}" == "0" ]]; then
      push_mark='✓' push_color="$C_SUCCESS" push_text='已同步'
    fi
  fi

  if ((tag_state == 1)); then
    release_text='等待 Tag'
  elif ((remote_state != 0)); then
    release_text='等待推送 Tag'
  else
    release_status "$target_tag" || release_state=$?
    if ((release_state == 0)); then
      release_mark='✓' release_color="$C_SUCCESS" release_text='已发布'
    elif ((release_state == 1)); then
      release_mark='○' release_color="$C_WARN" release_text='待创建'
    else
      release_mark='?' release_color="$C_WARN" release_text='无法确认'
    fi
  fi

  printf '\n%s发布任务%s  Release %s%s\n' "$C_BOLD" "$C_RESET" "$target_tag" "$C_RESET" >&2
  printf '%s  %s · %s · HEAD %s%s\n\n' \
    "$C_DIM" "$(repository_label)" "${branch:-detached HEAD}" "$commit" "$C_RESET" >&2
  task_line "$tag_mark" "$tag_color" 'Tag' "$target_tag @ $commit" "$tag_text" "$tag_color"
  task_line "$log_mark" "$log_color" 'Changelog' "$(notes_path "$version")" "$log_text" "$log_color"
  task_line "$commit_mark" "$commit_color" 'Commit' "chore(version): 🎉 bump to $target_tag" "$commit_text" "$commit_color"
  task_line "$push_mark" "$push_color" 'Push' "${branch:-detached HEAD} → origin" "$push_text" "$push_color"
  task_line "$release_mark" "$release_color" 'Release' "GitHub Release $target_tag" "$release_text" "$release_color"
  printf '%s  Enter=默认 · a=全部执行 · Ctrl-C=暂停后继续%s\n\n' "$C_DIM" "$C_RESET" >&2
}

ui_step() {
  printf '\n%s▶ %s%s  %s\n' "$C_PROMPT" "$1" "$C_RESET" "$2" >&2
}

decline_missing() {
  warn "已跳过: $*"
  info '未完成项会在下次运行时重新检测。'
  exit 0
}

create_tag_and_push() {
  git remote get-url origin >/dev/null 2>&1 \
    || die '未配置 origin remote，无法推送 Tag。'
  run_with_spinner "创建 annotated Tag $target_tag..." /dev/null 0 \
    git tag -a "$target_tag" -m "Release $target_tag" \
    || die "Tag 创建失败: $target_tag"
  success "已创建 Tag: $target_tag"

  run_with_spinner "推送 Tag $target_tag..." /dev/null 0 \
    git push origin "$target_tag" \
    || die "Tag 推送失败: $target_tag"
  remote_tag_cache_tag="$target_tag"
  remote_tag_cache_state=0
  success "已推送 Tag: $target_tag"
}

push_tag() {
  git remote get-url origin >/dev/null 2>&1 \
    || die '未配置 origin remote，无法推送 Tag。'
  run_with_spinner "推送 Tag $target_tag..." /dev/null 0 \
    git push origin "$target_tag" \
    || die "Tag 推送失败: $target_tag"
  remote_tag_cache_tag="$target_tag"
  remote_tag_cache_state=0
  success "已推送 Tag: $target_tag"
}

generate_changelog() {
  local notes_rel notes_file stats_rel stats_file config token tmp
  require_command git-cliff || die '缺少 git-cliff，无法生成 changelog。'
  require_command node || die '缺少 node，无法生成统计 SVG。'
  [[ -n "$branch" ]] || die '当前处于 detached HEAD，无法提交 changelog。'
  git remote get-url origin >/dev/null 2>&1 \
    || die '未配置 origin remote，无法推送 changelog。'
  token=$(github_token) || exit 1
  config="$ROOT_DIR/.cliff.toml"
  [[ -f "$config" ]] || die "找不到 .cliff.toml 配置: $config"

  notes_rel=$(notes_path "$version")
  notes_file="$ROOT_DIR/$notes_rel"
  stats_rel=$(stats_path "$version")
  stats_file="$ROOT_DIR/$stats_rel"
  tmp=$(mktemp "${TMPDIR:-/tmp}/release-simple-changelog.XXXXXX")
  TMP_FILES+=("$tmp")

  run_with_spinner "生成 $notes_rel..." "$tmp" 0 \
    env GITHUB_TOKEN="$token" git cliff \
    --config "$config" --latest --prepend "$tmp" \
    || die '生成 changelog 失败。'
  grep -q '^### ' "$tmp" || die '没有可发布的变更，未创建 changelog。'

  mkdir -p "$(dirname -- "$stats_file")"
  run_with_spinner "生成统计图 $stats_rel..." "$stats_file" 0 \
    node "$ROOT_DIR/.report-foundry/changelog/changelog-stats.mjs" \
    --config "$config" --latest --output "$stats_file" \
    || die '生成统计 SVG 失败。'

  mkdir -p "$(dirname -- "$notes_file")"
  chmod 644 "$tmp"
  mv -- "$tmp" "$notes_file"
  success "已创建: $notes_rel"
}

push_branch() {
  git remote get-url origin >/dev/null 2>&1 \
    || die '未配置 origin remote，无法推送分支。'
  run_with_spinner "推送分支 $branch..." /dev/null 0 \
    git push origin "$branch" \
    || die "分支推送失败: $branch"
  success "已推送分支: $branch"
}

commit_changelog() {
  local notes_rel stats_rel
  local -a changed
  [[ -n "$branch" ]] || die '当前处于 detached HEAD，无法提交 changelog。'
  notes_rel=$(notes_path "$version")
  [[ -f "$ROOT_DIR/$notes_rel" ]] || die "找不到 changelog 文件: $notes_rel"
  stats_rel=$(stats_path "$version")
  changed=("$notes_rel")
  [[ -f "$ROOT_DIR/$stats_rel" ]] && changed+=("$stats_rel")

  git add -- "${changed[@]}"
  git diff --cached --quiet -- "${changed[@]}" \
    && die "changelog 没有可提交的改动: $notes_rel"
  run_with_spinner "提交 changelog..." /dev/null 0 \
    git commit -m "chore(version): 🎉 bump to $target_tag" \
    || die 'changelog 提交失败。'
  success "已提交 changelog: $notes_rel"
  push_branch
}

create_release() {
  local notes_rel notes_file
  local -a release_args
  require_command gh || die '缺少 gh，无法发布 GitHub Release。'
  gh auth status >/dev/null 2>&1 \
    || die 'gh 尚未登录，请先执行 gh auth login。'
  git remote get-url origin >/dev/null 2>&1 \
    || die '未配置 origin remote，无法创建 GitHub Release。'
  notes_rel=$(notes_path "$version")
  notes_file="$ROOT_DIR/$notes_rel"
  release_args=(release create "$target_tag" --verify-tag --title "$target_tag")
  if [[ -f "$notes_file" ]]; then
    release_args+=(--notes-file "$notes_file")
  else
    release_args+=(--generate-notes)
  fi
  run_with_spinner "创建 GitHub Release $target_tag..." /dev/null 0 \
    gh "${release_args[@]}" \
    || die "创建 GitHub Release 失败: $target_tag"
  release_cache_tag="$target_tag"
  release_cache_state=0
  success "已发布 GitHub Release: $target_tag"
}

while (($# > 0)); do
  case "$1" in
    -h | --help)
      usage; exit 0
      ;;
    -y | --yes) apply_all=1 ;;
    --)
      shift
      while (($# > 0)); do
        ((have_version_arg)) && die "用法错误: $1；使用 --help 查看说明"
        version_arg="$1"
        have_version_arg=1
        shift
      done
      break
      ;;
    -*) die "未知选项: $1；使用 --help 查看说明" ;;
    *)
      ((have_version_arg)) && die "用法错误: $1；使用 --help 查看说明"
      version_arg="$1"
      have_version_arg=1
      ;;
  esac
  shift
done

require_command git || exit 1
ROOT_DIR=$(git rev-parse --show-toplevel 2>/dev/null) \
  || die '当前目录不是 Git 仓库。'
cd "$ROOT_DIR"
git rev-parse --verify --quiet HEAD >/dev/null \
  || die '仓库还没有任何提交，无法创建 Tag。'

interactive=0
[[ -t 0 ]] && interactive=1
START_TIME=$SECONDS
branch=$(git symbolic-ref --quiet --short HEAD || true)
commit=$(git rev-parse --short HEAD)

current_ref=$(latest_release_ref) || current_ref=""
current_version="${current_ref#v}"
current_tag="${current_ref:-无}"
commits_since_current=0
[[ -n "$current_ref" ]] && commits_since_current=$(git rev-list --count "$current_ref..HEAD")

dirty_resume=0
dirty_output=$(git status --porcelain=v1 --untracked-files=all)
if [[ -n "$dirty_output" ]]; then
  only_pending_changelog=1
  pending_notes=$(notes_path "$current_version")
  pending_stats=$(stats_path "$current_version")
  while IFS= read -r line; do
    path="${line:3}"
    path="${path#\"}"
    path="${path%\"}"
    [[ "$path" == "$pending_notes" || "$path" == "$pending_stats" ]] \
      || only_pending_changelog=0
  done <<<"$dirty_output"

  if ((! interactive)) || [[ -z "$current_ref" ]] || ((! only_pending_changelog)); then
    die '工作区不干净，请先提交或暂存现有改动。'
  fi
  dirty_resume=1
  warn "检测到未完成的 changelog: $pending_notes"
fi

version="$version_arg"
if [[ -n "$version" ]]; then
  version="${version#v}"
  [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]] \
    || die "版本格式无效: $version"
else
  info "当前版本: $current_tag"
  suggested_version=""
  if [[ -z "$current_ref" || "$commits_since_current" != "0" ]]; then
    info '根据本地 Tag 和提交推断下一个版本...'
    suggested_version=$(next_version_from_cliff) || exit 1
    info "本地推断版本: v$suggested_version"
  fi

  if ((interactive)) && [[ -n "$current_ref" ]] \
    && ! release_complete "$current_version"; then
    version="$current_version"
    warn "检测到 $current_tag 尚未补全，先检查 Tag、changelog 和 Release。"
  else
    if [[ -n "$current_ref" && "$commits_since_current" == "0" ]]; then
      success "当前 HEAD 已与 $current_tag 一致，没有新提交，无需创建新版本。"
      exit 0
    fi
    if [[ -n "$current_version" && "$suggested_version" == "$current_version" ]]; then
      success "没有可发布的新提交，当前版本仍是 $current_tag。"
      exit 0
    fi

    suggested_tag="v$suggested_version"
    if ((interactive)); then
      printf '%s  创建版本 (vX.Y.Z) [%s]: %s' \
        "$C_PROMPT" "$suggested_tag" "$C_RESET" >&2
      IFS= read -r version || die '已取消。'
      version="${version:-$suggested_tag}"
      version="${version#v}"
    else
      version="$suggested_version"
      info "自动推断版本: v$version"
    fi
  fi
fi

[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]] \
  || die "版本格式无效: $version"
if ((dirty_resume)) && [[ "$version" != "$current_version" ]]; then
  die "工作区只允许恢复 $current_tag 的 changelog，不能创建其他版本。"
fi

target_tag="v$version"
existing_tag=0
if existing_ref=$(tag_ref_for_version "$version"); then
  target_tag="$existing_ref"
  existing_tag=1
fi
git check-ref-format "refs/tags/$target_tag" >/dev/null \
  || die "非法 Tag 名称: $target_tag"

if ((! interactive)); then
  if ((existing_tag)); then
    info "Tag 已存在: $target_tag。非交互环境不补全 changelog 与 Release。"
    exit 0
  fi
  run_with_spinner "创建 annotated Tag $target_tag..." /dev/null 0 \
    git tag -a "$target_tag" -m "Release $target_tag" \
    || die "Tag 创建失败: $target_tag"
  success "已创建本地 Tag: $target_tag"
  info "目标提交: $(git rev-parse --short HEAD)"
  info "非交互环境，跳过推送、changelog 与 GitHub Release。"
  info "需要时执行: git push origin $target_tag"
  exit 0
fi

show_tasks
attempts=0
while :; do
  attempts=$((attempts + 1))
  ((attempts <= 20)) \
    || die '补全步骤重复执行仍未完成，请检查 Tag、changelog 和 Release 状态。'

  if ! existing_ref=$(tag_ref_for_version "$version"); then
    ui_step '1/5 Tag' "创建并推送 annotated Tag $target_tag"
    info "目标提交: $commit"
    confirm "创建并推送 Tag $target_tag" Y || decline_missing "Tag $target_tag"
    create_tag_and_push
    continue
  fi
  target_tag="$existing_ref"

  remote_state=0
  remote_tag_status "$target_tag" || remote_state=$?
  if ((remote_state != 0)); then
    ui_step '1/5 Tag' "推送已有 Tag $target_tag"
    if ((remote_state == 2)); then
      warn '无法确认远端 Tag 状态。'
    else
      info '本地 Tag 已创建，远端尚未推送。'
    fi
    confirm "推送 Tag $target_tag" Y || decline_missing "远端 Tag $target_tag"
    push_tag
    continue
  fi

  changelog_state=0
  changelog_status "$version" || changelog_state=$?
  if ((changelog_state == 0)); then
    ui_step '2/5 Changelog' "生成、提交并推送 $(notes_path "$version")"
    confirm "生成 changelog（$(notes_path "$version")），提交并推送" Y \
      || decline_missing "$(notes_path "$version")"
    generate_changelog
    commit_changelog
    continue
  fi

  if ((changelog_state == 1)); then
    ui_step '2/5 Changelog' "提交并推送已有 $(notes_path "$version")"
    confirm "提交并推送已有 changelog（$(notes_path "$version")）" Y \
      || decline_missing "$(notes_path "$version") 的提交"
    commit_changelog
    continue
  fi

  if branch_push_pending; then
    ui_step '4/5 Push' "推送 $branch 上未推送的提交"
    confirm "推送分支 $branch" Y || decline_missing "分支 $branch 的推送"
    push_branch
    continue
  fi

  release_state=0
  release_status "$target_tag" || release_state=$?
  if ((release_state != 0)); then
    ui_step '5/5 Release' "创建 GitHub Release $target_tag"
    if ((release_state == 2)); then
      warn '无法确认 GitHub Release 状态。'
    else
      info 'GitHub Release 尚未创建。'
    fi
    confirm "创建 GitHub Release $target_tag" Y \
      || decline_missing "GitHub Release $target_tag"
    create_release
    continue
  fi
  break
done

printf '\n' >&2
success "Release $target_tag 完成 · 用时 $((SECONDS - START_TIME))s"
info 'Tag、changelog 和 GitHub Release 均已就绪。'
