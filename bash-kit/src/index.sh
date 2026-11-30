# bash-kit 开发入口：source 本文件即可获得全部模块。
# 构建入口脚本时也可以 source 本文件；build.sh 会按实际函数调用裁剪。
# shellcheck shell=bash
# shellcheck disable=SC1091

BASH_KIT_SRC="${BASH_KIT_SRC:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"

source "$BASH_KIT_SRC/core/boolean.sh"
source "$BASH_KIT_SRC/core/platform.sh"
source "$BASH_KIT_SRC/core/color.sh"
source "$BASH_KIT_SRC/core/log.sh"
source "$BASH_KIT_SRC/core/utils.sh"
source "$BASH_KIT_SRC/ui/text.sh"
source "$BASH_KIT_SRC/ui/confirm.sh"
source "$BASH_KIT_SRC/ui/spinner.sh"
source "$BASH_KIT_SRC/ui/progress.sh"
source "$BASH_KIT_SRC/ui/select/api.sh"
source "$BASH_KIT_SRC/ui/tui/api.sh"
source "$BASH_KIT_SRC/git/branch.sh"
source "$BASH_KIT_SRC/git/tag.sh"
