# @module system/memory
# Depends: core/number
# shellcheck shell=bash
# shellcheck disable=SC2034,SC2154

# 采集内存各项 GiB 数值到 mem_* 变量。
# 用法: collect_memory_scalars
collect_memory_scalars() {
    local total_kb=0 used_kb=0 cache_kb=0 free_kb=0 shared_kb=0 avail_kb=0
    local total_bytes=0
    local buffers_kb=0 cached_kb=0 key value

    if [ -r /proc/meminfo ]; then
        while IFS=: read -r key value; do
            value=${value//[[:space:]]/}
            value=${value%kB}
            case $key in
                MemTotal) total_kb=$value ;;
                MemFree) free_kb=$value ;;
                MemAvailable) avail_kb=$value ;;
                Buffers) buffers_kb=$value ;;
                Cached) cached_kb=$value ;;
                Shmem) shared_kb=$value ;;
            esac
        done < /proc/meminfo
        cache_kb=$((buffers_kb + cached_kb))
        (( avail_kb > 0 )) || avail_kb=$((free_kb + cache_kb))
        used_kb=$((total_kb - free_kb - cache_kb))
        (( used_kb < 0 )) && used_kb=0
        (( used_kb > total_kb )) && used_kb=$total_kb
    elif [ "$platform_name" = Darwin ] &&
        command -v vm_stat >/dev/null 2>&1; then
        total_bytes=$(sysctl -n hw.memsize 2>/dev/null)
        read -r total_kb used_kb cache_kb free_kb shared_kb avail_kb < <(
            vm_stat 2>/dev/null | awk -v total="$total_bytes" '
                /page size of/ { page_size = $(NF - 1) + 0 }
                /^Pages free:/ { free = $NF + 0 }
                /^Pages speculative:/ { speculative = $NF + 0 }
                /^Pages inactive:/ { inactive = $NF + 0 }
                /^Pages purgeable:/ { purgeable = $NF + 0 }
                END {
                    if (!page_size) page_size = 4096
                    free_bytes = (free + speculative) * page_size
                    cache_bytes = (inactive + purgeable) * page_size
                    used_bytes = total - free_bytes - cache_bytes
                    if (used_bytes < 0) used_bytes = 0
                    if (used_bytes > total) used_bytes = total
                    avail_bytes = free_bytes + cache_bytes
                    printf "%.0f %.0f %.0f %.0f 0 %.0f\n",
                        total / 1024, used_bytes / 1024,
                        cache_bytes / 1024, free_bytes / 1024,
                        avail_bytes / 1024
                }
            '
        )
    fi

    _ratio_to_fixed_into mem_total "$total_kb" 1048576 1
    _ratio_to_fixed_into mem_used "$used_kb" 1048576 1
    _ratio_to_fixed_into mem_cache "$cache_kb" 1048576 1
    _ratio_to_fixed_into mem_free "$free_kb" 1048576 1
    _ratio_to_fixed_into mem_shared "$shared_kb" 1048576 1
    _ratio_to_fixed_into mem_available "$avail_kb" 1048576 1
}
