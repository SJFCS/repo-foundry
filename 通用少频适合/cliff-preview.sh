#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 脚本: cliff-preview.sh
# 版本: 1.0.2
# 日期: 2026-11-27
# 维护: SongJinfeng <song.jinfeng@outlook.com>
#
# 用法:
#   ./tool/cliff-preview.sh
#
# 说明:
#   用 fzf 预览 git-cliff 各内置模板生成的 CHANGELOG。
#   选择 current 时，渲染项目根目录下现有的 cliff.toml。
#
# 依赖: git fzf bat git-cliff
# ---------------------------------------------------------------------------

# 模板	                        输出风格	                          主要用途
# azure-devops-keepachangelog	  Azure DevOps + Keep a Changelog	    Azure DevOps 发布
# cocogitto	                    Cocogitto 风格	                    类似 Cocogitto 的更新日志
# detailed	                    详细提交列表	                      Commit 链接、审计
# github	                      GitHub Release	                    PR、作者、首次贡献者
# github-keepachangelog	        GitHub + 标准分类	                  GitHub 项目
# gitlab	                      GitLab Release	                    MR、贡献者
# gitlab-keepachangelog	        GitLab + 标准分类	                  GitLab 项目
# keepachangelog	              Keep a Changelog	                  标准更新日志
# minimal	                      极简	                              简洁发布说明
# scoped	                      Scope 分组	                        按模块划分
# scopesorted	                  Scope 排序	                        模块分组并排序
# statistics	                  统计信息	                          提交及发布统计
# unconventional	              非规范提交	                        历史提交不规范的项目

set -euo pipefail

if ROOT_DIR=$(git rev-parse --show-toplevel 2>/dev/null); then
  :
else
  ROOT_DIR=$(pwd -P)
fi

export ROOT_DIR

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
{
  printf '%s\n' current
  git cliff --list-templates
}| fzf --preview '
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
  ' --preview-window=right:85%:wrap
