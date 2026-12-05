# @module release/flow
# shellcheck shell=bash
#
# 发布业务逻辑：检查 Tag、Changelog、版本提交、分支推送和 GitHub Release，
# 然后只执行仍然缺失的步骤。这里不直接绘制界面，也不解析终端按键。

FLOW_ROOT=""
FLOW_BRANCH=""
FLOW_HEAD=""
FLOW_INTERACTIVE=0
FLOW_NONINTERACTIVE=0
FLOW_VERSION_ARG=""
FLOW_CURRENT_REF=""
FLOW_CURRENT_VERSION=""
FLOW_COMMITS_SINCE=0
FLOW_VERSION=""
FLOW_TAG=""
FLOW_DIRTY_RESUME=0
FLOW_NOTES_TMP=""
FLOW_GITHUB_TOKEN=""

export UI_CURRENT_STEP UI_REPO_LINE

FLOW_LOCAL_REF=""
FLOW_REMOTE_STATE=2
FLOW_CHANGELOG_STATE=0
FLOW_RELEASE_STATE=2
FLOW_PUSH_PENDING=1

FLOW_REMOTE_CACHE_TAG=""
FLOW_REMOTE_CACHE_STATE=""
FLOW_RELEASE_CACHE_TAG=""
FLOW_RELEASE_CACHE_STATE=""

# 检查命令是否存在。
# 用法: flow_require_command <命令...>
flow_require_command() {
  local command_name missing=()

  for command_name in "$@"; do
    command -v "$command_name" >/dev/null 2>&1 || missing+=("$command_name")
  done

  if ((${#missing[@]})); then
    flow_die "缺少命令: ${missing[*]}"
  fi
}

# 以失败结束流程。
# 用法: flow_die <文本>
flow_die() {
  ui_fail "$1"
  exit 1
}

# 生成版本文件路径。
# 用法: flow_notes_rel <版本>
flow_notes_rel() {
  printf 'CHANGELOG/CHANGELOG-%s.md' "$1"
}

# 生成统计 SVG 路径。
# 用法: flow_stats_rel <版本>
flow_stats_rel() {
  printf 'CHANGELOG/assets/stats/CHANGELOG-%s.svg' "$1"
}

# 检查是否配置 origin。
# 用法: flow_has_origin
flow_has_origin() {
  git remote get-url origin >/dev/null 2>&1
}

# 输出仓库标识。
# 用法: flow_repo_name
flow_repo_name() {
  local url

  url=$(git remote get-url origin 2>/dev/null || true)
  if [[ -z "$url" ]]; then
    basename "$FLOW_ROOT"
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

# 读取本地最新语义版本 Tag。
# 用法: flow_latest_release_ref
flow_latest_release_ref() {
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

# 查找本地 Tag，兼容带 v 和不带 v 的写法。
# 用法: flow_tag_ref <版本>
flow_tag_ref() {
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

# 检查远端 Tag。返回 0=存在、1=缺失、2=无法确认。
# 用法: flow_remote_tag_state <tag>
flow_remote_tag_state() {
  local tag="$1" status=0

  if [[ "$FLOW_REMOTE_CACHE_TAG" == "$tag" && -n "$FLOW_REMOTE_CACHE_STATE" ]]; then
    return "$FLOW_REMOTE_CACHE_STATE"
  fi

  if ! flow_has_origin; then
    FLOW_REMOTE_CACHE_TAG="$tag"
    FLOW_REMOTE_CACHE_STATE=2
    return 2
  fi

  GIT_TERMINAL_PROMPT=0 git -c http.lowSpeedLimit=1 -c http.lowSpeedTime=5 \
    ls-remote --exit-code --tags origin "refs/tags/$tag" >/dev/null 2>&1 || status=$?

  case "$status" in
    0) FLOW_REMOTE_CACHE_STATE=0 ;;
    2) FLOW_REMOTE_CACHE_STATE=1 ;;
    *) FLOW_REMOTE_CACHE_STATE=2 ;;
  esac
  FLOW_REMOTE_CACHE_TAG="$tag"
  return "$FLOW_REMOTE_CACHE_STATE"
}

# 检查 changelog。返回 0=缺失、1=未提交/有改动、2=已提交。
# 用法: flow_changelog_state <版本>
flow_changelog_state() {
  local version="$1" rel path

  rel=$(flow_notes_rel "$version")
  path="$FLOW_ROOT/$rel"
  [[ -e "$path" ]] || return 0

  if git cat-file -e "HEAD:$rel" 2>/dev/null \
    && git diff --quiet HEAD -- "$rel" 2>/dev/null \
    && [[ -z "$(git status --porcelain=v1 -- "$rel")" ]]; then
    return 2
  fi

  return 1
}

# 检查 GitHub Release。返回 0=存在、1=缺失、2=无法确认。
# 用法: flow_release_state <tag>
flow_release_state() {
  local tag="$1" status=0

  if [[ "$FLOW_RELEASE_CACHE_TAG" == "$tag" && -n "$FLOW_RELEASE_CACHE_STATE" ]]; then
    return "$FLOW_RELEASE_CACHE_STATE"
  fi

  if ! command -v gh >/dev/null 2>&1; then
    FLOW_RELEASE_CACHE_TAG="$tag"
    FLOW_RELEASE_CACHE_STATE=2
    return 2
  fi

  GH_PROMPT_DISABLED=1 gh release view "$tag" >/dev/null 2>&1 || status=$?
  if ((status == 0)); then
    FLOW_RELEASE_CACHE_STATE=0
  else
    FLOW_RELEASE_CACHE_STATE=1
  fi
  FLOW_RELEASE_CACHE_TAG="$tag"
  return "$FLOW_RELEASE_CACHE_STATE"
}

# 检查一个版本是否已完整发布。
# 用法: flow_release_complete <版本>
flow_release_complete() {
  local tag state=0

  tag=$(flow_tag_ref "$1") || return 1
  flow_remote_tag_state "$tag" || return 1
  flow_changelog_state "$1" || state=$?
  ((state == 2)) || return 1
  flow_release_state "$tag" || return 1
  return 0
}

# 检查当前分支是否有待推送提交。
# 用法: flow_branch_push_pending
flow_branch_push_pending() {
  local ahead

  [[ -n "$FLOW_BRANCH" ]] || return 0
  if ! git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
    return 0
  fi
  ahead=$(git rev-list --count '@{u}..HEAD' 2>/dev/null) || return 0
  ((ahead > 0))
}

# 读取 GitHub Token。只作为命令输入，不输出到日志。
# 用法: flow_github_token
flow_github_token() {
  local token

  if [[ -n "${GITHUB_TOKEN:-}" ]]; then
    printf '%s\n' "$GITHUB_TOKEN"
    return 0
  fi

  flow_require_command gh
  if ! token=$(gh auth token 2>/dev/null) || [[ -z "$token" ]]; then
    flow_die '无法通过 gh 获取 GITHUB_TOKEN，请先执行 gh auth login，或直接设置 GITHUB_TOKEN。'
  fi
  printf '%s\n' "$token"
}

# 推断下一个版本。
# 用法: flow_infer_version
flow_infer_version() {
  local config="$FLOW_ROOT/.cliff.toml" output err_file token bumped

  flow_require_command git-cliff
  [[ -f "$config" ]] || flow_die "找不到 .cliff.toml 配置: $config"
  token=$(flow_github_token)

  UI_CURRENT_STEP="根据提交推断下一个版本"
  ui_touch
  err_file=$(ui_make_temp release-cliff)

  if ! output=$(GITHUB_TOKEN="$token" git cliff \
    --config "$config" --bumped-version --use-branch-tags 2>"$err_file"); then
    flow_die "git-cliff 推断版本失败: $(tail -n 1 "$err_file")"
  fi

  output=$(ui_text_clean "$output")
  bumped="${output##*$'\n'}"
  bumped="${bumped%$'\r'}"
  bumped="${bumped#v}"
  [[ "$bumped" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]] \
    || flow_die "git-cliff 返回无效版本: $output"

  printf '%s\n' "$bumped"
}

# 载入当前分支、提交和最新版本信息。
# 用法: flow_load_context
flow_load_context() {
  FLOW_BRANCH=$(git symbolic-ref --quiet --short HEAD || true)
  FLOW_HEAD=$(git rev-parse --short HEAD)
  FLOW_CURRENT_REF=$(flow_latest_release_ref) || FLOW_CURRENT_REF=""
  FLOW_CURRENT_VERSION="${FLOW_CURRENT_REF#v}"
  FLOW_COMMITS_SINCE=0

  if [[ -n "$FLOW_CURRENT_REF" ]]; then
    FLOW_COMMITS_SINCE=$(git rev-list --count "$FLOW_CURRENT_REF..HEAD")
  fi

  task_prepare_release_tasks
  flow_update_git_view
}

# 在进入全屏界面之前完成所有不会产生交互的预检查。
# 用法: flow_preflight
flow_preflight() {
  local version="${FLOW_VERSION_ARG#v}"

  flow_load_context
  if [[ -n "$version" ]]; then
    flow_validate_version "$version" || flow_die "版本格式无效: $version"
  fi
  flow_check_worktree
}

# 更新独立 Git 窗格。
# 用法: flow_update_git_view
flow_update_git_view() {
  local repo branch_text upstream_text worktree_text ahead behind

  repo=$(flow_repo_name)
  if [[ -n "$FLOW_BRANCH" ]]; then
    branch_text="$FLOW_BRANCH · HEAD $FLOW_HEAD"
  else
    branch_text="detached HEAD · $FLOW_HEAD"
  fi

  if [[ -z "$FLOW_BRANCH" ]]; then
    upstream_text="不可用（detached HEAD）"
  elif git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
    ahead=$(git rev-list --count '@{u}..HEAD' 2>/dev/null || printf '0')
    behind=$(git rev-list --count 'HEAD..@{u}' 2>/dev/null || printf '0')
    upstream_text="origin/$FLOW_BRANCH · ahead $ahead · behind $behind"
  else
    upstream_text="未配置 upstream"
  fi

  if ((FLOW_DIRTY_RESUME)); then
    worktree_text="存在未完成的 changelog"
  elif [[ -n "$(git status --porcelain=v1 --untracked-files=all)" ]]; then
    worktree_text="dirty"
  else
    worktree_text="clean"
  fi

  git_view_set repo "$repo"
  git_view_set branch "$branch_text"
  git_view_set upstream "$upstream_text"
  git_view_set worktree "$worktree_text"

  UI_RELEASE_TAG="${FLOW_TAG:-$FLOW_CURRENT_REF}"
  UI_REPO_LINE="$repo · ${UI_RELEASE_TAG:-待选择版本} · ${FLOW_BRANCH:-detached HEAD} · HEAD $FLOW_HEAD"
}

# 检查工作区，只允许恢复当前版本的 changelog。
# 用法: flow_check_worktree
flow_check_worktree() {
  local dirty_output line path pending_notes pending_stats only_pending=1

  FLOW_DIRTY_RESUME=0
  dirty_output=$(git status --porcelain=v1 --untracked-files=all)
  [[ -n "$dirty_output" ]] || return 0

  pending_notes=$(flow_notes_rel "$FLOW_CURRENT_VERSION")
  pending_stats=$(flow_stats_rel "$FLOW_CURRENT_VERSION")

  while IFS= read -r line; do
    path="${line:3}"
    path="${path#\"}"
    path="${path%\"}"
    [[ "$path" == "$pending_notes" || "$path" == "$pending_stats" ]] || only_pending=0
  done <<<"$dirty_output"

  if ((! FLOW_INTERACTIVE)) || [[ -z "$FLOW_CURRENT_REF" ]] || ((only_pending == 0)); then
    flow_die '工作区不干净，请先提交或暂存现有改动。'
  fi

  FLOW_DIRTY_RESUME=1
  flow_update_git_view
}

# 校验版本号。
# 用法: flow_validate_version <版本>
flow_validate_version() {
  [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.-]+)?$ ]]
}

# 选择目标版本。
# 用法: flow_resolve_version
flow_resolve_version() {
  local suggested="" default_tag="" prompt_label="Release version" input

  FLOW_VERSION="${FLOW_VERSION_ARG#v}"
  if [[ -n "$FLOW_VERSION" ]]; then
    flow_validate_version "$FLOW_VERSION" || flow_die "版本格式无效: $FLOW_VERSION"
  else
    UI_CURRENT_STEP="选择发布版本"
    ui_touch

    if ((FLOW_INTERACTIVE)) && [[ -n "$FLOW_CURRENT_REF" ]] \
      && ! flow_release_complete "$FLOW_CURRENT_VERSION"; then
      FLOW_VERSION="$FLOW_CURRENT_VERSION"
    elif [[ -n "$FLOW_CURRENT_REF" && "$FLOW_COMMITS_SINCE" == "0" ]]; then
      if flow_release_complete "$FLOW_CURRENT_VERSION"; then
        ui_finish "当前 HEAD 已与 ${FLOW_CURRENT_REF} 一致，没有新提交。" 'done'
        exit 0
      else
        FLOW_VERSION="$FLOW_CURRENT_VERSION"
      fi
    else
      if [[ -z "$FLOW_CURRENT_REF" || "$FLOW_COMMITS_SINCE" != "0" ]]; then
        suggested=$(flow_infer_version)
      fi

      if [[ -n "$FLOW_CURRENT_VERSION" && "$suggested" == "$FLOW_CURRENT_VERSION" ]] \
        && flow_release_complete "$FLOW_CURRENT_VERSION"; then
        ui_finish "没有可发布的新提交，当前版本仍是 ${FLOW_CURRENT_REF}。" 'done'
        exit 0
      fi

      if ((! FLOW_INTERACTIVE)); then
        FLOW_VERSION="$suggested"
      else
        default_tag="v${suggested:-$FLOW_CURRENT_VERSION}"
        while :; do
          if ! ui_read_line "$prompt_label (vX.Y.Z)" "$default_tag"; then
            ui_finish "已取消版本选择。" 'skip'
            exit 0
          fi
          input="${UI_INPUT#v}"
          if flow_validate_version "$input"; then
            FLOW_VERSION="$input"
            break
          fi
          prompt_label="版本格式无效，重新输入"
        done
      fi
    fi
  fi

  flow_validate_version "$FLOW_VERSION" || flow_die "版本格式无效: $FLOW_VERSION"
  if ((FLOW_DIRTY_RESUME)) && [[ "$FLOW_VERSION" != "$FLOW_CURRENT_VERSION" ]]; then
    flow_die "工作区只允许恢复 ${FLOW_CURRENT_REF} 的 changelog，不能创建其他版本。"
  fi

  FLOW_LOCAL_REF=$(flow_tag_ref "$FLOW_VERSION") || FLOW_LOCAL_REF=""
  FLOW_TAG="${FLOW_LOCAL_REF:-v$FLOW_VERSION}"
  git check-ref-format "refs/tags/$FLOW_TAG" >/dev/null || flow_die "非法 Tag 名称: $FLOW_TAG"
  flow_update_git_view
}

# 将任务状态映射为界面状态。
# 用法: flow_refresh_tasks
flow_refresh_tasks() {
  FLOW_BRANCH=$(git symbolic-ref --quiet --short HEAD || true)
  FLOW_HEAD=$(git rev-parse --short HEAD)
  FLOW_LOCAL_REF=$(flow_tag_ref "$FLOW_VERSION") || FLOW_LOCAL_REF=""
  if [[ -n "$FLOW_LOCAL_REF" ]]; then
    FLOW_TAG="$FLOW_LOCAL_REF"
    FLOW_REMOTE_STATE=0
    flow_remote_tag_state "$FLOW_TAG" || FLOW_REMOTE_STATE=$?
    case "$FLOW_REMOTE_STATE" in
      0)
        task_set tag 'done' "已同步 $FLOW_TAG"
        ;;
      1)
        task_set tag pending "本地已有，等待推送 $FLOW_TAG"
        ;;
      *)
        task_set tag pending "无法确认远端 $FLOW_TAG"
        ;;
    esac
  else
    FLOW_TAG="v$FLOW_VERSION"
    FLOW_REMOTE_STATE=1
    task_set tag pending "创建并推送 $FLOW_TAG"
  fi

  FLOW_CHANGELOG_STATE=0
  flow_changelog_state "$FLOW_VERSION" || FLOW_CHANGELOG_STATE=$?
  case "$FLOW_CHANGELOG_STATE" in
    0)
      task_set changelog pending "待生成 $(flow_notes_rel "$FLOW_VERSION")"
      task_set commit pending "等待 Changelog"
      ;;
    1)
      task_set changelog 'done' "已生成，等待提交"
      task_set commit pending "提交版本文件"
      ;;
    *)
      task_set changelog 'done' "已提交 $(flow_notes_rel "$FLOW_VERSION")"
      task_set commit 'done' "已提交"
      ;;
  esac

  if [[ -z "$FLOW_BRANCH" ]]; then
    FLOW_PUSH_PENDING=1
    task_set push pending "detached HEAD 无法推送"
  elif ! git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
    FLOW_PUSH_PENDING=1
    task_set push pending "首次推送并设置 upstream"
  elif flow_branch_push_pending; then
    FLOW_PUSH_PENDING=1
    task_set push pending "推送 $FLOW_BRANCH"
  else
    FLOW_PUSH_PENDING=0
    task_set push 'done' "origin/$FLOW_BRANCH 已同步"
  fi

  if ((FLOW_REMOTE_STATE != 0)); then
    FLOW_RELEASE_STATE=1
    task_set release pending "等待远端 Tag"
  else
    FLOW_RELEASE_STATE=0
    flow_release_state "$FLOW_TAG" || FLOW_RELEASE_STATE=$?
    case "$FLOW_RELEASE_STATE" in
      0)
        task_set release 'done' "GitHub Release $FLOW_TAG 已创建"
        ;;
      1)
        task_set release pending "创建 GitHub Release $FLOW_TAG"
        ;;
      *)
        task_set release pending "无法确认 GitHub Release $FLOW_TAG"
        ;;
    esac
  fi

  UI_REPO_LINE="$(flow_repo_name) · $FLOW_TAG · ${FLOW_BRANCH:-detached HEAD} · HEAD $FLOW_HEAD"
  flow_update_git_view
}

# 返回下一个待执行的任务 id；全部完成时返回 done。
# 用法: flow_next_task
flow_next_task() {
  if [[ -z "$FLOW_LOCAL_REF" ]] || ((FLOW_REMOTE_STATE != 0)); then
    printf 'tag\n'
    return 0
  fi
  if [[ "$FLOW_CHANGELOG_STATE" == "0" ]]; then
    printf 'changelog\n'
    return 0
  fi
  if [[ "$FLOW_CHANGELOG_STATE" == "1" ]]; then
    printf 'commit\n'
    return 0
  fi
  if ((FLOW_PUSH_PENDING)); then
    printf 'push\n'
    return 0
  fi
  if ((FLOW_RELEASE_STATE != 0)); then
    printf 'release\n'
    return 0
  fi

  printf 'done\n'
}

# 返回任务对应的动作说明。
# 用法: flow_action_label <任务 id>
flow_action_label() {
  case "$1" in
    tag)
      if [[ -z "$FLOW_LOCAL_REF" ]]; then
        printf '创建并推送 annotated Tag %s\n' "$FLOW_TAG"
      else
        printf '推送已有 Tag %s\n' "$FLOW_TAG"
      fi
      ;;
    changelog)
      printf '生成 %s 和统计 SVG\n' "$(flow_notes_rel "$FLOW_VERSION")"
      ;;
    commit)
      printf '提交版本文件并准备推送\n'
      ;;
    push)
      printf '推送分支 %s\n' "$FLOW_BRANCH"
      ;;
    release)
      printf '创建 GitHub Release %s\n' "$FLOW_TAG"
      ;;
  esac
}

# 生成 changelog 文件并在内容为空时失败。
# 用法: flow_generate_notes
flow_generate_notes() {
  GITHUB_TOKEN="$FLOW_GITHUB_TOKEN" git cliff \
    --config "$FLOW_ROOT/.cliff.toml" \
    --latest \
    --prepend "$FLOW_NOTES_TMP"
  grep -q '^### ' "$FLOW_NOTES_TMP"
}

# 安装生成的 changelog 文件。
# 用法: flow_install_notes
flow_install_notes() {
  local notes_file

  notes_file="$FLOW_ROOT/$(flow_notes_rel "$FLOW_VERSION")"

  mkdir -p -- "$(dirname -- "$notes_file")"
  chmod 644 "$FLOW_NOTES_TMP"
  mv -- "$FLOW_NOTES_TMP" "$notes_file"
}

# 执行 Tag 任务。
# 用法: flow_action_tag
flow_action_tag() {
  flow_has_origin || flow_die '未配置 origin remote，无法推送 Tag。'

  if [[ -z "$FLOW_LOCAL_REF" ]]; then
    ui_run tag "创建 annotated Tag $FLOW_TAG" -- \
      git tag -a "$FLOW_TAG" -m "Release $FLOW_TAG" \
      || flow_die "Tag 创建失败: $FLOW_TAG"
    FLOW_LOCAL_REF="$FLOW_TAG"
  fi

  ui_run tag "推送 Tag $FLOW_TAG 到 origin" -- \
    git push origin "$FLOW_TAG" \
    || flow_die "Tag 推送失败: $FLOW_TAG（可重跑补推）"

  FLOW_REMOTE_CACHE_TAG="$FLOW_TAG"
  FLOW_REMOTE_CACHE_STATE=0
  FLOW_RELEASE_CACHE_TAG=""
}

# 执行 Changelog 任务。
# 用法: flow_action_changelog
flow_action_changelog() {
  local config="$FLOW_ROOT/.cliff.toml"
  local stats_file

  stats_file="$FLOW_ROOT/$(flow_stats_rel "$FLOW_VERSION")"

  flow_require_command git-cliff node
  [[ -n "$FLOW_BRANCH" ]] || flow_die 'detached HEAD 无法提交 changelog。'
  flow_has_origin || flow_die '未配置 origin remote，无法推送 changelog。'
  [[ -f "$config" ]] || flow_die "找不到 .cliff.toml 配置: $config"

  FLOW_GITHUB_TOKEN=$(flow_github_token)
  FLOW_NOTES_TMP=$(ui_make_temp release-changelog)

  ui_run changelog "生成 $(flow_notes_rel "$FLOW_VERSION")" -- \
    flow_generate_notes \
    || flow_die '生成 changelog 失败，或没有可发布的变更。'

  mkdir -p -- "$(dirname -- "$stats_file")"
  ui_run changelog "生成统计 SVG $(flow_stats_rel "$FLOW_VERSION")" -- \
    node "$FLOW_ROOT/.report-foundry/changelog/changelog-stats.mjs" \
    --config "$config" --latest --output "$stats_file" \
    || flow_die '生成统计 SVG 失败。'

  ui_run changelog "安装 changelog 文件" -- flow_install_notes \
    || flow_die '写入 changelog 文件失败。'
  FLOW_GITHUB_TOKEN=""
}

# 执行 Commit 任务。
# 用法: flow_action_commit
flow_action_commit() {
  local notes_rel stats_rel notes_file stats_file
  local -a changed=()

  [[ -n "$FLOW_BRANCH" ]] || flow_die 'detached HEAD 无法提交版本文件。'
  notes_rel=$(flow_notes_rel "$FLOW_VERSION")
  stats_rel=$(flow_stats_rel "$FLOW_VERSION")
  notes_file="$FLOW_ROOT/$notes_rel"
  stats_file="$FLOW_ROOT/$stats_rel"
  [[ -f "$notes_file" ]] || flow_die "找不到 changelog 文件: $notes_rel"

  changed=("$notes_rel")
  [[ ! -f "$stats_file" ]] || changed+=("$stats_rel")
  git add -- "${changed[@]}"
  if git diff --cached --quiet -- "${changed[@]}"; then
    flow_die "changelog 没有可提交的改动: $notes_rel"
  fi

  ui_run commit "提交 $notes_rel" -- \
    git commit -m "chore(version): 🎉 bump to $FLOW_TAG" \
    || flow_die "版本提交失败（文件已暂存，可重跑）"
}

# 执行 Push 任务。
# 用法: flow_action_push
flow_action_push() {
  [[ -n "$FLOW_BRANCH" ]] || flow_die 'detached HEAD 无法推送分支。'
  flow_has_origin || flow_die '未配置 origin remote，无法推送分支。'

  if ! git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
    ui_run push "首次推送 $FLOW_BRANCH 并设置 upstream" -- \
      git push --set-upstream origin "$FLOW_BRANCH" \
      || flow_die "分支推送失败: $FLOW_BRANCH"
  else
    ui_run push "推送分支 $FLOW_BRANCH" -- \
      git push origin "$FLOW_BRANCH" \
      || flow_die "分支推送失败: $FLOW_BRANCH"
  fi
}

# 执行 Release 任务。
# 用法: flow_action_release
flow_action_release() {
  local notes_file
  local -a release_args=()

  notes_file="$FLOW_ROOT/$(flow_notes_rel "$FLOW_VERSION")"

  flow_require_command gh
  flow_has_origin || flow_die '未配置 origin remote，无法创建 GitHub Release。'
  gh auth status >/dev/null 2>&1 || flow_die 'gh 尚未登录，请先执行 gh auth login。'

  release_args=(release create "$FLOW_TAG" --verify-tag --title "$FLOW_TAG")
  if [[ -f "$notes_file" ]]; then
    release_args+=(--notes-file "$notes_file")
  else
    release_args+=(--generate-notes)
  fi

  ui_run release "创建 GitHub Release $FLOW_TAG" -- \
    gh "${release_args[@]}" \
    || flow_die "GitHub Release 创建失败: $FLOW_TAG（可重跑）"

  FLOW_RELEASE_CACHE_TAG="$FLOW_TAG"
  FLOW_RELEASE_CACHE_STATE=0
}

# 执行指定任务。
# 用法: flow_run_action <任务 id>
flow_run_action() {
  case "$1" in
    tag) flow_action_tag ;;
    changelog) flow_action_changelog ;;
    commit) flow_action_commit ;;
    push) flow_action_push ;;
    release) flow_action_release ;;
  esac
}

# 在非交互模式下只创建本地 Tag。
# 用法: flow_run_noninteractive
flow_run_noninteractive() {
  if [[ -n "$FLOW_LOCAL_REF" ]]; then
    ui_finish "Tag 已存在: $FLOW_TAG；非交互环境不继续。" 'done'
    return 0
  fi

  FLOW_TAG="v$FLOW_VERSION"
  ui_run tag "创建本地 Tag $FLOW_TAG" -- \
    git tag -a "$FLOW_TAG" -m "Release $FLOW_TAG" \
    || flow_die "Tag 创建失败: $FLOW_TAG"
  ui_finish "已创建本地 Tag: $FLOW_TAG；跳过推送、changelog 与 Release。" 'done'
}

# 执行可恢复发布循环。
# 用法: flow_run
flow_run() {
  local attempt=0 next_task confirm_rc

  flow_resolve_version

  if ((FLOW_NONINTERACTIVE)); then
    flow_run_noninteractive
    return
  fi

  while :; do
    attempt=$((attempt + 1))
    ((attempt <= 20)) \
      || flow_die '补全步骤重复执行仍未完成，请检查 Tag、changelog 和 Release 状态。'

    ui_suspend_render
    flow_refresh_tasks
    ui_resume_render

    next_task=$(flow_next_task)
    if [[ "$next_task" == "done" ]]; then
      break
    fi

    UI_CURRENT_STEP="等待执行 · $(flow_action_label "$next_task")"
    ui_touch
    confirm_rc=0
    ui_confirm "$(flow_action_label "$next_task")" || confirm_rc=$?
    case "$confirm_rc" in
      0) ;;
      1)
        task_skip "$next_task" "用户跳过"
        ui_finish "已暂停：$(flow_action_label "$next_task")；下次运行会继续检测。" 'skip'
        return
        ;;
      *)
        task_stop "$next_task" "用户退出"
        ui_finish "已退出发布流程；已完成步骤会保留。" 'skip'
        return
        ;;
    esac

    flow_run_action "$next_task"
  done

  ui_finish "Release $FLOW_TAG 完成 · 用时 $((SECONDS - START_TIME))s" 'done'
}
