#!/usr/bin/env bash
# Resolve changelog template defaults and contributor metadata.
# Source this file after ROOT_DIR has been set.

changelog_config_value() {
  local key="$1"
  local config="${CHANGELOG_CONFIG:-${ROOT_DIR:?ROOT_DIR is required}/cliff.toml}"
  [[ -f "$config" ]] || return 0

  awk -v key="$key" '
    function trim(value) {
      sub(/^[ \t]+/, "", value)
      sub(/[ \t]+$/, "", value)
      return value
    }
    function quoted_value(value, quote,    out, char, index_) {
      out = ""
      value = substr(value, 2)
      for (index_ = 1; index_ <= length(value); index_++) {
        char = substr(value, index_, 1)
        if (quote == "\"" && char == "\\") {
          index_++
          out = out substr(value, index_, 1)
          continue
        }
        if (char == quote) {
          break
        }
        out = out char
      }
      return out
    }
    /^[ \t]*\[/ {
      section = $0
      sub(/^[ \t]+/, "", section)
      sub(/[ \t]+$/, "", section)
      in_customize = section == "[customize]"
      next
    }
    in_customize && $0 ~ "^[ \t]*" key "[ \t]*=" {
      value = $0
      sub("^[ \t]*" key "[ \t]*=[ \t]*", "", value)
      value = trim(value)
      if (substr(value, 1, 1) == "\"" || substr(value, 1, 1) == "\047") {
        print quoted_value(value, substr(value, 1, 1))
      } else {
        sub(/[ \t]+#.*$/, "", value)
        print trim(value)
      }
      exit
    }
  ' "$config"
}

changelog_config_bool() {
  local key="$1"
  local default="$2"
  local value
  value=$(changelog_config_value "$key")
  [[ -n "$value" ]] || value="$default"
  case "$(printf '%s' "$value" | tr '[:upper:]' '[:lower:]')" in
    true|1|yes|on) printf '1\n' ;;
    false|0|no|off) printf '0\n' ;;
    *) printf '%s\n' "$default" ;;
  esac
}

changelog_normalize_repo_url() {
  local url="$1"
  local host path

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
    http://*|https://*) ;;
    */*)
      url="https://github.com/$url"
      ;;
    *)
      return 1
      ;;
  esac

  url=${url%/}
  url=${url%.git}
  url=${url%/}
  [[ "$url" =~ ^https?://[^/]+/.+/.+$ ]] || return 1
  printf '%s\n' "$url"
}

changelog_origin_repo() {
  local url
  url=$(git -C "${ROOT_DIR:?ROOT_DIR is required}" remote get-url origin 2>/dev/null) || return 1
  changelog_normalize_repo_url "$url"
}

changelog_export_repo() {
  local repository candidate

  if [[ -z "${CHANGELOG_REPO:-}" ]]; then
    repository=${CHANGELOG_REPOSITORY:-$(changelog_config_value repository)}
    case "$(printf '%s' "$repository" | tr '[:upper:]' '[:lower:]')" in
      ''|remote|local|origin|auto)
        if candidate=$(changelog_origin_repo); then
          CHANGELOG_REPO="$candidate"
        fi
        ;;
      *)
        if ! candidate=$(changelog_normalize_repo_url "$repository"); then
          printf '错误: [customize] repository 不是有效的仓库地址: %s\n' "$repository" >&2
          return 1
        fi
        CHANGELOG_REPO="$candidate"
        ;;
    esac
  else
    if ! candidate=$(changelog_normalize_repo_url "$CHANGELOG_REPO"); then
      printf '错误: CHANGELOG_REPO 不是有效的仓库地址: %s\n' "$CHANGELOG_REPO" >&2
      return 1
    fi
    CHANGELOG_REPO="$candidate"
  fi

  if [[ -n "${CHANGELOG_REPO:-}" ]]; then
    export CHANGELOG_REPO
  fi
}

changelog_github_repository() {
  local repo="${CHANGELOG_REPO:-}"
  local scheme host owner path

  [[ -n "$repo" ]] || return 1
  [[ "$repo" =~ ^(https?)://([^/]+)/([^/]+)/([^/]+)$ ]] || return 1
  scheme=${BASH_REMATCH[1]}
  host=${BASH_REMATCH[2]}
  owner=${BASH_REMATCH[3]}
  path=${BASH_REMATCH[4]}
  path=${path%.git}

  if [[ "$host" != "github.com" && "${GH_HOST:-}" != "$host" ]]; then
    return 1
  fi

  CHANGELOG_GITHUB_OWNER="$owner"
  CHANGELOG_GITHUB_REPO="$path"
  CHANGELOG_WEB_BASE="$scheme://$host"
  export CHANGELOG_GITHUB_OWNER CHANGELOG_GITHUB_REPO CHANGELOG_WEB_BASE
}

changelog_contributors_enabled() {
  local value="${CHANGELOG_CONTRIBUTORS:-}"
  [[ -n "$value" ]] || value=$(changelog_config_bool github_contributors true)
  case "$(printf '%s' "$value" | tr '[:upper:]' '[:lower:]')" in
    true|1|yes|on) return 0 ;;
    *) return 1 ;;
  esac
}

changelog_contributors_update_enabled() {
  local value="${CHANGELOG_CONTRIBUTORS_UPDATE:-}"
  [[ -n "$value" ]] || value=$(changelog_config_bool contributors_update true)
  case "$(printf '%s' "$value" | tr '[:upper:]' '[:lower:]')" in
    true|1|yes|on) return 0 ;;
    *) return 1 ;;
  esac
}

changelog_contributors_offline() {
  case "$(printf '%s' "${CHANGELOG_CONTRIBUTORS_OFFLINE:-}" | tr '[:upper:]' '[:lower:]')" in
    true|1|yes|on) return 0 ;;
    *) return 1 ;;
  esac
}

changelog_contributors_cache_path() {
  local configured="${CHANGELOG_CONTRIBUTORS_FILE:-}"
  [[ -n "$configured" ]] || configured=$(changelog_config_value contributors_file)
  configured=${configured:-contributors.list}

  case "$configured" in
    /*) CHANGELOG_CONTRIBUTORS_CACHE="$configured" ;;
    *) CHANGELOG_CONTRIBUTORS_CACHE="$ROOT_DIR/$configured" ;;
  esac

  case "$CHANGELOG_CONTRIBUTORS_CACHE" in
    "$ROOT_DIR"/*) CHANGELOG_CONTRIBUTORS_REL=${CHANGELOG_CONTRIBUTORS_CACHE#"$ROOT_DIR"/} ;;
    *) CHANGELOG_CONTRIBUTORS_REL="" ;;
  esac
  export CHANGELOG_CONTRIBUTORS_CACHE CHANGELOG_CONTRIBUTORS_REL
}

changelog_contributors_known() {
  local cache="$1"
  local email="$2"
  [[ -f "$cache" ]] || return 1

  awk -F '\t' -v email="$email" '
    /^[ \t]*#/ || /^[ \t]*$/ { next }
    tolower($1) == tolower(email) { found = 1; exit }
    END { exit found ? 0 : 1 }
  ' "$cache"
}

changelog_contributors_displayed() {
  local file="$1"
  local key="$2"
  [[ -f "$file" ]] || return 1

  awk -v key="$key" '
    tolower($0) == tolower(key) { found = 1; exit }
    END { exit found ? 0 : 1 }
  ' "$file"
}

changelog_contributors_lookup_login() {
  local sha="$1"
  local login error_file status
  error_file=$(mktemp "${TMPDIR:-/tmp}/cliff-gh-error.XXXXXX")

  # gh api 会继承当前进程的 GITHUB_TOKEN；未设置时才使用 gh 的登录状态。
  # 成功时只取第一行，避免接口返回额外空白影响 Markdown。
  if login=$(gh api \
    "repos/$CHANGELOG_GITHUB_OWNER/$CHANGELOG_GITHUB_REPO/commits/$sha" \
    --jq '.author.login // empty' 2>"$error_file"); then
    rm -f "$error_file"
    login=${login%%$'\n'*}
    printf '%s\n' "$login"
    return 0
  else
    status=$?
  fi

  if grep -qiE 'HTTP 404|not found' "$error_file" 2>/dev/null; then
    rm -f "$error_file"
    return 2
  fi

  # 401/403、限流或网络错误统一返回非零，由调用方切换到本地作者姓名；
  # 此类失败不会写回 contributors.list，避免把“没查到”误记成永久结果。
  rm -f "$error_file"
  return "$status"
}

changelog_contributors_prepare() {
  CHANGELOG_CONTRIBUTORS_PENDING=""
  CHANGELOG_NEW_CONTRIBUTORS=""
  CHANGELOG_CONTRIBUTORS_API_FAILED=0
  export CHANGELOG_CONTRIBUTORS_PENDING CHANGELOG_NEW_CONTRIBUTORS CHANGELOG_CONTRIBUTORS_API_FAILED

  changelog_contributors_enabled || return 0

  local cache
  local authors pending markdown keys
  local email name sha login display_name display_key status cacheable
  local api_available=1 api_checked=0
  changelog_contributors_cache_path
  cache=$CHANGELOG_CONTRIBUTORS_CACHE

  authors=$(mktemp "${TMPDIR:-/tmp}/cliff-authors.XXXXXX")
  pending=$(mktemp "${TMPDIR:-/tmp}/cliff-contributors.XXXXXX")
  markdown=$(mktemp "${TMPDIR:-/tmp}/cliff-contributors-md.XXXXXX")
  keys=$(mktemp "${TMPDIR:-/tmp}/cliff-contributors-keys.XXXXXX")
  CHANGELOG_CONTRIBUTORS_PENDING="$pending"
  export CHANGELOG_CONTRIBUTORS_PENDING

  if changelog_contributors_offline; then
    api_available=0
    CHANGELOG_CONTRIBUTORS_API_FAILED=1
    printf '提示: 离线模式，贡献者将使用提交作者姓名，本次不写回名单。\n' >&2
  fi

  # 这里只读取 Git 本地历史，不访问网络。参数可以是 tag..HEAD、单个
  # revision 或 HEAD；git log 失败时跳过贡献者段，不让整个 changelog 失败。
  if ! git -C "$ROOT_DIR" log --reverse --format='%H%x09%ae%x09%an' "$@" >"$authors" 2>/dev/null; then
    printf '警告: 无法读取提交作者，已跳过新贡献者列表。\n' >&2
    rm -f "$authors" "$pending" "$markdown" "$keys"
    return 0
  fi

  awk -F '\t' '
    NF >= 2 {
      email = $2
      name = $3
      gsub(/[\t\r\n]/, " ", name)
      if (email == "") next
      key = tolower(email)
      if (seen[key]++) next
      print $1 "\t" email "\t" name
    }
  ' "$authors" >"$authors.unique"
  mv "$authors.unique" "$authors"

  while IFS=$'\t' read -r sha email name; do
    [[ -n "$sha" && -n "$email" ]] || continue
    changelog_contributors_known "$cache" "$email" && continue

    login=""
    cacheable=1
    if ((api_available)); then
      if ((!api_checked)); then
        api_checked=1
        # owner/repo 来自 [customize] repository、CHANGELOG_REPO 或 origin；
        # 只有 GitHub 仓库才能使用下面的 GitHub API。
        if ! changelog_github_repository; then
          api_available=0
          CHANGELOG_CONTRIBUTORS_API_FAILED=1
          printf '警告: 无法从仓库地址解析 GitHub owner/repo，贡献者将使用提交姓名。\n' >&2
        elif ! command -v gh >/dev/null 2>&1; then
          api_available=0
          CHANGELOG_CONTRIBUTORS_API_FAILED=1
          printf '警告: 未安装 gh，贡献者将使用提交姓名；安装并登录 gh 后可查询 GitHub 用户名。\n' >&2
        fi
      fi
      if ((api_available)); then
        # 成功返回 username；2 表示该 SHA 在 GitHub 上不存在（例如尚未推送），
        # 其他非零值按 API 整体不可用处理，避免逐条重复打印网络错误。
        if login=$(changelog_contributors_lookup_login "$sha"); then
          :
        else
          status=$?
          if ((status == 2)); then
            login=""
            cacheable=0
            printf '提示: 未在 GitHub 找到提交 %s，作者 %s 将显示提交姓名。\n' \
              "${sha:0:7}" "${name:-$email}" >&2
          else
            api_available=0
            CHANGELOG_CONTRIBUTORS_API_FAILED=1
            printf '警告: GitHub API 查询失败，贡献者将使用提交姓名；请检查 gh auth login 或 GITHUB_TOKEN。\n' >&2
          fi
        fi
      fi
    fi

    email=$(printf '%s' "$email" | tr '\t\r\n' '   ')
    name=$(printf '%s' "$name" | tr '\t\r\n' '   ')
    login=$(printf '%s' "$login" | tr -d '\t\r\n')
    if ((cacheable)); then
      printf '%s\t%s\t%s\n' "$email" "$name" "$login" >>"$pending"
    fi

    display_name=${name:-$email}
    display_key=${login:-$display_name}
    [[ -n "$display_key" ]] || continue
    changelog_contributors_displayed "$keys" "$display_key" && continue
    printf '%s\n' "$display_key" >>"$keys"

    if [[ -n "$login" ]]; then
      # 账号存在时优先展示账号；括号内保留本地 Git 姓名，方便排查邮箱映射。
      if [[ -n "$name" ]]; then
        printf -- '- [@%s](%s/%s) (%s)\n' "$login" "$CHANGELOG_WEB_BASE" "$login" "$name" >>"$markdown"
      else
        printf -- '- [@%s](%s/%s)\n' "$login" "$CHANGELOG_WEB_BASE" "$login" >>"$markdown"
      fi
    else
      printf -- '- %s\n' "$display_name" >>"$markdown"
    fi
  done <"$authors"

  rm -f "$authors" "$keys"
  if [[ -s "$markdown" ]]; then
    CHANGELOG_NEW_CONTRIBUTORS=$(cat "$markdown")
    export CHANGELOG_NEW_CONTRIBUTORS
  fi
  rm -f "$markdown"
}

changelog_contributors_save() {
  changelog_contributors_enabled || return 0
  changelog_contributors_update_enabled || return 0
  [[ -n "${CHANGELOG_CONTRIBUTORS_PENDING:-}" && -s "$CHANGELOG_CONTRIBUTORS_PENDING" ]] || return 0
  if [[ "${CHANGELOG_CONTRIBUTORS_API_FAILED:-0}" == 1 ]]; then
    printf '提示: GitHub API 不可用，本次未写回贡献者名单，下次运行会重试。\n' >&2
    return 0
  fi

  local cache tmp data
  changelog_contributors_cache_path
  cache=$CHANGELOG_CONTRIBUTORS_CACHE
  mkdir -p "$(dirname "$cache")"
  tmp=$(mktemp "${cache}.XXXXXX")
  data=$(mktemp "${TMPDIR:-/tmp}/cliff-contributors-merge.XXXXXX")

  if [[ -f "$cache" ]]; then
    awk -F '\t' '
      /^[ \t]*#/ || /^[ \t]*$/ { next }
      {
        key = tolower($1)
        if (!(key in seen)) {
          seen[key] = 1
          print
        }
      }
    ' "$cache" >"$data"
  fi

  awk -F '\t' '
    /^[ \t]*#/ || /^[ \t]*$/ { next }
    {
      key = tolower($1)
      if (!(key in seen)) {
        seen[key] = 1
        print
      }
    }
  ' "$CHANGELOG_CONTRIBUTORS_PENDING" >>"$data"

  {
    printf '# Changelog contributors cache.\n'
    printf '# Format: email<TAB>name<TAB>GitHub username\n'
    printf '# Updated automatically by tool/changelog-contributors.sh.\n'
    cat "$data"
  } >"$tmp"

  chmod 644 "$tmp"
  mv "$tmp" "$cache"
  rm -f "$data"
  CHANGELOG_CONTRIBUTORS_CHANGED=1
  export CHANGELOG_CONTRIBUTORS_CHANGED
}

changelog_contributors_cleanup() {
  if [[ -n "${CHANGELOG_CONTRIBUTORS_PENDING:-}" ]]; then
    rm -f "$CHANGELOG_CONTRIBUTORS_PENDING"
  fi
}
