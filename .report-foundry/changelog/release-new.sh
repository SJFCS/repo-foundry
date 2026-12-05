#!/usr/bin/env bash
# Resumable release flow: Tag -> Changelog -> Commit -> Push -> GitHub Release.
set -euo pipefail

AUTO=0
INTERACTIVE=0
UI=0
ARG=""
HAVE_ARG=0
VERSION=""
ROOT=""
BRANCH=""
HEAD=""
CUR_REF=""
CUR_VERSION=""
CUR_TAG=""
TAG=""
DIRTY=0
START=$SECONDS
TMP=()
LOG_FILE=""
UI_ACTIVE=0
UI_PID=""
UI_STATUS=""
UI_STATUS_H=0
UI_PROGRESS="准备发布..."
UI_PROMPT=""
UI_SPIN=0
SPIN=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
CHECK_REF=""
CHECK_REMOTE=1
CHECK_LOG=0
CHECK_RELEASE=2

usage() {
  cat <<'EOF'
用法:
  ./.report-foundry/changelog/release-new.sh [--interactive] [-y|--yes] [版本]
  ./.report-foundry/changelog/release-new.sh --help

选项:
  -i, --interactive  stdin 不是终端时从 /dev/tty 接管输入
  -y, --yes          跳过逐步确认
  -h, --help         显示帮助

终端使用原生 Shell 面板与日志；非交互环境只创建本地 annotated Tag。
中断后重跑会补全缺失步骤。
EOF
}

ui_leave() {
  ((UI_ACTIVE)) || return 0
  printf '\033[?7h\033[?25h\033[?1049l' >&2
  UI_ACTIVE=0
}

ui_enter() {
  printf '\033[?1049h\033[?25l\033[?7l' >&2
  UI_ACTIVE=1
}

ui_width() {
  local text="$1" char i width=0
  for ((i = 0; i < ${#text}; i += 1)); do
    char="${text:i:1}"
    if [[ "$char" == [[:ascii:]] ]]; then
      width=$((width + 1))
    elif [[ "$char" == "·" ]]; then
      width=$((width + 1))
    else
      width=$((width + 2))
    fi
  done
  printf '%s' "$width"
}

ui_box() {
  local title="$1" width=0 line line_width title_width fill
  shift
  for line in "$@"; do
    line_width=$(ui_width "$line")
    ((line_width > width)) && width=$line_width
  done
  title_width=$(ui_width "$title")
  if ((title_width + 1 > width)); then
    width=$((title_width + 1))
  fi
  fill=$(printf '%*s' "$((width - title_width - 1))" '')
  fill="${fill// /─}"
  printf '╭─ %s %s╮\n' "$title" "$fill"
  for line in "$@"; do
    line_width=$(ui_width "$line")
    printf '│ %s%*s │\n' "$line" "$((width - line_width))" ''
  done
  fill=$(printf '%*s' "$((width + 2))" '')
  fill="${fill// /─}"
  printf '╰%s╯\n' "$fill"
}

ui_set_status() {
  local title="$1"
  shift
  UI_STATUS=$(ui_box "$title" "$@")
  UI_STATUS_H=$(printf '%s\n' "$UI_STATUS" | awk 'END { print NR }')
}

render_ui() {
  ((UI_ACTIVE)) || return 0
  local size rows cols log_h rule logs="" line count=0 prompt
  size=$(stty size <&2 2>/dev/null || true)
  rows="${size%% *}"
  cols="${size##* }"
  [[ "$rows" =~ ^[0-9]+$ ]] || rows=24
  [[ "$cols" =~ ^[0-9]+$ ]] || cols=80
  ((cols >= 20)) || cols=80
  log_h=$((rows - UI_STATUS_H - 4))
  ((log_h >= 1)) || log_h=1
  rule=$(printf '%*s' "$((cols - 4))" '')
  rule="${rule// /─}"
  logs=$(tail -n "$log_h" "$LOG_FILE" 2>/dev/null \
    | sed $'s/\033\\[[0-9;?]*[ -/]*[@-~]//g' \
    | tr -d '\r\b' | tr '\t' ' ' || true)
  printf '\033[H' >&2
  printf '%s\n' "$UI_STATUS" >&2
  printf '  %s\033[K\n' "$UI_PROGRESS" >&2
  printf '  %s\033[K\n' "$rule" >&2
  if [[ -n "$logs" ]]; then
    while IFS= read -r line; do
      printf '  %s\033[K\n' "$line" >&2
      count=$((count + 1))
    done <<<"$logs"
  fi
  while ((count < log_h)); do
    printf '\033[K\n' >&2
    count=$((count + 1))
  done
  if [[ -n "$UI_PROMPT" ]]; then
    prompt="${UI_PROMPT:0:cols-2}"
    printf '\r  %s\033[K\033[?25h' "$prompt" >&2
  else
    printf '  %s\033[J\033[?25l' "$rule" >&2
  fi
}

ui_start() {
  ((UI)) || return 0
  LOG_FILE=$(mktemp "${TMPDIR:-/tmp}/release-new-ui.XXXXXX")
  TMP+=("$LOG_FILE")
  ui_enter
  ui_set_status 'Release Console' \
    "$(repo_name) · ${BRANCH:-detached HEAD} · HEAD $HEAD"
  UI_PROGRESS='○ 准备发布...'
  render_ui
}

# shellcheck disable=SC2329
cleanup() {
  local file
  ui_leave
  for file in ${TMP[@]+"${TMP[@]}"}; do
    [[ ! -e "$file" ]] || rm -f "$file"
  done
}

# shellcheck disable=SC2329
on_interrupt() {
  [[ -z "$UI_PID" ]] || kill "$UI_PID" 2>/dev/null || true
  ui_leave
  printf '! 操作已中断；重跑会继续补全缺失步骤。\n' >&2
  exit 130
}

say() {
  local level="$1"
  shift
  if ((UI)); then
    printf '[%s] %s\n' "$level" "$*" >>"$LOG_FILE"
    render_ui
  else
    printf '%s\n' "$*" >&2
  fi
}

info() { say info "$@"; }
ok() { say info "✓ $*"; }
warn() { say warn "! $*"; }
die() {
  ((! UI_ACTIVE)) || {
    printf '[error] ✗ 错误: %s\n' "$*" >>"$LOG_FILE"
    render_ui
    ui_leave
  }
  printf '✗ 错误: %s\n' "$*" >&2
  exit 1
}
pause() {
  ((! UI_ACTIVE)) || ui_leave
  printf '! 已暂停；重跑会继续补全缺失步骤。\n' >&2
  exit 0
}
finish() {
  ui_leave
  printf '%s\n' "$*" >&2
  exit 0
}

need() {
  local cmd
  for cmd in "$@"; do
    command -v "$cmd" >/dev/null 2>&1 || die "缺少命令: $cmd"
  done
}

run() {
  local title="$1"
  local start=$SECONDS rc=0 quiet="" capture=""
  shift
  if [[ "${1:-}" == "--quiet" ]]; then
    quiet=1
    shift
  fi
  if [[ "${1:-}" == "--capture" ]]; then
    capture="$2"
    shift 2
  fi
  if ((! UI)); then
    if [[ -n "$quiet" ]]; then
      "$@" >/dev/null 2>&1
    else
      "$@"
    fi
    return
  fi
  [[ -n "$quiet" ]] || printf '\n[cmd] %s\n' "$title" >>"$LOG_FILE"
  UI_PROGRESS="${SPIN[0]} $title"
  render_ui
  if [[ -n "$quiet" ]]; then
    env NO_COLOR=1 TERM=dumb CLICOLOR=0 PAGER=cat GIT_PAGER=cat GH_PAGER=cat \
      GH_PROMPT_DISABLED=1 GIT_TERMINAL_PROMPT=0 \
      "$@" >/dev/null 2>&1 &
  elif [[ -n "$capture" ]]; then
    env NO_COLOR=1 TERM=dumb CLICOLOR=0 PAGER=cat GIT_PAGER=cat GH_PAGER=cat \
      GH_PROMPT_DISABLED=1 GIT_TERMINAL_PROMPT=0 \
      "$@" >"$capture" 2>>"$LOG_FILE" &
  else
    env NO_COLOR=1 TERM=dumb CLICOLOR=0 PAGER=cat GIT_PAGER=cat GH_PAGER=cat \
      GH_PROMPT_DISABLED=1 GIT_TERMINAL_PROMPT=0 \
      "$@" >>"$LOG_FILE" 2>&1 &
  fi
  UI_PID=$!
  while kill -0 "$UI_PID" 2>/dev/null; do
    UI_PROGRESS="${SPIN[UI_SPIN]} $title · $((SECONDS - start))s"
    UI_SPIN=$(((UI_SPIN + 1) % ${#SPIN[@]}))
    render_ui
    sleep 0.1
  done
  wait "$UI_PID" || rc=$?
  UI_PID=""
  if ((rc == 0)); then
    UI_PROGRESS="✓ $title"
  else
    UI_PROGRESS="✗ $title"
  fi
  render_ui
  [[ -z "$capture" ]] || cat "$capture"
  return "$rc"
}

confirm() {
  local prompt="$1" answer=""
  if ((AUTO)); then
    info "自动执行: $prompt"
    return 0
  fi
  if ((UI)); then
    local rc=0
    UI_PROMPT="$prompt [Y/n] "
    render_ui
    IFS= read -r answer || rc=$?
    UI_PROMPT=""
    render_ui
    ((rc == 0)) || return "$rc"
    [[ "$answer" != n && "$answer" != N ]]
    return
  fi
  printf '%s [Y/n] ' "$prompt" >&2
  IFS= read -r answer || return 1
  [[ "$answer" != n && "$answer" != N ]]
}

ask_version() {
  local default="$1" result=""
  if ((UI)); then
    local rc=0
    UI_PROMPT="Release version [$default]: "
    render_ui
    IFS= read -r result || rc=$?
    UI_PROMPT=""
    render_ui
    ((rc == 0)) || die "已取消。"
    result="${result:-$default}"
  else
    printf 'Release version [%s]: ' "$default" >&2
    IFS= read -r result || die "已取消。"
    result="${result:-$default}"
  fi
  printf '%s\n' "$result"
}

repo_name() {
  local url
  url=$(git remote get-url origin 2>/dev/null || basename "$ROOT")
  url="${url%.git}"
  if [[ "$url" == *://* ]]; then
    url="${url#*://}"
    url="${url#*/}"
  elif [[ "$url" == *:* ]]; then
    url="${url#*:}"
  fi
  printf '%s\n' "$url"
}

notes_rel() { printf 'CHANGELOG/CHANGELOG-%s.md' "$1"; }
stats_rel() { printf 'CHANGELOG/assets/stats/CHANGELOG-%s.svg' "$1"; }

latest_ref() {
  git tag --merged HEAD --list --sort=-version:refname \
    | awk '/^v?[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$/ { print; exit }'
}

tag_ref() {
  if git show-ref --verify --quiet "refs/tags/v$1"; then
    printf 'v%s\n' "$1"
  elif git show-ref --verify --quiet "refs/tags/$1"; then
    printf '%s\n' "$1"
  else
    return 1
  fi
}

token() {
  if [[ -n "${GITHUB_TOKEN:-}" ]]; then
    printf '%s\n' "$GITHUB_TOKEN"
  elif command -v gh >/dev/null 2>&1; then
    gh auth token 2>/dev/null || true
  fi
}

next_version() {
  local config="$ROOT/.cliff.toml" output bumped capture
  [[ -f "$config" ]] || die "找不到 .cliff.toml: $config"
  need git-cliff
  capture=$(mktemp "${TMPDIR:-/tmp}/release-new-version.XXXXXX")
  TMP+=("$capture")
  output=$(run '根据提交推断下一个版本...' --capture "$capture" \
    env GITHUB_TOKEN="$(token)" git cliff \
    --config "$config" --bumped-version --use-branch-tags) \
    || die 'git-cliff 推断版本失败。'
  bumped="${output##*$'\n'}"
  bumped="${bumped%$'\r'}"
  bumped="${bumped#v}"
  [[ "$bumped" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]] \
    || die "git-cliff 返回无效版本: $output"
  printf '%s\n' "$bumped"
}

# 0=remote tag exists, 1=missing, 2=unknown
remote_tag() {
  local status=0
  git remote get-url origin >/dev/null 2>&1 || return 2
  run "检查远端 Tag $1..." --quiet env GIT_TERMINAL_PROMPT=0 git \
    -c http.lowSpeedLimit=1 -c http.lowSpeedTime=5 \
    ls-remote --exit-code --tags origin "refs/tags/$1" \
    || status=$?
  case "$status" in
    0) return 0 ;;
    2) return 1 ;;
    *) return 2 ;;
  esac
}

# 0=missing, 1=uncommitted, 2=committed
changelog_state() {
  local rel path
  rel=$(notes_rel "$1")
  path="$ROOT/$rel"
  [[ -e "$path" ]] || return 0
  git cat-file -e "HEAD:$rel" 2>/dev/null || return 1
  git diff --quiet HEAD -- "$rel" 2>/dev/null || return 1
  [[ -z "$(git status --porcelain=v1 -- "$rel")" ]] || return 1
  return 2
}

# 0=exists, 1=missing, 2=unknown
release_state() {
  command -v gh >/dev/null 2>&1 || return 2
  gh release view "$1" >/dev/null 2>&1 || return 1
  return 0
}

release_complete() {
  local tag state=0
  tag=$(tag_ref "$1") || return 1
  remote_tag "$tag" || return 1
  changelog_state "$1" || state=$?
  ((state == 2)) || return 1
  release_state "$tag" || return 1
}

push_pending() {
  local ahead
  [[ -n "$BRANCH" ]] || return 1
  git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1 || return 1
  ahead=$(git rev-list --count '@{u}..HEAD' 2>/dev/null) || return 1
  ((ahead > 0))
}

status() {
  local ref tag_state="未创建" remote=2 log=0 push="detached" release="等待 Tag"
  local ahead log_state=0 release_state_num=2
  if ref=$(tag_ref "$VERSION"); then
    remote=0
    remote_tag "$ref" || remote=$?
    case "$remote" in
      0) tag_state="已同步" ;;
      1) tag_state="待推送" ;;
      *) tag_state="无法确认" ;;
    esac
  fi
  changelog_state "$VERSION" || log=$?
  if [[ -n "$BRANCH" ]] && git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
    ahead=$(git rev-list --count '@{u}..HEAD' 2>/dev/null || true)
    [[ "${ahead:-0}" == 0 ]] && push="已同步" || push="待推送"
  elif [[ -n "$BRANCH" ]]; then
    push="无 upstream"
  fi
  if [[ -n "$ref" && "$remote" == 0 ]]; then
    release=0
    release_state "$ref" || release=$?
    release_state_num=$release
    case "$release" in
      0) release="已发布" ;;
      1) release="未创建" ;;
      *) release="无法确认" ;;
    esac
  fi
  log_state=$log
  CHECK_REF="$ref"
  CHECK_REMOTE="$remote"
  CHECK_LOG="$log_state"
  CHECK_RELEASE="$release_state_num"
  case "$log" in 0) log="缺失" ;; 1) log="待提交" ;; *) log="已提交" ;; esac
  local -a rows=(
    "Target   $TAG"
    "Repo     $(repo_name) · ${BRANCH:-detached HEAD} · HEAD $HEAD"
    ""
    "Tag       $tag_state"
    "Changelog $log"
    "Push      $push"
    "Release   $release"
  )
  if ((UI)); then
    ui_set_status 'Release Console' "${rows[@]}"
    UI_PROGRESS='○ 等待下一步...'
    render_ui
  else
    printf '%s\n' "${rows[@]}" >&2
  fi
}

sync_tag() {
  git remote get-url origin >/dev/null 2>&1 || die '未配置 origin remote。'
  if ! tag_ref "$VERSION" >/dev/null; then
    git tag -a "$TAG" -m "Release $TAG" || die "Tag 创建失败: $TAG"
    ok "已创建 Tag: $TAG"
  fi
  run "推送 Tag $TAG..." git push origin "$TAG" || die "Tag 推送失败: ${TAG}（可重跑补推）"
  ok "已推送 Tag: $TAG"
}

sync_changelog() {
  local notes stats config tmp
  [[ -n "$BRANCH" ]] || die 'detached HEAD 无法提交 changelog。'
  git remote get-url origin >/dev/null 2>&1 || die '未配置 origin remote。'
  need git-cliff node
  config="$ROOT/.cliff.toml"
  [[ -f "$config" ]] || die "找不到 .cliff.toml: $config"
  notes=$(notes_rel "$VERSION")
  stats=$(stats_rel "$VERSION")
  if changelog_state "$VERSION"; then
    tmp=$(mktemp "${TMPDIR:-/tmp}/release-new.XXXXXX")
    TMP+=("$tmp")
    run "生成 $notes..." env GITHUB_TOKEN="$(token)" git cliff \
      --config "$config" --latest --prepend "$tmp" || die '生成 changelog 失败。'
    grep -q '^### ' "$tmp" || die '没有可发布的变更。'
    mkdir -p "$(dirname "$ROOT/$stats")"
    run "生成 $stats..." node "$ROOT/.report-foundry/changelog/changelog-stats.mjs" \
      --config "$config" --latest --output "$ROOT/$stats" || die '生成统计 SVG 失败。'
    mkdir -p "$(dirname "$ROOT/$notes")"
    chmod 644 "$tmp"
    mv "$tmp" "$ROOT/$notes"
    ok "已生成: $notes"
  fi
  git add -- "$notes"
  [[ ! -f "$ROOT/$stats" ]] || git add -- "$stats"
  git diff --cached --quiet && die 'changelog 没有可提交的改动。'
  run '提交版本文件...' git commit -m "chore(version): 🎉 bump to $TAG" \
    || die '版本提交失败（文件已暂存，可重跑）'
  ok "已提交: $TAG"
  run "推送分支 $BRANCH..." git push origin "$BRANCH" || die "分支推送失败: ${BRANCH}"
  ok "已推送分支: $BRANCH"
}

make_release() {
  local notes args
  need gh
  gh auth status >/dev/null 2>&1 || die 'gh 未登录，请先执行 gh auth login。'
  notes="$ROOT/$(notes_rel "$VERSION")"
  args=(release create "$TAG" --verify-tag --title "$TAG")
  if [[ -f "$notes" ]]; then
    args+=(--notes-file "$notes")
  else
    args+=(--generate-notes)
  fi
  run "创建 GitHub Release $TAG..." gh "${args[@]}" \
    || die "GitHub Release 创建失败: ${TAG}（可重跑）"
  ok "已发布 GitHub Release: $TAG"
}

while (($#)); do
  case "$1" in
    -h | --help)
      usage; exit 0
      ;;
    -i | --interactive) INTERACTIVE=1 ;;
    -y | --yes) AUTO=1 ;;
    -*) die "未知选项: $1" ;;
    *)
      ((HAVE_ARG == 0)) || die '只能指定一个版本。'
      ARG="$1"
      HAVE_ARG=1
      ;;
  esac
  shift
done

need git
trap 'cleanup' EXIT
trap 'on_interrupt' INT
ROOT=$(git rev-parse --show-toplevel 2>/dev/null) || die '当前目录不是 Git 仓库。'
cd "$ROOT"
git rev-parse --verify --quiet HEAD >/dev/null || die '仓库还没有提交。'

if ((INTERACTIVE)) && [[ ! -t 0 ]]; then
  exec 0</dev/tty || die '--interactive 需要 /dev/tty。'
fi
[[ ! -t 0 ]] || INTERACTIVE=1
if ((INTERACTIVE)) && [[ "${TERM:-}" != dumb ]]; then
  UI=1
fi

BRANCH=$(git symbolic-ref --quiet --short HEAD || true)
HEAD=$(git rev-parse --short HEAD)
ui_start
CUR_REF=$(latest_ref) || CUR_REF=""
CUR_VERSION="${CUR_REF#v}"
CUR_TAG="${CUR_REF:-无}"

dirty=$(git status --porcelain=v1 --untracked-files=all)
if [[ -n "$dirty" ]]; then
  ((INTERACTIVE)) && [[ -n "$CUR_REF" ]] || die '工作区不干净，请先提交或暂存改动。'
  while IFS= read -r line; do
    path="${line:3}"
    path="${path#\"}"
    path="${path%\"}"
    [[ "$path" == "$(notes_rel "$CUR_VERSION")" || "$path" == "$(stats_rel "$CUR_VERSION")" ]] \
      || die '工作区不干净，只允许恢复当前版本的 changelog。'
  done <<<"$dirty"
  DIRTY=1
  warn "检测到未完成的 changelog: $(notes_rel "$CUR_VERSION")"
fi

if ((HAVE_ARG)); then
  VERSION="${ARG#v}"
else
  info "当前版本: $CUR_TAG"
  suggested=""
  if [[ -z "$CUR_REF" ]] || [[ "$(git rev-list --count "$CUR_REF..HEAD")" != 0 ]]; then
    suggested=$(next_version)
    info "推断版本: v$suggested"
  fi
  if ((INTERACTIVE)) && [[ -n "$CUR_REF" ]] && ! release_complete "$CUR_VERSION"; then
    VERSION="$CUR_VERSION"
    warn "继续补全未完成的 ${CUR_TAG}。"
  elif [[ -n "$CUR_REF" && -z "$suggested" ]]; then
    finish "✓ 当前 HEAD 没有新提交。"
  elif [[ -n "$CUR_VERSION" && "$suggested" == "$CUR_VERSION" ]]; then
    finish "✓ 没有可发布的新提交，当前版本仍是 ${CUR_TAG}。"
  elif ((INTERACTIVE)); then
    VERSION=$(ask_version "v$suggested")
    VERSION="${VERSION#v}"
  else
    VERSION="$suggested"
  fi
fi

[[ "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]] \
  || die "版本格式无效: $VERSION"
((DIRTY == 0)) || [[ "$VERSION" == "$CUR_VERSION" ]] \
  || die "只能恢复 $CUR_TAG 的 changelog。"
TAG=$(tag_ref "$VERSION") || TAG="v$VERSION"
git check-ref-format "refs/tags/$TAG" >/dev/null || die "非法 Tag: $TAG"

if ((! INTERACTIVE)); then
  tag_ref "$VERSION" >/dev/null && {
    finish "Tag 已存在: ${TAG}；非交互环境不继续。"
  }
  git tag -a "$TAG" -m "Release $TAG" || die "Tag 创建失败: $TAG"
  ok "已创建本地 Tag: $TAG"
  info "非交互环境：跳过推送、changelog 与 Release。"
  exit 0
fi

for ((attempt = 1; attempt <= 20; attempt += 1)); do
  status
  remote=$CHECK_REMOTE
  if [[ -n "$CHECK_REF" ]]; then
    TAG="$CHECK_REF"
  else
    remote=1
  fi
  if ((remote)); then
    confirm "同步 Tag ${TAG}？" || pause
    sync_tag
    continue
  fi
  changelog=$CHECK_LOG
  if ((changelog < 2)); then
    confirm "生成/提交 changelog 并推送分支？" || pause
    sync_changelog
    continue
  fi
  if push_pending; then
    confirm "推送分支 ${BRANCH}？" || pause
    run "推送分支 $BRANCH..." git push origin "$BRANCH" || die "分支推送失败: ${BRANCH}"
    ok "已推送分支: $BRANCH"
    continue
  fi
  release=$CHECK_RELEASE
  if ((release)); then
    confirm "创建 GitHub Release ${TAG}？" || pause
    make_release
    continue
  fi
  break
done

status
finish "✓ Release $TAG 完成 · 用时 $((SECONDS - START))s"
