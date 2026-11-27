#!/usr/bin/env bash
# Resolve changelog template defaults from the repository origin.
# Source this file after ROOT_DIR has been set.

changelog_origin_repo() {
  local url host path
  url=$(git -C "${ROOT_DIR:?ROOT_DIR is required}" remote get-url origin 2>/dev/null) || return 1

  case "$url" in
    git@*:*)
      host=${url#git@}
      host=${host%%:*}
      path=${url#*:}
      url="https://$host/$path"
      ;;
    ssh://git@*/*)
      url=${url#ssh://git@}
      host=${url%%/*}
      path=${url#*/}
      url="https://$host/$path"
      ;;
    git://*/*)
      url=${url#git://}
      url="https://$url"
      ;;
  esac

  url=${url%.git}
  [[ "$url" =~ ^https?://[^/]+/.+/.+$ ]] || return 1
  printf '%s\n' "$url"
}

changelog_export_repo() {
  if [[ -z "${CHANGELOG_REPO:-}" ]]; then
    local repo
    if repo=$(changelog_origin_repo); then
      CHANGELOG_REPO="$repo"
    fi
  fi
  if [[ -n "${CHANGELOG_REPO:-}" ]]; then
    export CHANGELOG_REPO
  fi
}
