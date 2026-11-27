#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 脚本: cliff-preview-default-template.sh
# 版本: 1.0.0
# 日期: 2026-11-27
# 维护: SongJinfeng <song.jinfeng@outlook.com>
#
# 用法:
#   ./tool/cliff-preview-default-template.sh
#
# 说明:
#   用 fzf 预览 git-cliff 各内置模板生成的 CHANGELOG。
#   选择 current 时，渲染项目根目录下现有的 cliff.toml。
#
# 依赖: git fzf bat git-cliff
# ---------------------------------------------------------------------------
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
export ROOT_DIR

# shellcheck source=tool/changelog-env.sh
source "$ROOT_DIR/tool/changelog-env.sh"
changelog_export_repo

# 检查命令是否存在，缺失时一次性列出后返回非零。
require_command() {
  local missing=() cmd
  for cmd in "$@"; do
    command -v "$cmd" >/dev/null 2>&1 || missing+=("$cmd")
  done
  if ((${#missing[@]})); then
    printf '缺少命令: %s\n' "${missing[*]}" >&2
    return 1
  fi
}

require_command git fzf bat git-cliff

# 单引号内的 {} 由 fzf 替换，$ROOT_DIR 由预览子进程展开。
# shellcheck disable=SC2016
printf "%s\n" current default detailed minimal cocogitto keepachangelog scoped |
  fzf --preview '
    if [ {} = current ]; then
      config="$ROOT_DIR/cliff.toml"
    else
      dir=$(mktemp -d)
      trap "rm -rf \"$dir\"" EXIT
      (cd "$dir" && if [ {} = default ]; then git cliff --init; else git cliff --init {}; fi) >/dev/null 2>&1
      config="$dir/cliff.toml"
    fi
    git -C "$ROOT_DIR" cliff --config "$config" |
      bat -l md --color=always --style=plain
  ' --preview-window=right:70%:wrap
