#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# bash-kit 日志与平台信息示例
#
# 构建:
#   ./build.sh scripts/other-demo.sh
#
# @BuildOutput dist/other-demo.sh
# ---------------------------------------------------------------------------

set -euo pipefail

# @source-only-start
SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
BASH_KIT_ROOT=$(cd "$SCRIPT_DIR/.." && pwd)
# shellcheck disable=SC1091
source "$BASH_KIT_ROOT/src/index.sh"
# @source-only-end

log_info "log_debug 示例：默认级别为 ${BASH_KIT_LOG_LEVEL:-info}"
log_debug "默认级别下这条 debug 日志会被过滤"

BASH_KIT_LOG_LEVEL=debug
log_info "已将 BASH_KIT_LOG_LEVEL 设为 debug"
log_debug "现在可以看到这条 debug 日志"

log_debug "也可以直接运行：BASH_KIT_LOG_LEVEL=debug $0"

log_info "平台: $(platform_os) · Bash $(platform_bash_version) · $(platform_cpu_count) CPU"
log_info "临时目录: $(temp_dir)"

require_command jq

log_step 222

confirm Y xxxx
progress_start 100
progress_update 69
spinner_run "睡觉2呢" sleep 3
progress_finish
die 127 fffff
