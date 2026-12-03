# @module git/branch
# Depends: core/log core/utils
# shellcheck shell=bash

# 判断当前目录是否位于 Git 工作树中。
# 用法: git_is_repo
git_is_repo() {
  require_command git >/dev/null 2>&1 || return 1
  git rev-parse --is-inside-work-tree >/dev/null 2>&1
}

# 输出当前分支名，detached HEAD 时返回失败。
# 用法: git_current_branch
git_current_branch() {
  local branch

  git_is_repo || return 1
  branch=$(git symbolic-ref --quiet --short HEAD 2>/dev/null || true)
  [[ -n "$branch" ]] || return 1
  printf '%s\n' "$branch"
}

# 输出远端默认分支；无法探测时回退到本地 main 或 master。
# 用法: git_default_branch
git_default_branch() {
  local branch

  git_is_repo || return 1
  branch=$(git symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null || true)
  branch="${branch#origin/}"

  if [[ -z "$branch" ]]; then
    for branch in main master; do
      if git show-ref --verify --quiet "refs/heads/$branch"; then
        printf '%s\n' "$branch"
        return 0
      fi
    done
    return 1
  fi

  printf '%s\n' "$branch"
}

# 检查 Git 工作区是否干净，不干净时输出错误。
# 用法: git_require_clean
git_require_clean() {
  local status

  git_is_repo || {
    log_error "当前目录不是 Git 仓库。"
    return 1
  }

  status=$(git status --porcelain 2>/dev/null || true)
  if [[ -n "$status" ]]; then
    log_error "工作区不干净，请先提交或暂存变更。"
    return 1
  fi
  return 0
}

# 判断指定本地分支是否存在。
# 用法: git_branch_exists <分支名>
git_branch_exists() {
  local branch="${1:-}"

  [[ -n "$branch" ]] || return 1
  git_is_repo || return 1
  git show-ref --verify --quiet "refs/heads/$branch"
}

# 推送本地分支到远端，可选择只展示命令。
# 用法: git_push_branch [--dry-run] <分支名> [远端]
git_push_branch() {
  local dry_run=0 branch="" remote="origin"

  if [[ "${1:-}" == "--dry-run" ]]; then
    dry_run=1
    shift
  fi

  branch="${1:-}"
  remote="${2:-origin}"

  [[ -n "$branch" ]] || {
    log_error "git_push_branch 缺少分支名。"
    return 1
  }

  log_info "推送分支 $branch → $remote/$branch"
  if ((dry_run)); then
    run_command --dry-run git push "$remote" "$branch"
  else
    run_command git push "$remote" "$branch"
  fi
}
