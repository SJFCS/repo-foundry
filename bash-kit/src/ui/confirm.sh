# @module ui/confirm
# Depends: core/boolean core/color core/utils
# shellcheck shell=bash

# 询问用户是否继续，回车采用指定默认值。
# 用法: confirm [提示] [Y|N]
confirm() {
    local default="${1:-N}"
    local message="${2:-确认继续?}"
    local answer label

    if [[ "$default" == "Y" ]]; then
        label='[Y/n]'
    else
        label='[y/N]'
    fi

    read -r -p "$message $label " answer
    answer="${answer:-$default}"

    [[ "$answer" == [Yy] ]]
}