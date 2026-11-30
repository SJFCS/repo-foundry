# @module core/platform
# Depends: none
# shellcheck shell=bash

# 输出当前操作系统名称。
# 用法: platform_os
platform_os() {
  uname -s 2>/dev/null || printf 'unknown\n'
}

# 输出当前 Bash 的主次版本号。
# 用法: platform_bash_version
platform_bash_version() {
  local major="${BASH_VERSINFO[0]:-0}" minor="${BASH_VERSINFO[1]:-0}"

  printf '%s.%s\n' "$major" "$minor"
}

# 输出当前主机的 CPU 核心数。
# 用法: platform_cpu_count
platform_cpu_count() {
  getconf _NPROCESSORS_ONLN 2>/dev/null ||
    sysctl -n hw.ncpu 2>/dev/null ||
    printf '1\n'
}
