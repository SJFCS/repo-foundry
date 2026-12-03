# @module git/tag
# Depends: core/log core/utils git/branch
# shellcheck shell=bash

# 输出当前提交可到达的最新 Tag。
# 用法: git_latest_tag
git_latest_tag() {
  git_is_repo 2>/dev/null || return 1
  git describe --tags --abbrev=0 2>/dev/null
}

# 判断指定 Tag 是否存在。
# 用法: git_tag_exists <Tag>
git_tag_exists() {
  local tag="${1:-}"

  [[ -n "$tag" ]] || return 1
  git_is_repo || return 1
  git show-ref --verify --quiet "refs/tags/$tag"
}

# 创建 annotated Tag，可选择只展示命令。
# 用法: git_create_tag [--dry-run] <Tag> [说明]
git_create_tag() {
  local dry_run=0 tag="" message=""

  if [[ "${1:-}" == "--dry-run" ]]; then
    dry_run=1
    shift
  fi

  tag="${1:-}"
  message="${2:-Release ${1:-}}"

  [[ -n "$tag" ]] || {
    log_error "git_create_tag 缺少 tag 名。"
    return 1
  }

  if git_tag_exists "$tag"; then
    log_error "Tag 已存在: $tag"
    return 1
  fi

  log_info "创建 annotated Tag: $tag"
  if ((dry_run)); then
    run_command --dry-run git tag -a "$tag" -m "$message"
  else
    run_command git tag -a "$tag" -m "$message"
  fi
}

# 推送指定 Tag 到远端，可选择只展示命令。
# 用法: git_push_tag [--dry-run] <Tag> [远端]
git_push_tag() {
  local dry_run=0 tag="" remote="origin"

  if [[ "${1:-}" == "--dry-run" ]]; then
    dry_run=1
    shift
  fi

  tag="${1:-}"
  remote="${2:-origin}"

  [[ -n "$tag" ]] || {
    log_error "git_push_tag 缺少 tag 名。"
    return 1
  }

  log_info "推送 Tag $tag → $remote"
  if ((dry_run)); then
    run_command --dry-run git push "$remote" "$tag"
  else
    run_command git push "$remote" "$tag"
  fi
}
