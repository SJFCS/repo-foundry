#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# 机器信息报告
#
# 用法:
#   ./scripts/mreport/machine_report.sh
#   REPORT_MOCK_ENABLED=1 ./scripts/mreport/machine_report.sh
#
# 构建:
#   ./build.sh scripts/mreport/machine_report.sh
#
# @BuildOutput dist/machine_report.sh
# ---------------------------------------------------------------------------
# shellcheck disable=SC2034,SC1091

set -u

# @source-only-start
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BASH_KIT_ROOT=$(cd "$SCRIPT_DIR/../.." && pwd)
# shellcheck disable=SC1091
source "$BASH_KIT_ROOT/src/index.sh"
# shellcheck disable=SC1091
source "$SCRIPT_DIR/core/bootstrap.sh"
source "$SCRIPT_DIR/core/layout.sh"
source "$SCRIPT_DIR/core/api.sh"
source "$SCRIPT_DIR/core/render.sh"
source "$SCRIPT_DIR/core/mock.sh"
source "$SCRIPT_DIR/core/collect.sh"
source "$SCRIPT_DIR/handlers/cover.sh"
source "$SCRIPT_DIR/handlers/identity.sh"
source "$SCRIPT_DIR/handlers/network.sh"
source "$SCRIPT_DIR/handlers/compute.sh"
source "$SCRIPT_DIR/handlers/gpu.sh"
source "$SCRIPT_DIR/handlers/memory.sh"
source "$SCRIPT_DIR/handlers/disk.sh"
# @source-only-end

# 清空上一次报告的字段、封面、页脚和延迟回填状态。
# 用法: _machine_report_reset_state
_machine_report_reset_state() {
  UI_TABLE_LABELS=()
  UI_TABLE_VALUES=()
  UI_TABLE_BREAKS=()
  MR_COVER_LINES=()
  MR_FOOTER_LINES=()
  GPU_RECORDS=()
  GPU_MEM_ROWS=()
  GPU_UTIL_ROWS=()
  GPU_IDENTITY_LINES=()
  DISK_DEVICE_ROWS=()
  DISK_SPACE_ROWS=()
  DISK_MOUNTS=()
  DISK_PCTS=()
  DISK_HEALTH=()
  DISK_WEAR=()
  DISK_ERR_LABELS=()
  DISK_ERR_COUNTS=()
  DISK_CELL_WIDTHS=()
  DISK_BAR_ROWS=()
  DISK_BAR_PCTS=()
}

# 初始化配置、终端能力、平台信息与共享运行时状态。
# 用法: _machine_report_init
_machine_report_init() {
  _machine_report_reset_state
  system_platform_init
  _report_config_init || return $?
  PLATFORM_NTP_ENABLED=$REPORT_NTP_ENABLED
  PLATFORM_NTP_TIMEOUT=$REPORT_NTP_TIMEOUT
  PLATFORM_DARWIN_RAW=''
  PLATFORM_LOGIN_WHO_LOADED=''
  _report_init_colors
  ui_display_init
  _profile_start
}

# 采集、排版、测量、回填并渲染完整机器报告。
# 用法: machine_report_run
machine_report_run() {
  _machine_report_init || return $?

  collect_shared_scalars
  collect_platform_session

  handler_cover
  handler_identity
  handler_network
  handler_compute
  handler_gpu
  handler_memory
  handler_disk

  _profile_begin 'layout measure'
  measure_fields
  measure_cover_lines
  handler_gpu_measure
  _profile_end

  _profile_begin 'format values'
  handler_compute_fill
  handler_gpu_fill
  handler_memory_fill
  handler_disk_fill
  _profile_end

  _profile_begin 'render'
  render_report
  _profile_end
  _profile_total
}

usage() {
  cat <<'EOF'
用法: machine_report.sh [选项]

  -h, --help   显示帮助

常用环境变量:
  REPORT_MOCK_ENABLED=1   使用可复现的演示数据
  REPORT_PROFILE=1        把各阶段耗时写入 stderr
  REPORT_GPU_ENABLED=0    跳过 GPU 采集
  REPORT_SMART_ENABLED=0  跳过 SMART 采集
  REPORT_NTP_ENABLED=0    跳过 NTP 采集
  NO_COLOR=1              关闭颜色
  FORCE_COLOR=1           强制启用颜色
EOF
}

case "${1:-}" in
  -h|--help)
    usage
    exit 0
    ;;
  "")
    ;;
  *)
    usage >&2
    exit 2
    ;;
esac

machine_report_run
