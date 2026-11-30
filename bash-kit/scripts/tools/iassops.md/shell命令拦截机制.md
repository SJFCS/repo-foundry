#注意 `\mv mysql.tar mysql8.tar` 可以被绕过，`\` 绝对调用
#strace -f -e trace=write mv bb aa #不能阻止系统调用
✅ 方法一：使用别名或函数包装 mv
✅ 方法二：使用 shell 工具（如 preexec、PROMPT_COMMAND）拦截命令
✅ 方法四：使用 LD_PRELOAD 拦截系统调用
更高级的实现方式是注入一个动态库，通过 LD_PRELOAD 拦截 execve() 调用，对特定命令做特殊处理。比如：
export LD_PRELOAD=/usr/local/lib/confirm_mv.so

⛳ 加入到 ~/.bashrc 中，重新登录或执行 source ~/.bashrc 即可生效。

```bash
preexec_interceptor() {
    if [[ "$BASH_COMMAND" =~ ^mv[[:space:]] ]]; then
        # 直接拒绝
        # echo -e "\033[1;31m[TERM] You are not allowed to use this command.\033[0m"
        # kill -INT $$  # 阻止命令执行
        echo -e "\033[1;33m[TERM] This command requires manager's confirmation, are you sure? [Y/n]\033[0m"
        read -r answer
        if [[ ! "$answer" =~ ^[Yy]$ ]]; then
            echo "[TERM] Command cancelled."
            # 阻止 mv 执行：退出当前命令（跳过执行）
            # 使用 return 会导致语法错误，使用 kill 来模拟退出
            kill -INT $$
        fi
    fi
}

trap 'preexec_interceptor' DEBUG


```

username ALL=(ALL) NOPASSWD: ALL, !/bin/mv

```bash
# 定义允许的用户列表
ALLOWED_USERS=("admin" "manager")

# 检查当前用户是否在允许列表中
is_allowed_user() {
    for user in "${ALLOWED_USERS[@]}"; do
        if [[ "$USER" == "$user" ]]; then
            return 0
        fi
    done
    return 1
}

preexec_interceptor() {
    if [[ "$BASH_COMMAND" =~ ^mv[[:space:]] ]]; then
        if ! is_allowed_user; then
            echo -e "\033[1;31m[TERM] You are not allowed to use this command.\033[0m"
            kill -INT $$
        fi
        echo -e "\033[1;33m[TERM] This command requires manager's confirmation, are you sure? [Y/n]\033[0m"
        echo -e "\033[1;33m[TERM] Waiting for confirmation, press Ctrl-C to cancel.\033[0m"
        read -r answer
        if [[ ! "$answer" =~ ^[Yy]$ ]]; then
            echo "[TERM] Command cancelled."
            kill -INT $$
        fi
    fi
}
```

✅ 检查当前是否在用这种机制

```
declare -p PROMPT_COMMAND
trap -p DEBUG
pstree -sp $$
readlink -f /proc/$$/exe
strace -f -e trace=write mv aaa aa2 2>&1 | grep TERM

systemd(1)───init-systemd(ar(2)───SessionLeader(376)───Relay(384)(377)───bash(384)───pstree(6213)
```

✅ 这种方式的优点：
✅ 无需 alias / 函数重载

✅ 不修改系统二进制文件

✅ 拦截粒度细，可自定义逻辑（比如只拦截某路径下的 mv）

✅ 可应用在多用户环境中，配合 /etc/profile 生效

```

[TERM] This command requires manager's confirmation, are you sure?[Y/n]
[TERM] Waiting for confirmation, press Ctrl-C to cancel.
[TERM] You are not allowed to use this command.
```
