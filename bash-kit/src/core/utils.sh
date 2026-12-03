# @module core/utils
# Depends: core/boolean core/log
# shellcheck shell=bash

# 检查全部命令是否存在，缺失时列出,然后以 127 退出。
# 用法: require_command <命令...>
require_command() {
  local missing=() cmd
  for cmd in "$@"; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
  done
  if ((${#missing[@]})); then
    die 127 "缺少命令: ${missing[*]}" >&2
  fi
}

# 执行命令；传入 --dry-run 时只打印命令文本。
# 用法: run_command [--dry-run] <命令...>
run_command() {
  local command_text="" dry_run=0

  if [[ "${1:-}" == "--dry-run" ]]; then
    dry_run=1
    shift
  fi

  if (($# == 0)); then
    printf 'run_command 缺少命令\n' >&2
    return 2
  fi

  command_text_to command_text "$@"
  if ((dry_run)); then
    printf '[dry-run] %s\n' "$command_text" >&2
    return 0
  fi

  "$@"
}

# 去除文本首尾空白并输出结果。
# 用法: trim <文本>
trim() {
  local value="${1:-}"

  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  printf '%s' "$value"
}

# 用指定分隔符拼接参数并输出结果。
# 用法: join <分隔符> <文本...>
join() {
  local separator="${1:- }" output="" item
  shift || true

  for item in "$@"; do
    if [[ -n "$output" ]]; then
      output+="$separator"
    fi
    output+="$item"
  done

  printf '%s' "$output"
}

# 将参数引用为可复制粘贴的文本，并写入目标变量。
# 用法: quote_to <目标变量> <文本>
quote_to() {
  local __utils_target="$1" __utils_value="${2:-}"

  if [[ -z "$__utils_value" ]]; then
    printf -v "$__utils_target" "''"
  elif [[ "$__utils_value" =~ ^[A-Za-z0-9_./:=@%+,-]+$ ]]; then
    printf -v "$__utils_target" '%s' "$__utils_value"
  else
    printf -v "$__utils_target" '%q' "$__utils_value"
  fi
}

# 将参数引用为可复制粘贴的文本并输出。
# 用法: quote <文本>
quote() {
  local result=""

  quote_to result "${1:-}"
  printf '%s' "$result"
}

# 将参数列表格式化为命令文本，并写入目标变量。
# 用法: command_text_to <目标变量> <参数...>
command_text_to() {
  local __utils_target="$1" __utils_output="" __utils_value __utils_quoted
  shift || true

  for __utils_value in "$@"; do
    quote_to __utils_quoted "$__utils_value"
    [[ -n "$__utils_output" ]] && __utils_output+=" "
    __utils_output+="$__utils_quoted"
  done

  printf -v "$__utils_target" '%s' "$__utils_output"
}

# 将参数列表格式化为命令文本并输出。
# 用法: command_text <参数...>
command_text() {
  local result=""

  command_text_to result "$@"
  printf '%s' "$result"
}

# 创建跨 macOS/Linux 的临时目录并输出路径。
# 用法: mktemp_dir [名称前缀]
mktemp_dir() {
  local name="${1:-bash-kit}" root

  root="${TMPDIR:-/tmp}"
  root="${root%/}"
  mktemp -d "$root/$name.XXXXXX"
}

# 输出规范化后的系统临时目录路径。
# 用法: temp_dir
temp_dir() {
  local root="${TMPDIR:-/tmp}"

  printf '%s\n' "${root%/}"
}

# 以 root 身份执行命令；非 root 时通过 sudo 执行。
# 用法: as_sudo <命令...>
as_sudo() {
  if is_root; then
    "$@"
    return
  fi

  is_available_command sudo || {
    printf '需要 root 权限，但系统没有 sudo。\n' >&2
    return 1
  }

  sudo -- "$@"
}

# 用 sudo 重新执行当前脚本并透传参数，已是 root 时直接返回。
# 用法: as_root [参数...]
as_root() {
  if is_root; then
    return 0
  fi

  is_available_command sudo || {
    printf '需要 root 权限，但系统没有 sudo。\n' >&2
    return 1
  }

  exec sudo -- "$0" "$@"
}
