# 仅在交互式 Shell 中生效，避免影响自动化脚本
[[ $- != *i* ]] && return

# 开启 extdebug，使得 DEBUG trap 返回非 0 时能够直接中止原命令执行
shopt -s extdebug

_danger_command_guard() {
    # 忽略提示符渲染本身的命令
    [[ "$BASH_COMMAND" == "$PROMPT_COMMAND" ]] && return 0

    # 定义高危命令正则（可根据需要增删）
    local danger_regex='^(sudo[[:space:]]+)?(rm[[:space:]]+.*-[rRfF]|reboot|shutdown|poweroff|mkfs|dd[[:space:]]+if=|chmod[[:space:]]+-R[[:space:]]+777)'

    if [[ "$BASH_COMMAND" =~ $danger_regex ]]; then
        local current_host
        current_host=$(hostname)
        echo -e "\n\033[1;31m[高危操作拦截]\033[0m 检测到敏感命令: \033[1;33m$BASH_COMMAND\033[0m"
        read -rp "请输入当前主机名 ($current_host) 以确认执行，按 Ctrl+C 或直接回车取消: " confirm_input </dev/tty

        if [[ "$confirm_input" != "$current_host" ]]; then
            echo -e "\033[1;32m[已取消]\033[0m 验证未通过，命令已拦截。\n"
            return 1 # 返回非 0 配合 extdebug 阻止命令继续执行
        fi
        echo -e "\033[1;33m[已放行]\033[0m 正在执行...\n"
    fi
    return 0
}

trap '_danger_command_guard' DEBUG