#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 脚本: changelog-contributors.sh
# 版本: 1.0.0
# 日期: 2026-11-28
#
# 用法:
#   ./tool/changelog-contributors.sh [选项] [版本范围]
#
# 说明:
#   生成 changelog footer 使用的 New Contributors Markdown。
#   默认范围是最新 tag 到 HEAD；仓库没有 tag 时使用全部历史。
#   能解析到 GitHub 用户时显示 @username，查不到时显示提交作者姓名。
#   默认只输出，不修改 contributors.list；加 --write 才写回。
#
# 依赖:
#   git
#   gh（可选；未安装、未登录或 API 不可用时自动回退到提交作者姓名）
# ---------------------------------------------------------------------------
set -euo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
CONFIG="$ROOT_DIR/cliff.toml"

die() {
  printf '错误: %s\n' "$*" >&2
  exit 1
}

usage() {
  cat <<'EOF'
用法:
  ./tool/changelog-contributors.sh [选项] [版本范围]

生成 changelog footer 使用的 New Contributors Markdown。
默认范围是最新 tag 到 HEAD；仓库没有 tag 时使用全部历史。
能解析到 GitHub 用户时显示 @username，查不到时显示提交作者姓名。

选项:
  -r, --range <范围>  Git 版本范围，例如 v1.0.0..HEAD
  -a, --all           使用全部历史（HEAD）
  -w, --write         把本次新贡献者写回 contributors.list
      --offline       不调用 GitHub API，全部显示提交作者姓名
  -h, --help          显示帮助

示例:
  ./tool/changelog-contributors.sh
  ./tool/changelog-contributors.sh --range v0.3.1..HEAD
  ./tool/changelog-contributors.sh --write
  CHANGELOG_NEW_CONTRIBUTORS="$(./tool/changelog-contributors.sh)" \
    git cliff --config ./cliff.toml
EOF
}

[[ -f "$CONFIG" ]] || die "找不到 cliff.toml 配置: $CONFIG"

# shellcheck source=tool/changelog-env.sh
source "$ROOT_DIR/tool/changelog-env.sh"
changelog_export_repo || exit 1

range=""
range_set=0
write_cache=0
offline=0

while (($#)); do
  case "$1" in
    -h|--help)
      usage
      exit 0
      ;;
    -r|--range)
      (($# >= 2)) || die '--range 需要参数'
      range="$2"
      range_set=1
      shift
      ;;
    -a|--all)
      range="HEAD"
      range_set=1
      ;;
    -w|--write)
      write_cache=1
      ;;
    --offline)
      offline=1
      ;;
    -*)
      die "未知选项: $1（使用 --help 查看用法）"
      ;;
    *)
      ((range_set == 0)) || die "只能指定一个版本范围: $range"
      range="$1"
      range_set=1
      ;;
  esac
  shift
done

((write_cache == 0 || offline == 0)) ||
  die '--offline 不会写回名单，不能和 --write 同时使用。'

if ((offline)); then
  export CHANGELOG_CONTRIBUTORS_OFFLINE=1
fi

if ! changelog_contributors_enabled; then
  printf '提示: 新贡献者功能已关闭（CHANGELOG_CONTRIBUTORS 或 [customize] github_contributors）。\n' >&2
  exit 0
fi

if [[ -z "$range" ]]; then
  latest_tag=$(git -C "$ROOT_DIR" tag --merged HEAD --list --sort=-version:refname | sed -n '1p')
  if [[ -n "$latest_tag" ]]; then
    range="$latest_tag..HEAD"
  else
    range="HEAD"
  fi
fi

git -C "$ROOT_DIR" rev-list -n 1 "$range" >/dev/null 2>&1 ||
  die "无效的 Git 版本范围: $range"

if ((write_cache)); then
  export CHANGELOG_CONTRIBUTORS_UPDATE=1
fi

trap 'changelog_contributors_cleanup' EXIT

changelog_contributors_prepare "$range"

if [[ -n "${CHANGELOG_NEW_CONTRIBUTORS:-}" ]]; then
  printf '%s\n' "$CHANGELOG_NEW_CONTRIBUTORS"
else
  printf '提示: %s 范围内没有新的贡献者。\n' "$range" >&2
fi

if ((write_cache)); then
  changelog_contributors_save
  if [[ "${CHANGELOG_CONTRIBUTORS_CHANGED:-0}" == 1 ]]; then
    printf '已写回贡献者名单: %s\n' \
      "${CHANGELOG_CONTRIBUTORS_REL:-${CHANGELOG_CONTRIBUTORS_CACHE:-}}" >&2
  elif [[ "${CHANGELOG_CONTRIBUTORS_API_FAILED:-0}" != 1 ]]; then
    printf '贡献者名单没有变化。\n' >&2
  fi
fi
