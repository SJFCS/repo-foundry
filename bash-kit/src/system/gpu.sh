# @module system/gpu
# Depends: none
# shellcheck shell=bash
# shellcheck disable=SC2034,SC2154

GPU_ENABLED=${GPU_ENABLED:-1}
GPU_TIMEOUT=${GPU_TIMEOUT:-1}

# [SOURCE] collect_macos_gpu_rows -> Apple/Intel Mac GPU TSV。
# Apple Silicon 的显存是统一内存，TOTAL 使用物理内存，USED 使用
# ioreg 的 In use system memory；无实时统计时只输出机型与 GPU 核心数。
collect_macos_gpu_rows() {
    local raw='' model='' cores='' util='' used_bytes='' vram_text=''
    local total_bytes='' total_mib=0 used_mib=0 metrics=0 name=''
    local vram_value vram_unit

    raw=$(ioreg -r -c AGXAccelerator -d 1 2>/dev/null)
    if [ -n "$raw" ]; then
        # 四组字段来自同一份 ioreg 输出，合成一次 awk 解析。
        # 新版 macOS 会把 PerformanceStatistics 整个字典压在同一行，
        # 因此逐个扫描引号字段，不能假定每个键独占一行。
        IFS=$'\t' read -r model cores util used_bytes < <(
            printf '%s\n' "$raw" | awk -F'"' '
                function field_value_at(i,   value) {
                    value = $(i + 1)
                    if (value ~ /^[[:space:]]*=[[:space:]]*[0-9]/) {
                        sub(/^[^0-9]*/, "", value)
                        sub(/[^0-9].*$/, "", value)
                        return value
                    }
                    value = $(i + 2)
                    gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)
                    return value
                }
                {
                    for (i = 1; i <= NF; i++) {
                        if ($i == "model" && model == "")
                            model = field_value_at(i)
                        if ($i == "gpu-core-count" && cores == "")
                            cores = field_value_at(i)
                        if ($i == "Device Utilization %" && util == "")
                            util = field_value_at(i)
                        if ($i == "In use system memory" && used == "")
                            used = field_value_at(i)
                    }
                }
                END { print model "\t" cores "\t" util "\t" used }
            '
        )
        [[ $cores =~ ^[0-9]+$ ]] || cores=''
        [[ $util =~ ^[0-9]+$ ]] || util=''
        [[ $used_bytes =~ ^[0-9]+$ ]] || used_bytes=''
    fi

    if [ -z "$model" ]; then
        raw=$(system_profiler SPDisplaysDataType 2>/dev/null)
        model=$(printf '%s\n' "$raw" | awk -F': ' '
            /Chipset Model:/ {
                value = $2
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)
                print value
                exit
            }
        ')
        cores=$(printf '%s\n' "$raw" | awk -F': ' '
            /Total Number of Cores:/ {
                value = $2
                gsub(/[^0-9]/, "", value)
                print value
                exit
            }
        ')
        vram_text=$(printf '%s\n' "$raw" | awk -F': ' '
            /VRAM \(Total\):/ {
                value = $2
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)
                print value
                exit
            }
        ')
    fi

    [ -n "$model" ] || return 0
    if [ -n "$vram_text" ]; then
        vram_value=${vram_text%% *}
        vram_unit=${vram_text#* }
        if [[ $vram_value =~ ^[0-9]+$ ]]; then
            case $vram_unit in
                GB) total_mib=$((vram_value * 1024)) ;;
                MB) total_mib=$vram_value ;;
            esac
        fi
    elif [[ $model == Apple* ]]; then
        total_bytes=$(sysctl -n hw.memsize 2>/dev/null)
        if [[ $total_bytes =~ ^[0-9]+$ ]]; then
            total_mib=$((total_bytes / 1048576))
        fi
    fi

    if [ -n "$used_bytes" ] && [ -n "$util" ] && (( total_mib > 0 )); then
        used_mib=$((used_bytes / 1048576))
        metrics=1
    else
        util=0
    fi

    name=$model
    [ -n "$cores" ] && name="$name · ${cores} GPU cores"
    printf '%s\t%s\t%s\t%s\t0\t0\t%s\n' \
        "$name" "$total_mib" "$used_mib" "$util" "$metrics"
}

# [SOURCE] collect_gpu_rows [MOCK_FUNCTION] -> 输出 GPU 原始 TSV。
# 字段契约：NAME<TAB>TOTAL_MIB<TAB>USED_MIB<TAB>UTIL%<TAB>MIN_MHZ<TAB>MAX_MHZ<TAB>METRICS。
# 只读取静态/上限频率，不查询实时 current clocks。
# nvidia-smi 没有统一暴露 base clock，因此实时数据只显示 MAX 频率；
# 演示数据保留 base–boost 区间；mock 开启时调用可选 MOCK_FUNCTION，不读硬件。
# 用法：collect_gpu_rows demo_gpu_rows
collect_gpu_rows() {
    local mock_function=${1-} raw=''

    (( GPU_ENABLED == 1 )) || return 0
    if [ -n "$mock_function" ]; then
        "$mock_function"
        return 0
    fi
    if command -v nvidia-smi >/dev/null 2>&1; then
        if (( GPU_TIMEOUT > 0 )) &&
            command -v timeout >/dev/null 2>&1; then
            raw=$(LC_ALL=C timeout "${GPU_TIMEOUT}s" nvidia-smi \
                --query-gpu=name,memory.total,memory.used,utilization.gpu,clocks.max.graphics \
                --format=csv,noheader,nounits 2>/dev/null) || raw=''
        elif (( GPU_TIMEOUT > 0 )); then
            raw=$(LC_ALL=C perl -e 'alarm shift; exec @ARGV; exit 127' \
                "$GPU_TIMEOUT" nvidia-smi \
                --query-gpu=name,memory.total,memory.used,utilization.gpu,clocks.max.graphics \
                --format=csv,noheader,nounits 2>/dev/null) || raw=''
        else
            raw=$(LC_ALL=C nvidia-smi \
                --query-gpu=name,memory.total,memory.used,utilization.gpu,clocks.max.graphics \
                --format=csv,noheader,nounits 2>/dev/null) || raw=''
        fi
        if [ -n "$raw" ]; then
            printf '%s\n' "$raw" | awk -F', *' '
                {
                    name = $1
                    gsub(/^[ \t]+|[ \t]+$/, "", name)
                    gsub(/\t/, " ", name)
                    total = $2 + 0
                    used = $3 + 0
                    util = $4 + 0
                    max_mhz = $5 + 0
                    if (total > 0)
                        printf "%s\t%d\t%d\t%d\t0\t%d\t1\n",
                            name, total, used, util, max_mhz
                }
            '
            return
        fi
    fi
    if [ "$platform_name" = Darwin ]; then
        raw=$(collect_macos_gpu_rows)
        if [ -n "$raw" ]; then
            printf '%s\n' "$raw"
            return
        fi
    fi
}
