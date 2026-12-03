# @module system/runtime
# Depends: none
# shellcheck shell=bash
# shellcheck disable=SC2034,SC2154

# 采集系统负载均值到 load1/load5/load15。
# 用法: collect_load_averages
collect_load_averages() {
    local load_raw=''
    local -a load_values=()
    if [ "$platform_name" = Darwin ]; then
        load_raw=$(sysctl -n vm.loadavg 2>/dev/null)
    elif [ -r /proc/loadavg ]; then
        read -r load1 load5 load15 load_raw < /proc/loadavg || true
        [ -n "${load1:-}" ] && [ -n "${load5:-}" ] && [ -n "${load15:-}" ] &&
            return
    fi
    if [ -z "$load_raw" ]; then
        load_raw=$(uptime 2>/dev/null |
            sed -E 's/.*load averages?:[[:space:]]*//')
    fi
    load_raw=${load_raw//\{/}
    load_raw=${load_raw//\}/}
    load_raw=${load_raw//,/}
    read -r -a load_values <<<"$load_raw"
    load1=${load_values[0]:-0.00}
    load5=${load_values[1]:-0.00}
    load15=${load_values[2]:-0.00}
}

# 采集人类可读的系统运行时间到 uptime。
# 用法: collect_uptime
collect_uptime() {
    local seconds=0 boot=''
    local days hours minutes
    if [ -r /proc/uptime ]; then
        read -r seconds boot < /proc/uptime || true
        seconds=${seconds%%.*}
    elif [ "$platform_name" = Darwin ]; then
        boot=$(sysctl -n kern.boottime 2>/dev/null |
            sed -n 's/^{ sec = \([0-9][0-9]*\),.*/\1/p')
        if [ -n "$boot" ]; then
            seconds=$(($(date +%s) - boot))
        fi
    fi
    if (( seconds > 0 )); then
        days=$((seconds / 86400))
        hours=$(((seconds % 86400) / 3600))
        minutes=$(((seconds % 3600) / 60))
        if (( days > 0 )); then
            printf -v uptime '%dd %dh %dm' "$days" "$hours" "$minutes"
        elif (( hours > 0 )); then
            printf -v uptime '%dh %dm' "$hours" "$minutes"
        else
            printf -v uptime '%dm' "$minutes"
        fi
    else
        uptime='UNKNOWN'
    fi
}
