# @module ui/select/api
# Depends: ui/select/internal
# shellcheck shell=bash

# shellcheck source-path=SCRIPTDIR
# shellcheck source=internal.sh
source "${BASH_KIT_SRC}/ui/select/internal.sh"

# 打开交互式单选或多选列表，结果同时写入变量和 stdout。
# 用法: list_select [--multi] [--title <标题>] [--] <选项...>
list_select() {
  _list_select "$@"
}
