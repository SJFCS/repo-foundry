#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# bash-kit 列表选择器示例
#
# 用法:
#   ./scripts/picker-demo.sh
#   ./build.sh scripts/picker-demo.sh
#
# @BuildOutput dist/picker-demo.sh
# ---------------------------------------------------------------------------

set -euo pipefail

# @source-only-start
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BASH_KIT_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
# shellcheck disable=SC1091
source "$BASH_KIT_ROOT/src/index.sh"
# @source-only-end

usage() {
  cat <<'EOF'
用法: picker-demo.sh [选项]

  -h, --help   显示帮助

操作:
  ↑ / ↓        移动
  输入          模糊筛选
  Enter        确认
  Esc          取消
  Space / Tab  多选模式下切换选中并下移
  Ctrl-A       多选模式下全选当前筛选结果
  Ctrl-D       多选模式下清空选择
EOF
}

case "${1:-}" in
  -h|--help)
    usage
    exit 0
    ;;
  "") ;;
  *)
    printf '未知参数: %s\n' "$1" >&2
    usage >&2
    exit 2
    ;;
esac

environments=(
  "Production 生产环境"
  "Staging 预发布环境"
  "Development 开发环境"
  "Preview 临时预览"
)

services=(
  "api 接口服务"
  "worker 后台任务"
  "scheduler 定时调度"
  "web 前端站点"
  "docs 文档站点"
)

log_step "单选示例"
if list_select --title "选择部署环境" -- "${environments[@]}"; then
  :
else
  case "$?" in
    1)
      log_warn "已取消"
      exit 0
      ;;
    *)
      exit 2
      ;;
  esac
fi
log_success "BASH_KIT_SELECTION=$BASH_KIT_SELECTION"

log_step "多选示例"
if list_select --multi --title "选择发布组件" -- "${services[@]}"; then
  :
else
  case "$?" in
    1)
      log_warn "已取消"
      exit 0
      ;;
    *)
      exit 2
      ;;
  esac
fi

log_success "已选择 ${#BASH_KIT_SELECTIONS[@]} 项"
for item in "${BASH_KIT_SELECTIONS[@]}"; do
  printf '  - %s\n' "$item"
done
