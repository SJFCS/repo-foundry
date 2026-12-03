# @module system/os
# Depends: none
# shellcheck shell=bash
# shellcheck disable=SC2034

# 输出当前操作系统名称。
# 用法: platform_os
platform_os() {
    uname -s 2>/dev/null || printf 'unknown\n'
}

# 输出当前 Bash 的主次版本号。
# 用法: platform_bash_version
platform_bash_version() {
    local major="${BASH_VERSINFO[0]:-0}" minor="${BASH_VERSINFO[1]:-0}"

    printf '%s.%s\n' "$major" "$minor"
}

# 输出当前主机的 CPU 核心数。
# 用法: platform_cpu_count
platform_cpu_count() {
    getconf _NPROCESSORS_ONLN 2>/dev/null ||
        sysctl -n hw.ncpu 2>/dev/null ||
        printf '1\n'
}

# 初始化当前平台名称和机器架构。
# 用法: system_platform_init
system_platform_init() {
    platform_name=$(platform_os)
    [ -n "$platform_name" ] || platform_name=unknown
    server_arch=$(uname -m 2>/dev/null)
    [ -n "$server_arch" ] || server_arch=unknown
}

# 输出本机操作系统展示名称。
# 用法: os=$(detect_os_name)
detect_os_name() {
    local value='' key val product_name='' product_version=''
    if [ "$platform_name" = Darwin ] &&
        command -v sw_vers >/dev/null 2>&1; then
        while IFS=: read -r key val; do
            val=${val#"${val%%[![:space:]]*}"}
            case $key in
                ProductName) product_name=$val ;;
                ProductVersion) product_version=$val ;;
            esac
        done < <(sw_vers 2>/dev/null)
        printf '%s' \
            "${product_name:-macOS}${product_version:+ $product_version}"
        return
    fi
    if [ -r /etc/os-release ]; then
        value=$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release 2>/dev/null |
            tr -d '"' | head -n 1)
    fi
    [ -n "$value" ] || value=$platform_name
    printf '%s' "$value"
}
