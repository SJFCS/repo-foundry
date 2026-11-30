#!/bin/bash

CMD=$(basename "$0")
REAL_BIN="/sbin/$CMD"

# 1. 检查是否为交互式终端 (-t 0) 且处于 SSH 会话中
if [ -t 0 ] && { [ -n "$SSH_CONNECTION" ] || [ -n "$SSH_TTY" ]; }; then
    CURRENT_HOST=$(hostname -s)
    echo -e "\033[33mW: 检测到当前处于 SSH 远程会话中！\033[0m"
    read -r -p "请输入当前主机名 ($CURRENT_HOST) 以确认执行 [$CMD]: " INPUT_HOST

    if [ "$INPUT_HOST" != "$CURRENT_HOST" ]; then
        echo -e "\033[31m主机名不匹配，已取消 $CMD 操作。\033[0m"
        exit 1
    fi
fi

# 2. 验证通过，或处于本地/非交互式脚本调用，直接透传执行真实命令
exec "$REAL_BIN" "$@"

# # 为四大高危命令建立软链接
# sudo chmod +x /usr/local/sbin/molly-guard-wrapper
# for cmd in reboot shutdown poweroff halt; do
#     sudo ln -sf /usr/local/sbin/molly-guard-wrapper /usr/local/sbin/$cmd
# done

# • sudo 环境变量重置：使用 sudo reboot 时，默认配置下 sudo 会重置环境变量（可能清空 $SSH_CONNECTION），但通常会保留 SSH_TTY 或标准输入终端状态。如果发现 sudo 时未触发拦截，可以在 /etc/sudoers 中添加 Defaults env_keep += "SSH_CONNECTION SSH_TTY"，或者在脚本中改用 who -m / ps 父进程树来判断是否来自 sshd。
# • systemctl 绕过问题：现代 Linux 系统（使用 systemd）中，reboot 和 poweroff 实际上是指向 /bin/systemctl 的软链接。上述脚本只能拦截直接敲 reboot 等命令，无法拦截 systemctl reboot。如果也需要拦截，需要单独对 systemctl 做参数判断（检测 $1 是否为 reboot/poweroff/halt）。