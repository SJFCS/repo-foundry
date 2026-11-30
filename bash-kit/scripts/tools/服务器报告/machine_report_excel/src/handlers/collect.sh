# shellcheck disable=SC2034 # 这里准备的是业务 handler 要读取的全局变量。
#
# Linux 服务器数据采集。
#
# server_handlers_init 只执行一次，把系统信息收集到全局变量，后续每个
# handler_* 函数只负责格式化并输出一列。这样即使同一份数据被多个字段
# 使用，也不会重复调用昂贵的系统命令。
#
# 初始化后可供 handler 使用的变量：
#   HOST IP OS_NAME KERNEL UPTIME_TEXT DATE_TEXT
#   MACHINE_UUID VIRTUALIZATION MACHINE_VENDOR SERVER_MODEL
#   CPU_MODEL CORES_DISPLAY LOAD1 LOAD5 LOAD15
#   MEM_USED_GIB MEM_AVAIL_GIB MEM_TOTAL_GIB MEM_PCT
#   DISK_COUNT DISK_ROWS
#   GPU_NAMES GPU_MEM GPU_UTIL
#   ENV_LABEL ENV_CELL

# 把字节数格式化成易读单位。
server_human_bytes() {
    awk -v b="${1:-0}" 'BEGIN {
        if (b >= 1099511627776) {
            printf "%.1fT", b / 1099511627776
        } else if (b >= 1073741824) {
            printf "%.1fG", b / 1073741824
        } else if (b >= 1048576) {
            v = b / 1048576
            if (v < 10) printf "%.1fM", v
            else printf "%.0fM", v
        } else {
            if (b >= 1024) printf "%dK", b / 1024
            else printf "%dB", b
        }
    }'
}

# 把秒数格式化成 d/h/m。
server_format_uptime() {
    local seconds=$1 days hours minutes
    if [ "$seconds" -le 0 ]; then
        printf 'unknown'
        return
    fi
    days=$((seconds / 86400))
    hours=$(((seconds % 86400) / 3600))
    minutes=$(((seconds % 3600) / 60))
    if [ "$days" -gt 0 ]; then
        printf '%dd %dh %dm' "$days" "$hours" "$minutes"
    elif [ "$hours" -gt 0 ]; then
        printf '%dh %dm' "$hours" "$minutes"
    else
        printf '%dm' "$minutes"
    fi
}

# 读取 Linux 系统已运行秒数。
server_uptime_seconds() {
    if [ -r /proc/uptime ]; then
        awk '{ printf "%d", $1 }' /proc/uptime
        return
    fi
    printf '0'
}

# 取本机首选 IPv4 地址。优先使用默认路由所在接口，避免把回环地址
# 写入报告；拿不到地址时返回空字符串。
server_primary_ip() {
    local addr
    if command -v ip >/dev/null 2>&1; then
        addr=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '
            {
                for (i = 1; i < NF; i++)
                    if ($i == "src") {
                        print $(i + 1)
                        exit
                    }
            }
        ')
        if [ -z "$addr" ]; then
            addr=$(ip -o -4 addr show scope global 2>/dev/null | awk '
                {
                    split($4, parts, "/")
                    if (parts[1] != "127.0.0.1") {
                        print parts[1]
                        exit
                    }
                }
            ')
        fi
    elif command -v hostname >/dev/null 2>&1; then
        addr=$(hostname -I 2>/dev/null | awk '
            {
                for (i = 1; i <= NF; i++)
                    if ($i !~ /^127\./) {
                        print $i
                        exit
                    }
            }
        ')
    fi
    if [ -z "$addr" ] && command -v ifconfig >/dev/null 2>&1; then
        addr=$(ifconfig 2>/dev/null | awk '
            $1 == "inet" && $2 != "127.0.0.1" {
                print $2
                exit
            }
        ')
    fi
    printf '%s' "$addr"
}

# 采集全部基础信息。
#
# 注意：
#   - 多 CPU、多 GPU 等的“数组结果”由 handler 输出多行表示；
#   - 多行最终由 server_report_join_handler_output 合并到一个单元格；
#   - 这里不要把多个值手工拼成 TSV，避免列结构耦合。
server_handlers_init() {
    local line name size rota type model media size_h mounts
    local mdisk mpoint
    local cpu_model gpu_name gpu_used gpu_total gpu_util gpu_mem

    OS_KIND=$(uname -s)
    if [ "$OS_KIND" != Linux ]; then
        printf '仅支持 Linux，当前系统: %s\n' "$OS_KIND" >&2
        return 1
    fi
    ARCH=$(uname -m)
    HOST=$(hostname -f 2>/dev/null)
    [ -n "$HOST" ] || HOST=$(hostname 2>/dev/null || uname -n)
    IP=$(server_primary_ip)
    KERNEL="$OS_KIND $(uname -r)"

    MACHINE_UUID=$(sed -n '1p' /sys/class/dmi/id/product_uuid 2>/dev/null)
    [ -n "$MACHINE_UUID" ] ||
        MACHINE_UUID=$(sed -n '1p' /etc/machine-id 2>/dev/null)
    MACHINE_VENDOR=$(sed -n '1p' /sys/class/dmi/id/sys_vendor 2>/dev/null)
    [ -n "$MACHINE_VENDOR" ] ||
        MACHINE_VENDOR=$(sed -n '1p' /sys/class/dmi/id/board_vendor 2>/dev/null)
    SERVER_MODEL=$(sed -n '1p' /sys/class/dmi/id/product_name 2>/dev/null)
    [ -n "$SERVER_MODEL" ] ||
        SERVER_MODEL=$(sed -n '1p' /sys/class/dmi/id/board_name 2>/dev/null)

    VIRTUALIZATION=''
    if command -v systemd-detect-virt >/dev/null 2>&1; then
        VIRTUALIZATION=$(systemd-detect-virt 2>/dev/null || true)
    fi
    case ${VIRTUALIZATION:-} in
        '')
            if grep -qa 'hypervisor' /proc/cpuinfo 2>/dev/null; then
                VIRTUALIZATION=unknown
            else
                VIRTUALIZATION=physical
            fi
            ;;
        none)
            VIRTUALIZATION=physical
            ;;
    esac

    if [ -r /etc/os-release ]; then
        OS_NAME=$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release |
            tr -d '"' | head -n 1)
        [ -n "$OS_NAME" ] || OS_NAME="Linux ($ARCH)"
    else
        OS_NAME="Linux ($ARCH)"
    fi

    CPU_MODEL=$(awk -F: '/^[[:space:]]*model name/ {
        gsub(/^[ \t]+/, "", $2)
        print $2
        exit
    }' /proc/cpuinfo 2>/dev/null)
    [ -n "$CPU_MODEL" ] || CPU_MODEL=$(lscpu 2>/dev/null |
        awk -F: '/Model name/ {
            gsub(/^[ \t]+/, "", $2)
            print $2
            exit
        }')
    [ -n "$CPU_MODEL" ] || CPU_MODEL=unknown
    CPU_CORES=$(getconf _NPROCESSORS_ONLN 2>/dev/null)
    [ -n "$CPU_CORES" ] || CPU_CORES=$(nproc 2>/dev/null)
    [ -n "$CPU_CORES" ] || CPU_CORES=1
    CORES_DISPLAY=$CPU_CORES
    LOAD=$(awk '{ print $1, $2, $3 }' /proc/loadavg 2>/dev/null)

    CPU_MODELS=()
    while IFS= read -r cpu_model; do
        [ -n "$cpu_model" ] && CPU_MODELS+=("$cpu_model")
    done < <(awk -F: '/^[[:space:]]*model name/ {
        gsub(/^[ \t]+/, "", $2)
        print $2
    }' /proc/cpuinfo 2>/dev/null | sort -u)
    [ "${#CPU_MODELS[@]}" -gt 0 ] || CPU_MODELS=("$CPU_MODEL")

    GPU_NAMES=()
    GPU_MEM=()
    GPU_UTIL=()
    if command -v nvidia-smi >/dev/null 2>&1; then
        while IFS=, read -r gpu_name gpu_used gpu_total gpu_util; do
            gpu_name=$(tk_trim "$gpu_name")
            gpu_used=$(tk_trim "$gpu_used")
            gpu_total=$(tk_trim "$gpu_total")
            gpu_util=$(tk_trim "$gpu_util")
            [ -n "$gpu_name" ] || continue
            gpu_mem=$(awk -v u="$gpu_used" -v t="$gpu_total" 'BEGIN {
                if (u !~ /^[0-9.]+$/ || t !~ /^[0-9.]+$/) {
                    print "-"
                    exit
                }
                printf "%.1f/%.1f GiB", u / 1024, t / 1024
            }')
            case $gpu_util in
                ''|*[!0-9]*) gpu_util='-' ;;
            esac
            GPU_NAMES+=("$gpu_name")
            GPU_MEM+=("$gpu_mem")
            GPU_UTIL+=("$gpu_util")
        done < <(nvidia-smi \
            --query-gpu=name,memory.used,memory.total,utilization.gpu \
            --format=csv,noheader,nounits 2>/dev/null)
    elif command -v lspci >/dev/null 2>&1; then
        while IFS= read -r gpu_name; do
            [ -n "$gpu_name" ] || continue
            GPU_NAMES+=("$gpu_name")
            GPU_MEM+=('-')
            GPU_UTIL+=('-')
        done < <(lspci | awk -F': ' '/VGA|3D controller/ { print $2 }')
    fi

    [ -n "${LOAD:-}" ] || LOAD=$(uptime 2>/dev/null |
        sed -E 's/.*load averages?:[[:space:]]*//')
    LOAD=${LOAD//\{/}
    LOAD=${LOAD//\}/}
    LOAD=${LOAD//,/}
    # shellcheck disable=SC2086 # loadavg 需要按空白拆成三个值。
    set -- $LOAD
    LOAD1=${1:-0}
    LOAD5=${2:-0}
    LOAD15=${3:-0}

    MEM_TOTAL_KB=$(awk '/^MemTotal:/ { print $2; exit }' /proc/meminfo 2>/dev/null)
    MEM_AVAIL_KB=$(awk '/^MemAvailable:/ { print $2; exit }' /proc/meminfo 2>/dev/null)
    if [ -z "${MEM_AVAIL_KB:-}" ]; then
        MEM_AVAIL_KB=$(awk '
            /^MemFree:/ { free = $2 }
            /^Buffers:/ { buffers = $2 }
            /^Cached:/ { cached = $2 }
            END { print free + buffers + cached }
        ' /proc/meminfo 2>/dev/null)
    fi
    MEM_TOTAL_BYTES=$(((${MEM_TOTAL_KB:-0}) * 1024))
    MEM_AVAIL_BYTES=$(((${MEM_AVAIL_KB:-0}) * 1024))

    [ "${MEM_AVAIL_BYTES:-0}" -ge 0 ] || MEM_AVAIL_BYTES=0
    if [ "${MEM_TOTAL_BYTES:-0}" -gt 0 ] &&
        [ "$MEM_AVAIL_BYTES" -gt "$MEM_TOTAL_BYTES" ]; then
        MEM_AVAIL_BYTES=$MEM_TOTAL_BYTES
    fi
    MEM_USED_BYTES=$((MEM_TOTAL_BYTES - MEM_AVAIL_BYTES))

    MEM_PCT=0
    if [ "${MEM_TOTAL_BYTES:-0}" -gt 0 ]; then
        MEM_PCT=$(awk -v u="$MEM_USED_BYTES" -v t="$MEM_TOTAL_BYTES" 'BEGIN {
            printf "%.0f", (u / t) * 100
        }')
        [ "$MEM_PCT" -gt 100 ] && MEM_PCT=100
        [ "$MEM_PCT" -lt 0 ] && MEM_PCT=0
        MEM_USED_GIB=$(awk -v b="$MEM_USED_BYTES" 'BEGIN {
            printf "%.1f", b / 1073741824
        }')
        MEM_AVAIL_GIB=$(awk -v b="$MEM_AVAIL_BYTES" 'BEGIN {
            printf "%.1f", b / 1073741824
        }')
        MEM_TOTAL_GIB=$(awk -v b="$MEM_TOTAL_BYTES" 'BEGIN {
            printf "%.1f", b / 1073741824
        }')
    else
        MEM_USED_GIB=''
        MEM_AVAIL_GIB=''
        MEM_TOTAL_GIB=''
        MEM_PCT=0
    fi

    DISK_ROWS=()
    DISK_MODE=none
    if command -v lsblk >/dev/null 2>&1; then
        DISK_MODE=lsblk
        MOUNT_MAP=$(lsblk -nr -o NAME,TYPE,MOUNTPOINT 2>/dev/null | awk '
            $2 == "disk" {
                current = $1
                mount = $3
                for (i = 4; i <= NF; i++) mount = mount " " $i
                if (mount != "" && mount !~ /^\[.*\]$/) print current "\t" mount
                next
            }
            $2 ~ /^(loop|rom|zram|raid|mpath|nbd|rbd)$/ { current = ""; next }
            {
                if (current == "") next
                mount = $3
                for (i = 4; i <= NF; i++) mount = mount " " $i
                if (mount == "" || mount ~ /^\[.*\]$/) next
                print current "\t" mount
            }
        ')
        while IFS= read -r line; do
            [ -n "$line" ] || continue
            read -r name size rota type model <<<"$line"
            [ "$type" = disk ] || continue
            case $name in
                loop*|zram*|sr*|ram*|fd*|nbd*|rbd*) continue ;;
            esac

            case $name in
                nvme*) media=SSD ;;
                vd*|xvd*) media=VIRT ;;
                mmcblk*) [ "$rota" = 0 ] && media=SSD || media=HDD ;;
                *) [ "$rota" = 0 ] && media=SSD || media=HDD ;;
            esac

            [ -n "$model" ] || model='-'
            size_h=$(server_human_bytes "$size")

            mounts=''
            while IFS=$'\t' read -r mdisk mpoint; do
                [ "$mdisk" = "$name" ] || continue
                [ -n "$mpoint" ] || continue
                case ",$mounts," in
                    *",$mpoint,"*) ;;
                    *) mounts="${mounts:+$mounts,}$mpoint" ;;
                esac
            done <<<"$MOUNT_MAP"
            [ -n "$mounts" ] || mounts='-'

            DISK_ROWS+=("$name"$'\t'"$size_h"$'\t'"$media"$'\t'"$mounts"$'\t'"$model")
        done < <(lsblk -dn -b -o NAME,SIZE,ROTA,TYPE,MODEL 2>/dev/null)
    fi

    UPTIME_TEXT=$(server_format_uptime "$(server_uptime_seconds)")
    DATE_TEXT=$(date '+%Y-%m-%d %H:%M:%S')
    DISK_COUNT=${#DISK_ROWS[@]}

    ENV_LABEL=''
    ENV_CELL=''
    if [ -n "${ENV_TAG:-}" ]; then
        ENV_LABEL=$(printf '%s' "$ENV_TAG" | tr '[:lower:]' '[:upper:]')
        case $ENV_LABEL in
            PROD|PRODUCTION)
                ENV_CELL="${CR:-}${CB:-}${ENV_LABEL}${C0:-}"
                ;;
            TEST|STAGING)
                ENV_CELL="${CY:-}${CB:-}${ENV_LABEL}${C0:-}"
                ;;
            *)
                ENV_CELL="${CC:-}${CB:-}${ENV_LABEL}${C0:-}"
                ;;
        esac
    fi
}
