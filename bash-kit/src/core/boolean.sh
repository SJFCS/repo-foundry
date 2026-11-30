# @module core/boolean
# Depends: none
# shellcheck shell=bash

BASH_KIT_DRY_RUN="${BASH_KIT_DRY_RUN:-0}"
BASH_KIT_ASSUME_YES="${BASH_KIT_ASSUME_YES:-0}"

# 判断当前系统是否为 macOS。
# 用法: is_macos
is_macos() {
  [[ "$(uname -s 2>/dev/null)" == "Darwin" ]]
}

# 判断当前系统是否为 Linux。
# 用法: is_linux
is_linux() {
  [[ "$(uname -s 2>/dev/null)" == "Linux" ]]
}

# 判断当前用户是否具有 root 权限。
# 用法: is_root
is_root() {
  [[ "$(id -u 2>/dev/null || printf 1)" == "0" ]]
}

# 判断指定文件描述符是否连接终端。
# 用法: is_tty [fd]
is_tty() {
  local fd="${1:-2}"

  [[ "$fd" =~ ^[0-9]+$ ]] || fd=2
  [[ -t "$fd" ]]
}

# 判断命令或内置命令是否可用。
# 用法: is_available_command <命令名>
is_available_command() {
  local name="${1:-}"

  [[ -n "$name" ]] && command -v "$name" >/dev/null 2>&1
}

# 判断值是否表示真值（1/true/yes/on）。
# 用法: is_truthy <值>
is_truthy() {
  case "${1:-0}" in
    1|true|TRUE|yes|YES|on|ON) return 0 ;;
    *) return 1 ;;
  esac
}

# 判断当前是否处于 dry-run 模式。
# 用法: is_dry_run
is_dry_run() {
  is_truthy "${BASH_KIT_DRY_RUN:-0}"
}

# 判断当前是否运行在常见 CI 环境中。
# 用法: is_ci
is_ci() {
  [[ -n "${CI:-}" || -n "${GITHUB_ACTIONS:-}" || -n "${GITLAB_CI:-}" ]]
}
