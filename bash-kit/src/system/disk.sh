# @module system/disk
# Depends: core/format
# shellcheck shell=bash
# shellcheck disable=SC2034,SC2154

SMART_ENABLED=${SMART_ENABLED:-1}
SMART_TIMEOUT=${SMART_TIMEOUT:-2}

# [SOURCE] disk_usage_values MOUNTS_CSV -> "USED_K AVAIL_K TOTAL_K"。
# MOUNTS_CSV 是逗号分隔的挂载点；同一文件系统只统计一次。
# 用法：read -r used avail total <<<"$(disk_usage_values '/,/data')"
disk_usage_values() {
    local mounts=$1 mount
    local -a mount_list=()
    IFS=',' read -r -a mount_list <<<"$mounts"
    for mount in "${mount_list[@]}"; do
        mount=${mount# }
        mount=${mount% }
        [ -n "$mount" ] && [ "$mount" != '-' ] || continue
        LC_ALL=C df -Pk "$mount" 2>/dev/null
    done | awk '
        $1 == "Filesystem" { next }
        !seen[$1]++ {
            total += $2
            used += $3
            avail += $4
        }
        END {
            if (total > 0) print used, avail, total
        }
    '
}

# [SOURCE] disk_smart_info DEVICE -> HEALTH<TAB>WEAR_PERCENT<TAB>ERR_LABEL<TAB>ERR。
# NVMe 使用 Percentage Used；SATA 使用剩余寿命属性换算磨损百分比；
# SATA/SAS 的 CRC 读取 UDMA_CRC_Error_Count 等属性的 RAW_VALUE；
# NVMe 的 CRC 等价项为 Media and Data Integrity Errors，展示时简写为 INTEG。
disk_smart_info() {
    local device=${1-} raw='' health='' wear=''
    local err_label='INTEG' err_count=''

    case $device in
        /dev/*) ;;
        *)
            printf 'N/A\t-\tINTEG\t-\n'
            return 0
            ;;
    esac
    if (( SMART_ENABLED == 0 )) ||
        ! command -v smartctl >/dev/null 2>&1; then
        printf 'N/A\t-\tINTEG\t-\n'
        return 0
    fi

    if (( SMART_TIMEOUT > 0 )) &&
        command -v timeout >/dev/null 2>&1; then
        raw=$(LC_ALL=C timeout "${SMART_TIMEOUT}s" smartctl \
            -H -A -n standby "$device" 2>&1) || true
    elif (( SMART_TIMEOUT > 0 )); then
        raw=$(LC_ALL=C perl -e 'alarm shift; exec @ARGV; exit 127' \
            "$SMART_TIMEOUT" smartctl \
            -H -A -n standby "$device" 2>&1) || true
    else
        raw=$(LC_ALL=C smartctl -H -A -n standby "$device" 2>&1) || true
    fi
    [ -n "$raw" ] || {
        printf 'N/A\t-\tINTEG\t-\n'
        return 0
    }

    IFS=$'\t' read -r health wear err_label err_count < <(
        printf '%s\n' "$raw" | awk '
            function last_number(   i) {
                for (i = NF; i >= 1; i--) {
                    if ($i ~ /^[0-9]+$/) return $i
                }
                return ""
            }
            {
                line = $0
                if (health == "" &&
                    line ~ /^SMART overall-health self-assessment test result:/) {
                    sub(/^SMART overall-health self-assessment test result:[[:space:]]*/, "", line)
                    split(line, parts, /[[:space:]]+/)
                    health = parts[1]
                }
                if (health == "" && line ~ /^SMART Health Status:/) {
                    sub(/^SMART Health Status:[[:space:]]*/, "", line)
                    split(line, parts, /[[:space:]]+/)
                    health = parts[1]
                }
                if (wear == "" && match(line, /Percentage Used:[[:space:]]*[0-9]+%/)) {
                    value = substr(line, RSTART, RLENGTH)
                    sub(/^Percentage Used:[[:space:]]*/, "", value)
                    sub(/%$/, "", value)
                    wear = value
                }
                if (sata_wear == "" &&
                    $2 ~ /(Wear|Life)/ &&
                    $2 ~ /(Indicator|Left|Remain|Leveling)/ &&
                    $4 ~ /^[0-9]+$/) {
                    value = 100 - $4
                    if (value < 0) value = 0
                    if (value > 100) value = 100
                    sata_wear = value
                }
                if (crc == "" &&
                    $2 ~ /CRC/ && $2 ~ /(Error|Err)/ &&
                    $NF ~ /^[0-9]+$/) {
                    crc = $NF
                }
                if (crc == "" && line ~ /[Cc][Rr][Cc].*[Ee]rror/) {
                    value = last_number()
                    if (value != "") crc = value
                }
                if (integ == "" && line ~ /Media and Data Integrity Errors:/) {
                    value = last_number()
                    if (value != "") integ = value
                }
            }
            END {
                if (health == "") health = "N/A"
                health = toupper(health)
                sub(/!$/, "", health)
                if (wear == "") wear = (sata_wear != "" ? sata_wear : "-")
                if (crc != "") {
                    label = "CRC"
                    count = crc
                } else {
                    label = "INTEG"
                    count = (integ != "" ? integ : "-")
                }
                print health "\t" wear "\t" label "\t" count
            }
        '
    )
    health=${health:-N/A}
    wear=${wear:--}
    err_label=${err_label:-INTEG}
    err_count=${err_count:--}
    printf '%s\t%s\t%s\t%s\n' \
        "${health:-N/A}" "$wear" "$err_label" "$err_count"
}

# [SOURCE] collect_disk_mount_map -> DISK<TAB>FSTYPE<TAB>MOUNTPOINT。
# 把物理盘及其所有子设备归组；TAB 分隔可保留挂载点中的空格。
# 该解析依赖 Linux util-linux 的 lsblk 输出格式，其他平台会走 demo 数据。
# 用法：map=$(collect_disk_mount_map)
collect_disk_mount_map() {
    LC_ALL=C lsblk -nr -o NAME,TYPE,FSTYPE,MOUNTPOINT 2>/dev/null | awk '
        $2 == "disk" {
            current = $1
            fstype = $3
            mount = $4
            for (i = 5; i <= NF; i++) mount = mount " " $i
            if (mount ~ /^\[.*\]$/) mount = ""
            if (fstype != "" || mount != "")
                print current "\t" fstype "\t" mount
            next
        }
        $2 ~ /^(loop|rom|zram|raid|mpath|nbd|rbd)$/ { current = ""; next }
        {
            if (current == "") next
            fstype = $3
            mount = $4
            for (i = 5; i <= NF; i++) mount = mount " " $i
            if (mount ~ /^\[.*\]$/) mount = ""
            if (fstype != "" || mount != "")
                print current "\t" fstype "\t" mount
        }
    '
}

# [SOURCE] disk_media_type NAME ROTA -> SSD / HDD / VIRT 展示分类。
# 这是启发式判断，不替代 SMART 或存储控制器报告。
# 用法：media=$(disk_media_type "$name" "$rota")
disk_media_type() {
    local name=$1 rota=$2
    case $name in
        nvme*) printf 'SSD' ;;
        vd*|xvd*) printf 'VIRT' ;;
        *)
            if [ "$rota" = 0 ]; then
                printf 'SSD'
            else
                printf 'HDD'
            fi
            ;;
    esac
}

# [SOURCE] disk_mount_details DISK MOUNT_MAP -> MOUNTS<TAB>FORMATS。
# 合并并去重该磁盘下所有子设备的信息；空字段用 '-' 占位。
# 用法：details=$(disk_mount_details "$name" "$mount_map")
disk_mount_details() {
    local disk_name=$1 mount_map=$2
    local child_disk fstype mountpoint mounts='' formats=''

    while IFS=$'\t' read -r child_disk fstype mountpoint; do
        [ "$child_disk" = "$disk_name" ] || continue
        if [ -n "$fstype" ]; then
            case ",$formats," in
                *",$fstype,"*) ;;
                *) formats="${formats:+$formats,}$fstype" ;;
            esac
        fi
        if [ -n "$mountpoint" ]; then
            case ",$mounts," in
                *",$mountpoint,"*) ;;
                *) mounts="${mounts:+$mounts,}$mountpoint" ;;
            esac
        fi
    done <<<"$mount_map"

    printf '%s\t%s\n' "${mounts:--}" "${formats:--}"
}

# [SOURCE] disk_usage_summary MOUNTS_CSV -> PCT<TAB>USED<TAB>AVAIL。
# bind mount 按文件系统去重，避免容量重复累计。
# 用法：summary=$(disk_usage_summary '/,/data')
disk_usage_summary() {
    local mounts=$1 usage used_k avail_k total_k percent
    usage=$(disk_usage_values "$mounts")
    if [ -z "$usage" ]; then
        printf '%s\t%s\t%s\n' '-' '-' '-'
        return
    fi

    read -r used_k avail_k total_k <<<"$usage"
    percent=$(percent_of "$used_k" "$total_k")
    printf '%s\t%s\t%s\n' \
        "${percent:--}" \
        "$(human_bytes "$((used_k * 1024))")" \
        "$(human_bytes "$((avail_k * 1024))")"
}

# [SOURCE] collect_macos_disk_rows -> macOS 本地卷 TSV。
# 字段：NAME SIZE MEDIA MOUNTS PCT USED AVAIL FORMAT HEALTH WEAR ERR_LABEL ERR。
collect_macos_disk_rows() {
    local device mount name format media total_k avail_k used_k percent size_h
    local used_h avail_h root_name='' link seen=':' smart_device=''
    local smart_info='' smart_health='' smart_wear=''
    local smart_err_label='' smart_err_count=''
    local mount_output row_index j pid
    local smart_device_list=':' smart_tmpdir=''
    local total_k='' avail_k=''
    local -a row_devices=()
    local -a row_mounts=()
    local -a smart_devices=()
    local -a smart_pids=()
    local -a format_mounts=()
    local -a format_values=()
    local -a df_mounts=()
    local -a df_totals=()
    local -a df_avails=()

    mount_output=$(mount 2>/dev/null)

    # 一次 df 取回所有挂载点的容量，行循环里按挂载点查表；
    # 卷多时省掉每个卷一次 df 进程。挂载点可能在空格处被切开，
    # 因此用正则匹配前五列，剩余整段才是挂载点。
    while IFS=$'\t' read -r mount total_k avail_k; do
        [ -n "$mount" ] || continue
        df_mounts+=("$mount")
        df_totals+=("$total_k")
        df_avails+=("$avail_k")
    done < <(LC_ALL=C df -Pk 2>/dev/null | awk '
        NR == 1 { next }
        {
            line = $0
            if (!match(line,
                /^[^ \t]+[ \t]+[0-9]+[ \t]+[0-9]+[ \t]+[0-9]+[ \t]+[0-9]+%[ \t]+/))
                next
            mount = substr(line, RLENGTH + 1)
            split(substr(line, 1, RLENGTH), parts, /[ \t]+/)
            print mount "\t" parts[2] "\t" parts[4]
        }
    ')

    # 先筛选要展示的卷，保持原有顺序和去重规则。
    while IFS=$'\t' read -r device mount; do
        case $mount in
            /) ;;
            /Volumes/Recovery|/Volumes/com.apple.TimeMachine.localsnapshots)
                continue
                ;;
            /Volumes/*) ;;
            *) continue ;;
        esac
        case $seen in
            *":$mount:"*) continue ;;
        esac
        seen="${seen}${mount}:"
        row_devices+=("$device")
        row_mounts+=("$mount")
    done < <(printf '%s\n' "$mount_output" |
        awk '$1 ~ /^\/dev\/disk/ { print $1 "\t" $3 }')

    if (( ${#row_devices[@]} == 0 )); then
        return 0
    fi

    # 不同卷可能映射到同一块物理盘；每块盘只查询一次 SMART。
    for device in "${row_devices[@]}"; do
        if [[ $device =~ ^/dev/(disk[0-9]+)s ]]; then
            smart_device="/dev/${BASH_REMATCH[1]}"
        else
            smart_device=$device
        fi
        case $smart_device_list in
            *":$smart_device:"*) ;;
            *)
                smart_devices+=("$smart_device")
                smart_device_list="${smart_device_list}${smart_device}:"
                ;;
        esac
    done

    # smartctl 通常是磁盘阶段最慢的一步。多块盘并行查询，
    # 墙钟时间由最慢的一块决定，而不是各块盘耗时之和。
    if (( SMART_ENABLED == 1 )) &&
        (( ${#smart_devices[@]} > 0 )); then
        smart_tmpdir=$(mktemp -d \
            "${TMPDIR:-/tmp}/mreport-smart.XXXXXX") || smart_tmpdir=''
        if [ -n "$smart_tmpdir" ]; then
            for j in "${!smart_devices[@]}"; do
                (disk_smart_info "${smart_devices[j]}" \
                    >"$smart_tmpdir/$j") &
                smart_pids+=("$!")
            done
        fi
    fi

    # 一次解析所有挂载点的文件系统类型，避免每块盘再起一次 mount|awk|tr。
    while IFS=$'\t' read -r mount format; do
        [ -n "$mount" ] || continue
        format_mounts+=("$mount")
        format_values+=("$format")
    done < <(printf '%s\n' "$mount_output" | awk '
        $1 ~ /^\/dev\/disk/ {
            value = $0
            sub(/^.*\(/, "", value)
            sub(/,.*/, "", value)
            print $3 "\t" toupper(value)
        }
    ')

    if [ -n "$smart_tmpdir" ]; then
        for pid in "${smart_pids[@]}"; do
            wait "$pid" || true
        done
    fi

    for row_index in "${!row_devices[@]}"; do
        device=${row_devices[row_index]}
        mount=${row_mounts[row_index]}

        total_k=''
        avail_k=''
        for j in "${!df_mounts[@]}"; do
            if [ "${df_mounts[j]}" = "$mount" ]; then
                total_k=${df_totals[j]}
                avail_k=${df_avails[j]}
                break
            fi
        done
        # 批量结果里没有这个挂载点时再单独查一次，保证行为不变。
        if ! [[ $total_k =~ ^[0-9]+$ && $avail_k =~ ^[0-9]+$ ]]; then
            read -r total_k avail_k < <(
                LC_ALL=C df -Pk "$mount" 2>/dev/null |
                    awk 'NR == 2 { print $2, $4 }'
            )
        fi
        [[ $total_k =~ ^[0-9]+$ && $avail_k =~ ^[0-9]+$ ]] || continue
        (( total_k > 0 )) || continue
        used_k=$((total_k - avail_k))
        (( used_k >= 0 )) || used_k=0
        percent=$(percent_of "$used_k" "$total_k")
        size_h=$(human_bytes "$((total_k * 1024))")
        used_h=$(human_bytes "$((used_k * 1024))")
        avail_h=$(human_bytes "$((avail_k * 1024))")

        if [ "$mount" = / ]; then
            root_name=''
            for link in /Volumes/*; do
                [ -L "$link" ] || continue
                [ "$(readlink "$link")" = / ] || continue
                root_name=$(basename "$link")
                break
            done
            name=${root_name:-Macintosh HD}
            media=SSD
        else
            name=${mount#/Volumes/}
            name=${name//\\040/ }
            media=EXTERNAL
        fi

        format=''
        if (( ${#format_mounts[@]} > 0 )); then
            for j in "${!format_mounts[@]}"; do
                if [ "${format_mounts[j]}" = "$mount" ]; then
                    format=${format_values[j]}
                    break
                fi
            done
        fi
        format=${format:-APFS}

        if [[ $device =~ ^/dev/(disk[0-9]+)s ]]; then
            smart_device="/dev/${BASH_REMATCH[1]}"
        else
            smart_device=$device
        fi
        if [ -n "$smart_tmpdir" ]; then
            smart_info=''
            for j in "${!smart_devices[@]}"; do
                if [ "${smart_devices[j]}" = "$smart_device" ]; then
                    smart_info=$(cat "$smart_tmpdir/$j")
                    break
                fi
            done
        else
            smart_info=$(disk_smart_info "$smart_device")
        fi
        IFS=$'\t' read -r smart_health smart_wear \
            smart_err_label smart_err_count <<<"$smart_info"

        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
            "$name" "$size_h" "$media" "$mount" "$percent" \
            "$used_h" "$avail_h" "$format" \
            "$smart_health" "$smart_wear" "$smart_err_label" "$smart_err_count"
    done

    if [ -n "$smart_tmpdir" ]; then
        rm -rf -- "$smart_tmpdir"
    fi
}

# [SOURCE] physical_disk_rows [MOCK_FUNCTION] -> 每块物理盘一行原始 TSV。
# 字段：NAME SIZE MEDIA MOUNTS PCT USED AVAIL FORMAT HEALTH WEAR ERR_LABEL ERR。
# 只负责采集和计算，不负责补齐、颜色或边框，因此可单独测试。
# mock 开启时调用可选 MOCK_FUNCTION，不读取 lsblk/mount/smartctl。
# 用法：physical_disk_rows demo_disk_rows
physical_disk_rows() {
    local mock_function=${1-}
    local mount_map line name size rota type media mounts formats
    local usage percent used_h avail_h usage_details mount_details
    local smart_info smart_health smart_wear smart_err_label smart_err_count

    if [ -n "$mock_function" ]; then
        "$mock_function"
        return 0
    fi

    if [ "$platform_name" = Darwin ]; then
        collect_macos_disk_rows
        return
    fi

    if ! command -v lsblk >/dev/null 2>&1; then
        return
    fi

    mount_map=$(collect_disk_mount_map)

    while IFS= read -r line; do
        [ -n "$line" ] || continue
        read -r name size rota type _model <<<"$line"
        [ "$type" = disk ] || continue
        case $name in
            loop*|zram*|sr*|ram*|fd*|nbd*|rbd*) continue ;;
        esac

        media=$(disk_media_type "$name" "$rota")
        mount_details=$(disk_mount_details "$name" "$mount_map")
        IFS=$'\t' read -r mounts formats <<<"$mount_details"
        usage_details=$(disk_usage_summary "$mounts")
        IFS=$'\t' read -r percent used_h avail_h <<<"$usage_details"
        smart_info=$(disk_smart_info "/dev/$name")
        IFS=$'\t' read -r smart_health smart_wear \
            smart_err_label smart_err_count <<<"$smart_info"

        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
            "$name" "$(human_bytes "$size")" "$media" "$mounts" \
            "${percent:--}" "${used_h:--}" "${avail_h:--}" "$formats" \
            "$smart_health" "$smart_wear" "$smart_err_label" "$smart_err_count"
    done < <(LC_ALL=C lsblk -dn -b -o NAME,SIZE,ROTA,TYPE,MODEL 2>/dev/null)
}
